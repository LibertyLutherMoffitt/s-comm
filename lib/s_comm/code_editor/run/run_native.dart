// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:fluffychat/s_comm/code_editor/run/interpreter.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_events.dart';
import 'package:fluffychat/s_comm/code_editor/run/wasmtime.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Where [hook/build.dart] has a library for.
bool get canRunCode => _canRunCode;
final _canRunCode = switch (Abi.current()) {
  Abi.androidArm64 || Abi.androidX64 => _hasLibrary,
  Abi.linuxX64 || Abi.linuxArm64 || Abi.windowsX64 => _hasLibrary,
  _ => false,
};

/// Android before version 8 can't load it.
bool get _hasLibrary {
  try {
    Native.addressOf<NativeFunction<Handle Function()>>(wasm_config_new);
    return true;
  } catch (_) {
    return false;
  }
}

/// Where the interpreters are unpacked to, for tests.
@visibleForTesting
Directory? interpretersFolder;

CodeRun startCode({
  required Interpreter interpreter,
  required Map<String, String> files,
  required Iterable<String> folders,
  required String program,
  required void Function(RunEvent event) onEvent,
}) => _NativeRun(interpreter, files, folders.toList(), program, onEvent);

/// An [Interpreter], made ready once for as long as the app is open.
class _Ready {
  _Ready(this.engine, this.module, this.folder);

  final Handle engine;
  final Handle module;

  /// With what programs see of it.
  final String folder;

  static final _all = <Interpreter, Future<_Ready>>{};

  static Future<_Ready> load(Interpreter interpreter) =>
      _all[interpreter] ??= _load(interpreter).onError((e, s) {
        _all.remove(interpreter);
        return Future.error(e!, s);
      });

  static Future<_Ready> _load(Interpreter interpreter) async {
    final Interpreter(:name, library: libraryName) = interpreter;
    final info = await rootBundle.loadString('assets/$name/VERSION');
    final root = interpretersFolder ?? await getApplicationSupportDirectory();
    final folder = Directory(p.join(root.path, name));
    final version = File(p.join(folder.path, 'VERSION'));
    final library = Directory(p.join(folder.path, 'root', 'lib'));
    final config = wasm_config_new();
    wasmtime_config_epoch_interruption_set(config, true);
    final engine = wasm_engine_new_with_config(config);
    // Only s-comm writes to this folder, never the programs it runs. So what
    // is in there can be trusted, which the compiled interpreter has to be.
    final isUnpacked =
        version.existsSync() && version.readAsStringSync() == info;
    if (!isUnpacked) {
      if (folder.existsSync()) folder.deleteSync(recursive: true);
      library.createSync(recursive: true);
      if (libraryName != null) {
        final packed = await _asset(name, libraryName);
        await compute(_unpack, (packed, p.join(library.path, libraryName)));
      }
    }
    final compiled = p.join(folder.path, '$name.compiled');
    var module = isUnpacked
        ? await compute(_openCompiled, (engine.address, compiled))
        : 0;
    if (module == 0) {
      // Also after an update of Wasmtime, or on another processor.
      final packed = await _asset(name, '$name.wasm');
      module = await compute(_compile, (engine.address, packed, compiled));
    }
    if (!isUnpacked) version.writeAsStringSync(info);
    return _Ready(
      engine,
      Pointer.fromAddress(module),
      p.join(folder.path, 'root'),
    );
  }

  static Future<Uint8List> _asset(String folder, String name) async =>
      Uint8List.sublistView(await rootBundle.load('assets/$folder/$name.gz'));

  static void _unpack((Uint8List, String) task) =>
      File(task.$2).writeAsBytesSync(gzip.decode(task.$1));

  static int _openCompiled((int, String) task) => using((arena) {
    final (engine, path) = task;
    if (!File(path).existsSync()) return 0;
    final module = arena<Handle>();
    final error = wasmtime_module_deserialize_file(
      Pointer.fromAddress(engine),
      path.toNativeUtf8(allocator: arena).cast(),
      module,
    );
    if (error == nullptr) return module.value.address;
    wasmtime_error_delete(error);
    return 0;
  });

  /// Takes some seconds, so the result is kept in [path].
  static int _compile((int, Uint8List, String) task) => using((arena) {
    final (engine, packed, path) = task;
    final wasm = gzip.decode(packed);
    final bytes = arena<Uint8>(wasm.length);
    bytes.asTypedList(wasm.length).setAll(0, wasm);
    final module = arena<Handle>();
    _check(
      wasmtime_module_new(
        Pointer.fromAddress(engine),
        bytes,
        wasm.length,
        module,
      ),
    );
    final compiled = arena<ByteVec>();
    _check(wasmtime_module_serialize(module.value, compiled));
    final part = File('$path.part');
    try {
      part.writeAsBytesSync(compiled.ref.data.asTypedList(compiled.ref.size));
      part.renameSync(path);
    } on FileSystemException {
      // Then the next start takes as long again.
    }
    wasm_byte_vec_delete(compiled);
    return module.value.address;
  });
}

