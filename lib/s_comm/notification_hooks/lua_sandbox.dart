// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/notification_hooks/lua_pattern.dart';
import 'package:lua_dardo_plus/lua.dart';
// The package has no public way to limit how long a script runs.
// ignore: implementation_imports
import 'package:lua_dardo_plus/src/state/lua_state_impl.dart';
// ignore: implementation_imports
import 'package:lua_dardo_plus/src/stdlib/basic_lib.dart';
// ignore: implementation_imports
import 'package:lua_dardo_plus/src/stdlib/math_lib.dart';
// ignore: implementation_imports
import 'package:lua_dardo_plus/src/stdlib/string_lib.dart';
// ignore: implementation_imports
import 'package:lua_dardo_plus/src/stdlib/table_lib.dart';

/// Why a script failed, in words for the person who wrote it.
class LuaScriptException implements Exception {
  final String message;

  const LuaScriptException(this.message);

  @override
  String toString() => message;
}

/// Runs one Lua script that can compute but not reach anything else: it has
/// no files, network, clock, modules or `load`, and it is stopped when it
/// runs for too long or builds something too big.
class LuaSandbox extends LuaStateImpl {
  static const maxSteps = 500000;
  static const maxTime = Duration(milliseconds: 500);
  static const maxStringLength = 100000;

  /// For all texts a script makes together, even those it no longer uses.
  static const maxTotalLength = 20000000;

  /// Smaller where many scripts run at once.
  int get stepLimit => maxSteps;
  Duration get timeLimit => maxTime;

  final Stopwatch _stopwatch = Stopwatch();
  int _steps = 0;
  int _totalLength = 0;

  /// What the script printed.
  final List<String> printed = [];

  LuaSandbox() {
    requireF('_G', BasicLib.openBaseLib, true);
    requireF('table', TableLib.openTableLib, true);
    requireF('string', StringLib.openStringLib, true);
    requireF('math', MathLib.openMathLib, true);
    setTop(0);

    for (final name in ['dofile', 'load', 'loadfile', 'xpcall']) {
      pushNil();
      setGlobal(name);
    }
    register('print', _print);
    getGlobal('string');
    getField(-1, 'format');
    setField(luaRegistryIndex, _formatKey);
    pop(1);
    _replace('table', {'concat': _tableConcat});
    _replace('string', {
      'dump': null,
      'pack': null,
      'packsize': null,
      'unpack': null,
      'find': (_) => _find(findsPosition: true),
      'match': (_) => _find(findsPosition: false),
      'format': _format,
      'gmatch': _gmatch,
      'gsub': _gsub,
      'rep': _rep,
      'reverse': _reverse,
    });
  }

  /// Throws a [LuaScriptException] if the [script] isn't valid Lua.
  static void check(String script) => LuaSandbox()._load(script);

  void setGlobalTable(String name, Map<String, Object> fields) {
    newTable();
    for (final MapEntry(:key, :value) in fields.entries) {
      switch (value) {
        case final bool b:
          pushBoolean(b);
        case final int i:
          pushInteger(i);
        case _:
          super.pushString(value.toString());
      }
      setField(-2, key);
    }
    setGlobal(name);
  }

  /// A text in the global [table], or '' if the script removed it.
  String stringField(String table, String field) {
    var result = '';
    _guard(() {
      getGlobal(table);
      if (type(-1) != LuaType.luaTable) {
        throw LuaScriptException('$table is no longer a table');
      }
      getField(-1, field);
      final value = toStr(-1);
      if (value == null && type(-1) != LuaType.luaNil) {
        throw LuaScriptException(
          '$table.$field must be a string, not a ${typeName2(-1)}',
        );
      }
      result = value ?? '';
      pop(2);
    });
    return result;
  }

  /// Runs the [script] and leaves what it returned on the stack, from index
  /// 1. Throws a [LuaScriptException] if it fails.
  void run(String script) {
    _load(script);
    _stopwatch.start();
    _guard(() => call(0, luaMultret));
  }

  void _load(String script) =>
      _guard(() => load(utf8.encode(script), _chunkName, 't'));

  static const _chunkName = 'script';

  void _guard(void Function() run) {
    try {
      run();
      // Not only exceptions: deep recursion ends in a StackOverflowError.
    } catch (e) {
      throw LuaScriptException(_describe(e));
    }
  }

