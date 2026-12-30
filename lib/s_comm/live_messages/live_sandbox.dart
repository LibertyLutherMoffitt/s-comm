// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/notification_hooks/lua_sandbox.dart';
import 'package:lua_dardo_plus/lua.dart';
// The package has no public way to see which names a script uses.
// ignore: implementation_imports
import 'package:lua_dardo_plus/src/binchunk/binary_chunk.dart';
// ignore: implementation_imports
import 'package:lua_dardo_plus/src/compiler/compiler.dart';
// ignore: implementation_imports
import 'package:lua_dardo_plus/src/vm/instruction.dart';
// ignore: implementation_imports
import 'package:lua_dardo_plus/src/vm/opcodes.dart';

/// Runs the code of a live message. Unlike a notification hook it comes from
/// somebody else and runs while the chat is drawn, so it gets less time, and
/// it must come to the same text on everyone's device: numbers look the same
/// on the web as elsewhere, and random ones follow from [seed].
class LiveSandbox extends LuaSandbox {
  int _random;

  @override
  int get stepLimit => 50000;

  /// Only a safety net. Which devices reach it depends on their speed.
  @override
  Duration get timeLimit => const Duration(milliseconds: 100);

  /// [message] and [room] are the globals of these names, made of maps, lists
  /// and plain values.
  LiveSandbox(
    Map<String, Object?> message, {
    Map<String, Object?> room = const {},
    int seed = 1,
  }) : _random = seed.abs() % (_modulus - 1) + 1 {
    for (final name in const ['print', '_G', '_VERSION']) {
      pushNil();
      setGlobal(name);
    }
    getGlobal('math');
    pushDartFunction(_nextRandom);
    setField(-2, 'random');
    pushNil();
    setField(-2, 'randomseed');
    pop(1);
    _push(message);
    setGlobal('message');
    _push(room);
    setGlobal('room');
    run(_library);
    setTop(0);
  }

  static const _library = '''
local function plain(key)
  return (key:gsub("\uFE0F", ""):gsub("^:(.+):\$", "%1"))
end

function count(list, key)
  if key == nil then return #list end
  local n = 0
  key = plain(key)
  for _, reaction in ipairs(list) do
    if plain(reaction.key) == key or reaction.shortcode == key then
      n = n + 1
    end
  end
  return n
end

function people(list)
  local seen, found = {}, {}
  for _, item in ipairs(list) do
    if not seen[item.sender.id] then
      seen[item.sender.id] = true
      found[#found + 1] = item.sender
    end
  end
  return found
end

function top(reactions)
  local counts, best = {}, nil
  for _, reaction in ipairs(reactions) do
    counts[reaction.key] = (counts[reaction.key] or 0) + 1
  end
  for _, reaction in ipairs(reactions) do
    if best == nil or counts[reaction.key] > counts[best] then
      best = reaction.key
    end
  end
  return best, best and counts[best] or 0
end
''';

  /// Throws a [LuaScriptException] unless [code] is valid Lua that uses
  /// nothing but the library and what it defines itself.
  static void check(String code) {
    LuaSandbox.check(code);
    final sandbox = LiveSandbox(const {});
    final read = <String>{};
    final written = <String>{};
    _collectGlobals(Compiler.compile(code, 'script'), read, written);
    for (final name in read.difference(written)) {
      sandbox.getGlobal(name);
      final known = !sandbox.isNil(-1);
      sandbox.pop(1);
      if (!known) throw LuaScriptException("there is no '$name' to use");
    }
  }

  static void _collectGlobals(
    Prototype function,
    Set<String> read,
    Set<String> written,
  ) {
    bool isGlobals(int upvalue) => function.upvalueNames[upvalue] == '_ENV';
    // Over 0xFF it's a constant. A name in a register, which only very long
    // code has, is nil when it runs.
    void add(Set<String> names, int key) {
      if (key <= 0xFF) return;
      final name = function.constants[key & 0xFF];
      if (name is String) names.add(name);
    }

    for (final i in function.code) {
      final a = Instruction.getA(i);
      final b = Instruction.getB(i);
      switch (OpCodeKind.values[i & 0x3F]) {
        case OpCodeKind.GETTABUP when isGlobals(b):
          add(read, Instruction.getC(i));
        case OpCodeKind.SETTABUP when isGlobals(a):
          add(written, b);
        case OpCodeKind.GETUPVAL when isGlobals(b):
          read.add('_ENV');
        case _:
      }
    }
    for (final inner in function.protos.nonNulls) {
      _collectGlobals(inner, read, written);
    }
  }

  /// The text the [code] comes to: what it returns, or else what it put in
  /// `message.content`.
  String textOf(String code) {
    run(code);
    final String text;
    switch (type(1)) {
      case LuaType.luaNone || LuaType.luaNil:
        text = stringField('message', 'content');
      case LuaType.luaString || LuaType.luaNumber:
        text = toStr(1)!;
      case _:
        throw LuaScriptException('it returned a ${typeName2(1)}, not a text');
    }
    if (text.trim().isEmpty) {
      throw const LuaScriptException(
        'it has to return a text or set message.content',
      );
    }
    if (text.length > maxTextLength) {
      throw const LuaScriptException('the text is too long');
    }
    return text;
  }

  static const maxTextLength = 4000;

  void _push(Object? value) {
    switch (value) {
      case null:
        pushNil();
      case final bool b:
        pushBoolean(b);
      case final int i:
        pushInteger(i);
      case final List<Object?> list:
        newTable();
        for (final (i, item) in list.indexed) {
          _push(item);
          setI(-2, i + 1);
        }
      case final Map<String, Object?> map:
        newTable();
        for (final MapEntry(:key, :value) in map.entries) {
          _push(value);
          setField(-2, key);
        }
      case _:
        pushString(value.toString());
    }
  }

  // On the web 6 / 2 can't be told from 3, so it's 3 everywhere, not 3.0.
  @override
  String? toStr(int idx) {
    final number = toNumberX(idx);
    if (number == null || super.toIntegerX(idx) != null) {
      return super.toStr(idx);
    }
    if (number.isNaN) return 'nan';
    if (number.isInfinite) return number > 0 ? 'inf' : '-inf';
    // As in stock Lua, so 0.1 + 0.2 is 0.3.
    final rounded = double.parse(number.toStringAsPrecision(14));
    return rounded == rounded.truncateToDouble() && rounded.abs() < 1e15
        ? '${rounded.toInt()}'
        : '$rounded';
  }

  @override
  String? toString2(int idx) {
    if (type(idx) != LuaType.luaNumber) return super.toString2(idx);
    pushString(toStr(idx));
    return toStr(-1);
  }

  @override
  int? toIntegerX(int idx) {
    final integer = super.toIntegerX(idx);
    if (integer != null) return integer;
    final number = toNumberX(idx);
    return number != null &&
            number.abs() <= 9007199254740991 &&
            number == number.truncateToDouble()
        ? number.toInt()
        : null;
  }

  static const _modulus = 2147483647;

  int _nextRandom(LuaState _) {
    // Small enough to be exact in the web's numbers.
    _random = _random * 48271 % _modulus;
    final part = (_random - 1) / (_modulus - 1);
    final arguments = getTop();
    if (arguments == 0) {
      pushNumber(part);
      return 1;
    }
    final low = arguments == 1 ? 1 : checkInteger(1)!;
    final high = checkInteger(arguments == 1 ? 1 : 2)!;
    if (low > high) return error2('interval is empty');
    if (high - low >= _modulus) return error2('interval too large');
    pushInteger(low + (part * (high - low + 1)).floor());
    return 1;
  }
}