class _NativeRun implements CodeRun {
  _NativeRun(
    this._interpreter,
    this._files,
    this._folders,
    this._program,
    this._onEvent,
  ) {
    _run();
  }

  final Interpreter _interpreter;
  final Map<String, String> _files;
  final List<String> _folders;
  final String _program;
  final void Function(RunEvent event) _onEvent;

  /// Freed once the program has ended, and then null.
  Pointer<_Shared>? _shared = calloc<_Shared>();
  Handle? _engine;
  final _input = BytesBuilder();
  bool _wantsInput = false;

  Future<void> _run() async {
    final port = ReceivePort();
    RunEvent? end;
    try {
      final ready = await _Ready.load(_interpreter);
      final engine = _engine = ready.engine;
      if (_shared!.ref.isStopped != 0) {
        end = const RunEnded(null);
        return;
      }
      _onEvent(const RunStarted());
      // Ends with a null, also when the isolate dies.
      await Isolate.spawn(
        _runProgram,
        _Start(
          engine: engine.address,
          module: ready.module.address,
          shared: _shared!.address,
          interpreter: _interpreter,
          folder: ready.folder,
          files: _files,
          folders: _folders,
          program: _program,
          port: port.sendPort,
        ),
        onExit: port.sendPort,
      );
      await for (final message in port) {
        if (message is! RunEvent) break;
        switch (message) {
          case RunOutput(:final bytes):
            _shared!.ref.received += bytes.length;
            _onEvent(message);
          case RunWantsInput():
            _wantsInput = true;
            _giveInput();
          case RunStarted():
            break;
          case RunEnded() || RunFailed():
            end = message;
        }
      }
    } catch (e) {
      end = RunFailed('$e');
    } finally {
      port.close();
      final shared = _shared!;
      _shared = null;
      calloc.free(shared);
      _onEvent(end ?? RunFailed('${_interpreter.title} ended unexpectedly'));
    }
  }

  void _giveInput() {
    final shared = _shared;
    if (shared == null || !_wantsInput) return;
    if (_input.isEmpty) return _onEvent(const RunWantsInput());
    final bytes = _input.takeBytes();
    final n = min(bytes.length, _inputSize);
    for (var i = 0; i < n; i++) {
      shared.ref.input[i] = bytes[i];
    }
    _input.add(bytes.sublist(n));
    _wantsInput = false;
    shared.ref.inputLength = n;
  }

  @override
  void enter(String text) {
    _input.add(utf8.encode('$text\n'));
    _giveInput();
  }

  @override
  void stop() {
    final shared = _shared;
    if (shared == null) return;
    shared.ref.isStopped = 1;
    final engine = _engine;
    if (engine != null) wasmtime_engine_increment_epoch(engine);
  }
}

const _inputSize = 4096;

/// How the app talks to a program, whose isolate can't receive messages while
/// it runs.
final class _Shared extends Struct {
  @Int32()
  external int isStopped;

  /// More than 0 once there is something in [input].
  @Int32()
  external int inputLength;

  /// How much output arrived, so that endless output doesn't pile up.
  @Int64()
  external int received;
  @Array(_inputSize)
  external Array<Uint8> input;
}

class _Start {
  const _Start({
    required this.engine,
    required this.module,
    required this.shared,
    required this.interpreter,
    required this.folder,
    required this.files,
    required this.folders,
    required this.program,
    required this.port,
  });

  final int engine;
  final int module;
  final int shared;
  final Interpreter interpreter;
  final String folder;
  final Map<String, String> files;
  final List<String> folders;
  final String program;
  final SendPort port;
}

void _runProgram(_Start start) {
  final folder = Directory.systemTemp.createTempSync('s-comm-run-');
  RunEvent end;
  try {
    for (final name in start.folders) {
      if (!isSafeCodePath(name)) continue;
      Directory(
        p.joinAll([folder.path, ...name.split('/')]),
      ).createSync(recursive: true);
    }
    for (final MapEntry(key: name, value: text) in start.files.entries) {
      if (!isSafeCodePath(name)) continue;
      File(p.joinAll([folder.path, ...name.split('/')]))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    }
    final code = using((arena) => _Program(start, arena).run(folder.path));
    end = RunEnded(code, newFiles: _newFiles(folder, start.files));
  } catch (e) {
    end = RunFailed('$e');
  }
  try {
    folder.deleteSync(recursive: true);
  } on FileSystemException {
    // The system cleans up its temporary files too.
  }
  start.port.send(end);
}