  static String _describe(Object error) => switch (error) {
    LuaScriptException(:final message) => message,
    FormatException(:final message) => message,
    StackOverflowError() => 'too much recursion',
    _ =>
      error
          .toString()
          .replaceAll('Exception: ', '')
          // Errors from built-in functions come without a line.
          .replaceFirst('[unknown] ', '')
          .replaceFirstMapped(
            RegExp('^(?:\\[$_chunkName:(\\d+)\\]|$_chunkName:(\\d+):) *'),
            (m) => 'line ${m.group(1) ?? m.group(2)}: ',
          ),
  };

  void _step([int cost = 1]) {
    _steps += cost;
    // Keeps throwing once over the limit, so pcall can't outlive it.
    if (_steps > stepLimit ||
        ((cost > 1 || _steps & 63 == 0) && _stopwatch.elapsed > timeLimit)) {
      _steps = stepLimit + 1;
      throw const LuaScriptException('the script took too long');
    }
  }

  @override
  int fetch() {
    _step();
    return super.fetch();
  }

  // The table functions loop over this without running any instructions.
  @override
  LuaType getI(int idx, int i) {
    _step();
    return super.getI(idx, i);
  }

  // Each call copies its arguments, and `...` can hold thousands.
  @override
  void call(int nArgs, int nResults) {
    if (nArgs > 0) _step(nArgs);
    super.call(nArgs, nResults);
  }

  @override
  void loadVararg(int n) {
    final before = getTop();
    super.loadVararg(n);
    _step(getTop() - before);
  }

  @override
  void pushString(String? s) {
    if (s != null) {
      _checkLength(s.length);
      _totalLength += s.length;
      if (_totalLength > maxTotalLength) {
        throw const LuaScriptException('the script made too much text');
      }
    }
    super.pushString(s);
  }

  void _checkLength(int length) {
    if (length > maxStringLength) {
      throw const LuaScriptException('the script made a text that is too long');
    }
  }

  // Upstream's pushes the length of a string and then fails anyway.
  @override
  void len(int idx) {
    if (type(idx) != LuaType.luaString) return super.len(idx);
    pushInteger(toStr(idx)!.length);
  }

  void _replace(String library, Map<String, DartFunction?> functions) {
    getGlobal(library);
    for (final MapEntry(:key, :value) in functions.entries) {
      value == null ? pushNil() : pushDartFunction(value);
      setField(-2, key);
    }
    pop(1);
  }

  int _print(LuaState _) {
    final parts = <String>[];
    for (var i = 1, n = getTop(); i <= n; i++) {
      parts.add(toString2(i) ?? '');
      pop(1);
    }
    if (printed.length < 100) printed.add(parts.join('\t'));
    return 0;
  }

  int _tableConcat(LuaState _) {
    checkType(1, LuaType.luaTable);
    final separator = optString(2, '')!;
    final from = optInteger(3, 1)!;
    final to = optInteger(4, len2(1))!;
    final result = StringBuffer();
    for (var i = from; i <= to; i++) {
      getI(1, i);
      final part = toStr(-1);
      if (part == null) {
        return error2("invalid value (%s) at index %d in table for 'concat'", [
          typeName2(-1),
          i,
        ]);
      }
      pop(1);
      if (i > from) result.write(separator);
      result.write(part);
      _checkLength(result.length);
    }
    pushString(result.toString());
    return 1;
  }

  int _rep(LuaState _) {
    final s = checkString(1)!;
    final n = checkInteger(2)!;
    final separator = optString(3, '')!;
    if (n <= 0 || s.isEmpty && separator.isEmpty) {
      pushString('');
      return 1;
    }
    // Checked first on its own, because the product could overflow.
    _checkLength(n);
    _checkLength(n * (s.length + separator.length) - separator.length);
    pushString(List.filled(n, s).join(separator));
    return 1;
  }

  int _reverse(LuaState _) {
    pushString(
      String.fromCharCodes(checkString(1)!.runes.toList().reversed.toList()),
    );
    return 1;
  }

  int _format(LuaState _) {
    // As in stock Lua, and so a script can't ask for a billion spaces.
    if (RegExp(r'%[^a-zA-Z%]*\d{3}').hasMatch(checkString(1)!)) {
      return error2('invalid format (width or precision too long)');
    }
    getField(luaRegistryIndex, _formatKey);
    insert(1);
    call(getTop() - 1, 1);
    return 1;
  }

  static const _formatKey = 'scomm.format';

  /// The start for a search from argument [arg], from 0, or null past the end.
  int? _init(int arg, int length) {
    final init = optInteger(arg, 1)!;
    if (init > length + 1) return null;
    if (init > 0) return init - 1;
    if (init == 0 || -init > length) return 0;
    return length + init;
  }

