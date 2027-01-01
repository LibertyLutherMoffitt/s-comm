// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:fluffychat/s_comm/code_editor/run/interpreter.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_events.dart';

bool get canRunCode => true;

CodeRun startCode({
  required Interpreter interpreter,
  required Map<String, String> files,
  required Iterable<String> folders,
  required String program,
  required void Function(RunEvent event) onEvent,
}) => _WebRun(interpreter, files, folders, program, onEvent);

/// A program in a worker of its own (assets/python/worker.js).
class _WebRun implements CodeRun {
  _WebRun(
    this._interpreter,
    Map<String, String> files,
    Iterable<String> folders,
    String program,
    void Function(RunEvent event) onEvent,
  ) : _onEvent = onEvent {
    _worker
      ..onmessage = ((_MessageEvent event) => _receive(event.data)).toJS
      ..onerror = ((JSAny? _) {
        _end(RunFailed('${_interpreter.title} could not be loaded'));
      }).toJS
      ..postMessage(
        _Start(
          name: _interpreter.name,
          libraryName: _interpreter.library,
          module: _loaded[_interpreter]?.module,
          library: _loaded[_interpreter]?.library,
          files: [
            for (final MapEntry(:key, :value) in files.entries)
              if (isSafeCodePath(key)) [key.toJS, value.toJS].toJS,
          ].toJS,
          folders: [
            for (final name in folders)
              if (isSafeCodePath(name)) name.toJS,
          ].toJS,
          program: program,
          environment: [
            for (final MapEntry(:key, :value)
                in _interpreter.environment.entries)
              '$key=$value'.toJS,
          ].toJS,
          filesLimit: runFilesLimit,
        ),
      );
  }

  /// What the first program of each loaded.
  static final _loaded = <Interpreter, ({JSAny? module, JSAny? library})>{};

  final Interpreter _interpreter;

  final void Function(RunEvent event) _onEvent;
  final _worker = _Worker(
    ui_web.assetManager.getAssetUrl('assets/python/worker.js'),
    _WorkerOptions(type: 'module'),
  );
  bool _hasEnded = false;

  void _receive(_Message message) {
    if (_hasEnded) return;
    switch (message.type) {
      case 'loaded':
        _loaded[_interpreter] = (
          module: message.module,
          library: message.library,
        );
      case 'started':
        _onEvent(const RunStarted());
      case 'output':
        for (final part in message.parts.toDart) {
          final bytes = BytesBuilder(copy: false);
          for (final data in part.data.toDart) {
            bytes.add(data.toDart);
          }
          _onEvent(RunOutput(bytes.takeBytes(), isError: part.isError));
        }
      case 'wantsInput':
        _onEvent(const RunWantsInput());
      case 'noInput':
        _onEvent(
          RunOutput(
            utf8.encode(
              'This browser can’t ask for input. Update it, or use '
              'the s-comm app.\n',
            ),
            isError: true,
          ),
        );
      case 'ended':
        _end(
          RunEnded(
            message.code,
            newFiles: [for (final name in message.newFiles.toDart) name.toDart],
          ),
        );
      case 'failed':
        _end(RunFailed(message.message));
    }
  }

  void _end(RunEvent event) {
    if (_hasEnded) return;
    _hasEnded = true;
    _worker.terminate();
    _onEvent(event);
  }

  @override
  void enter(String text) {
    if (_hasEnded) return;
    _worker.postMessage(
      _Input(type: 'input', bytes: utf8.encode('$text\n').toJS),
    );
  }

  @override
  void stop() => _end(const RunEnded(null));
}

@JS('Worker')
extension type _Worker._(JSObject _) implements JSObject {
  external _Worker(String url, _WorkerOptions options);
  external set onmessage(JSFunction listener);
  external set onerror(JSFunction listener);
  external void postMessage(JSAny message);
  external void terminate();
}

extension type _WorkerOptions._(JSObject _) implements JSObject {
  external _WorkerOptions({String type});
}

extension type _Start._(JSObject _) implements JSObject {
  external _Start({
    String name,
    String? libraryName,
    JSAny? module,
    JSAny? library,
    JSArray<JSArray<JSString>> files,
    JSArray<JSString> folders,
    String program,
    JSArray<JSString> environment,
    int filesLimit,
  });
}

extension type _Input._(JSObject _) implements JSObject {
  external _Input({String type, JSUint8Array bytes});
}

extension type _MessageEvent._(JSObject _) implements JSObject {
  external _Message get data;
}

/// What worker.js sends. Each type has some of these.
extension type _Message._(JSObject _) implements JSObject {
  external String get type;
  external JSAny? get module;
  external JSAny? get library;
  external JSArray<_Part> get parts;
  external int get code;
  external JSArray<JSString> get newFiles;
  external String get message;
}

extension type _Part._(JSObject _) implements JSObject {
  external bool get isError;
  external JSArray<JSUint8Array> get data;
}