List<String> _newFiles(Directory folder, Map<String, String> files) => [
  for (final entry in folder.listSync(recursive: true, followLinks: false))
    if (entry is File)
      p.split(p.relative(entry.path, from: folder.path)).join('/'),
]..removeWhere(files.containsKey);

/// One run of a program. Wasmtime gives it its files and the time, and nothing
/// else. What it prints, reads and sleeps comes here (assets/python/s_comm.c).
class _Program {
  _Program(this.start, this.arena)
    : shared = Pointer.fromAddress(start.shared),
      engine = Pointer.fromAddress(start.engine);

  final _Start start;
  final Arena arena;
  final Pointer<_Shared> shared;
  final Handle engine;
  late final _memoryName = _name('memory');
  late final _memory = arena<Extern>();
  final _input = <int>[];
  int _sent = 0;
  int _written = 0;

  Name _name(String name) => name.toNativeUtf8(allocator: arena).cast();

  Pointer<Name> _names(Iterable<String> names) {
    final list = arena<Name>(names.length);
    for (final (i, name) in names.indexed) {
      list[i] = _name(name);
    }
    return list;
  }

  /// Returns the exit code, or null if it was stopped.
  int? run(String folder) {
    final linker = wasmtime_linker_new(engine);
    final store = wasmtime_store_new(engine, nullptr, nullptr);
    final callbacks = <NativeCallable<HostFunction>>[];

    /// [params] and [results] have an i for 32 bits and an I for 64.
    void define(
      String name,
      String params,
      String results,
      Handle Function(Handle caller, Pointer<Int64> args) function,
    ) {
      final callback = NativeCallable<HostFunction>.isolateLocal((
        Handle _,
        Handle caller,
        Pointer<Int64> args,
        int _,
      ) {
        try {
          return function(caller, args);
        } catch (e) {
          // Such as an address outside the program's memory.
          return _trap('$name: $e');
        }
      });
      callbacks.add(callback);
      final type = wasm_functype_new(_types(params), _types(results));
      _check(
        wasmtime_linker_define_func_unchecked(
          linker,
          _name('s_comm'),
          6,
          _name(name),
          name.length,
          type,
          callback.nativeFunction,
          nullptr,
          nullptr,
        ),
      );
      wasm_functype_delete(type);
    }

    try {
      final context = wasmtime_store_context(store);
      wasmtime_store_limiter(store, runMemoryLimit, -1, -1, -1, -1);
      // stop() sets the flag first, so it's seen here or ends the program.
      wasmtime_context_set_epoch_deadline(context, 1);
      if (shared.ref.isStopped != 0) return null;

      final wasi = wasi_config_new();
      final Interpreter(:name, :environment) = start.interpreter;
      final args = [name, '/${start.program}'];
      wasi_config_set_argv(wasi, args.length, _names(args));
      wasi_config_set_env(
        wasi,
        environment.length,
        _names(environment.keys),
        _names(environment.values),
      );
      if (!wasi_config_preopen_dir(wasi, _name(folder), _name('/'), true) ||
          !wasi_config_preopen_dir(
            wasi,
            _name(start.folder),
            _name('/$name'),
            false,
          )) {
        throw StateError('Can’t open the folder of the program');
      }
      _check(wasmtime_context_set_wasi(context, wasi));
      _check(wasmtime_linker_define_wasi(linker));
      define('write', 'iii', '', _write);
      define('read', 'ii', 'i', _read);
      define('sleep', 'I', '', _sleep);
      define('reserve', 'I', 'i', _reserve);

      final trap = arena<Handle>();
      final instance = arena<Uint64>(2);
      _check(
        wasmtime_linker_instantiate(
          linker,
          context,
          Pointer.fromAddress(start.module),
          instance,
          trap,
        ),
      );
      if (trap.value != nullptr) return _ended(nullptr, trap.value);
      final main = arena<Extern>();
      if (!wasmtime_instance_export_get(
        context,
        instance,
        _name('_start'),
        6,
        main,
      )) {
        throw StateError('$name has no start');
      }
      final error = wasmtime_func_call_unchecked(
        context,
        _of(main),
        arena<Int64>(2),
        0,
        trap,
      );
      return _ended(error, trap.value);
    } finally {
      wasmtime_store_delete(store);
      wasmtime_linker_delete(linker);
      for (final callback in callbacks) {
        callback.close();
      }
    }
  }