  int _pushCaptures(LuaPattern pattern, int start, int end, {bool all = true}) {
    final captures = pattern.captures;
    if (captures.isEmpty && all) {
      pushString(pattern.source.substring(start, end));
      return 1;
    }
    for (final capture in captures) {
      capture is int ? pushInteger(capture) : pushString(capture as String);
    }
    return captures.length;
  }

  int _find({required bool findsPosition}) {
    final source = checkString(1)!;
    final text = checkString(2)!;
    final init = _init(3, source.length);
    if (init == null) {
      pushNil();
      return 1;
    }
    if (findsPosition && toBoolean(4)) {
      final index = source.indexOf(text, init);
      if (index < 0) {
        pushNil();
        return 1;
      }
      pushInteger(index + 1);
      pushInteger(index + text.length);
      return 2;
    }
    final pattern = LuaPattern(source, text, _step);
    final anchored = text.startsWith('^');
    for (
      var start = init;
      start <= source.length;
      start += start < source.length ? pattern.widthAt(start) : 1
    ) {
      final end = pattern.matchAt(start, patternStart: anchored ? 1 : 0);
      if (end != null) {
        if (!findsPosition) return _pushCaptures(pattern, start, end);
        pushInteger(start + 1);
        pushInteger(end);
        return 2 + _pushCaptures(pattern, start, end, all: false);
      }
      if (anchored) break;
    }
    pushNil();
    return 1;
  }

  int _gmatch(LuaState _) {
    final source = checkString(1)!;
    final pattern = LuaPattern(source, checkString(2)!, _step);
    var position = 0;
    int? lastEnd;
    pushDartFunction((_) {
      while (position <= source.length) {
        final start = position;
        final end = pattern.matchAt(start);
        if (end != null && end != lastEnd) {
          position = lastEnd = end;
          return _pushCaptures(pattern, start, end);
        }
        position += start < source.length ? pattern.widthAt(start) : 1;
      }
      pushNil();
      return 1;
    });
    return 1;
  }

  int _gsub(LuaState _) {
    final source = checkString(1)!;
    final text = checkString(2)!;
    final kind = type(3);
    if (kind != LuaType.luaString &&
        kind != LuaType.luaNumber &&
        kind != LuaType.luaTable &&
        kind != LuaType.luaFunction) {
      return error2("bad argument #3 to 'gsub' (string, function or table)");
    }
    final limit = optInteger(4, source.length + 1)!;
    final anchored = text.startsWith('^');
    final pattern = LuaPattern(source, text, _step);
    final result = StringBuffer();
    var position = 0;
    var count = 0;
    int? lastEnd;
    while (count < limit) {
      final end = pattern.matchAt(position, patternStart: anchored ? 1 : 0);
      if (end != null && end != lastEnd) {
        count++;
        result.write(_replacement(pattern, position, end, kind));
        _checkLength(result.length);
        position = lastEnd = end;
      } else if (position < source.length) {
        final width = pattern.widthAt(position);
        result.write(source.substring(position, position + width));
        position += width;
      } else {
        break;
      }
      if (anchored) break;
    }
    result.write(source.substring(position));
    pushString(result.toString());
    pushInteger(count);
    return 2;
  }

  String _replacement(LuaPattern pattern, int start, int end, LuaType kind) {
    final whole = pattern.source.substring(start, end);
    final captures = pattern.captures;
    if (kind == LuaType.luaFunction) {
      pushValue(3);
      call(_pushCaptures(pattern, start, end), 1);
    } else if (kind == LuaType.luaTable) {
      pop(_pushCaptures(pattern, start, end) - 1);
      getTable(3);
    } else {
      return toStr(3)!.replaceAllMapped(RegExp('%(.?)', dotAll: true), (m) {
        final char = m.group(1)!;
        if (char == '%') return '%';
        final index = int.tryParse(char);
        if (index == null) {
          throw const FormatException("invalid use of '%' in replacement");
        }
        if (index == 0 || index == 1 && captures.isEmpty) return whole;
        if (index > captures.length) {
          throw FormatException('invalid capture index %$index in replacement');
        }
        return captures[index - 1].toString();
      });
    }
    final value = toStr(-1);
    if (value == null && toBoolean(-1)) {
      throw FormatException('invalid replacement value (a ${typeName2(-1)})');
    }
    pop(1);
    return value ?? whole;
  }
}