  int? _ended(Handle error, Handle trap) {
    if (error != nullptr) {
      final status = arena<Int>();
      if (wasmtime_error_exit_status(error, status)) {
        wasmtime_error_delete(error);
        return status.value;
      }
      // Also for a trap from _wait.
      final message = _errorText(error);
      if (shared.ref.isStopped != 0) return null;
      throw StateError(message);
    }
    if (trap == nullptr) return 0;
    final code = arena<Uint8>();
    final isInterrupt =
        wasmtime_trap_code(trap, code) && code.value == trapInterrupt;
    final message = arena<ByteVec>();
    wasm_trap_message(trap, message);
    final text = _text(message);
    wasm_trap_delete(trap);
    if (isInterrupt || shared.ref.isStopped != 0) return null;
    throw StateError(text);
  }

  Pointer<ByteVec> _types(String kinds) {
    final types = arena<Handle>(kinds.length);
    for (var i = 0; i < kinds.length; i++) {
      types[i] = wasm_valtype_new(kinds[i] == 'I' ? 1 : 0);
    }
    final out = arena<ByteVec>();
    wasm_valtype_vec_new(out, kinds.length, types);
    return out;
  }

  /// What [value] holds comes after its kind, which takes 8 bytes.
  static Handle _of(Pointer<Extern> value) =>
      Handle.fromAddress(value.address + 8);

  static int _arg(Pointer<Int64> args, int i) =>
      (args + i * 2).cast<Uint32>().value;

  /// A part of the program's memory, which Dart checks is inside. The memory
  /// moves when it grows, so it's asked for each time.
  Uint8List _bytes(Handle caller, int start, int length) {
    if (!wasmtime_caller_export_get(caller, _memoryName, 6, _memory) ||
        _memory.ref.kind != externMemory) {
      throw StateError('no memory');
    }
    final context = wasmtime_caller_context(caller);
    final all = wasmtime_memory_data(
      context,
      _of(_memory),
    ).asTypedList(wasmtime_memory_data_size(context, _of(_memory)));
    return Uint8List.sublistView(all, start, start + length);
  }

  Handle _trap(String message) => using((arena) {
    final text = message.toNativeUtf8(allocator: arena);
    return wasmtime_trap_new(text.cast(), text.length);
  });

  /// Waits until [isDone]. Returns a trap if the program is stopped meanwhile.
  Handle _wait(bool Function() isDone) {
    while (!isDone()) {
      if (shared.ref.isStopped != 0) return _trap('stopped');
      sleep(const Duration(milliseconds: 10));
    }
    return nullptr;
  }

  Handle _write(Handle caller, Pointer<Int64> args) {
    final bytes = Uint8List.fromList(
      _bytes(caller, _arg(args, 1), _arg(args, 2)),
    );
    _sent += bytes.length;
    start.port.send(RunOutput(bytes, isError: _arg(args, 0) != 0));
    return _wait(() => _sent - shared.ref.received < 64 * 1024);
  }

  Handle _read(Handle caller, Pointer<Int64> args) {
    if (_input.isEmpty) {
      start.port.send(const RunWantsInput());
      final trap = _wait(() => shared.ref.inputLength > 0);
      if (trap != nullptr) return trap;
      // The other thread writes the text before the length. This gives its
      // processor the time to show both.
      sleep(const Duration(milliseconds: 1));
      for (var i = 0; i < shared.ref.inputLength; i++) {
        _input.add(shared.ref.input[i]);
      }
      shared.ref.inputLength = 0;
    }
    final n = min(_arg(args, 1), _input.length);
    _bytes(caller, _arg(args, 0), n).setAll(0, _input.take(n));
    _input.removeRange(0, n);
    args.cast<Int32>().value = n;
    return nullptr;
  }

  Handle _sleep(Handle caller, Pointer<Int64> args) {
    final time = args.cast<Uint64>().value ~/ 1000;
    final watch = Stopwatch()..start();
    return _wait(() {
      // Less than 0 for times that are too big for a number.
      final left = time < 0 ? 10000 : time - watch.elapsedMicroseconds;
      if (left > 0 && left < 10000) sleep(Duration(microseconds: left));
      return left < 10000;
    });
  }

  Handle _reserve(Handle caller, Pointer<Int64> args) {
    final size = args.value;
    final fits = size >= 0 && size <= runFilesLimit - _written;
    if (fits) _written += size;
    args.cast<Int32>().value = fits ? 1 : 0;
    return nullptr;
  }
}

String _text(Pointer<ByteVec> bytes) {
  final text = utf8.decode(
    bytes.ref.data.asTypedList(bytes.ref.size),
    allowMalformed: true,
  );
  wasm_byte_vec_delete(bytes);
  return text.replaceAll('\x00', '');
}

String _errorText(Handle error) => using((arena) {
  final message = arena<ByteVec>();
  wasmtime_error_message(error, message);
  wasmtime_error_delete(error);
  return _text(message);
});

void _check(Handle error) {
  if (error != nullptr) throw StateError(_errorText(error));
}
