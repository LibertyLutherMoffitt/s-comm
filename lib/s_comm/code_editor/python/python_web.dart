// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'dart:ui_web' as ui_web;

import 'package:fluffychat/s_comm/code_editor/python/python_run.dart';

bool get canRunPython => true;

PythonRun startPython({
  required Map<String, String> files,
  required String program,
  required void Function(PythonEvent event) onEvent,
}) => _WebRun(files, program, onEvent);

/// A program in a worker of its own (assets/python/worker.js).
class _WebRun implements PythonRun {
  _WebRun(
    Map<String, String> files,
    String program,
    void Function(PythonEvent event) onEvent,
  ) : _onEvent = onEvent {
    _worker
      ..onmessage = ((_MessageEvent event) => _receive(event.data)).toJS
      ..onerror = ((JSAny? _) {
        _end(const PythonFailed('Python could not be loaded'));
      }).toJS
      ..postMessage(
        _Start(
          module: _module,
          library: _library,
          files: [
            for (final MapEntry(:key, :value) in files.entries)
              if (isSafePythonPath(key)) [key.toJS, value.toJS].toJS,
          ].toJS,
          program: program,
          environment: [
            for (final MapEntry(:key, :value) in pythonEnvironment.entries)
              '$key=$value'.toJS,
          ].toJS,
          filesLimit: pythonFilesLimit,
        ),
      );
  }

  /// Loaded by the first program.
  static JSAny? _module;
  static JSAny? _library;

  final void Function(PythonEvent event) _onEvent;
  final _worker = _Worker(
    ui_web.assetManager.getAssetUrl('assets/python/worker.js'),
    _WorkerOptions(type: 'module'),
  );
  bool _hasEnded = false;

  void _receive(_Message message) {
    if (_hasEnded) return;
    switch (message.type) {
      case 'loaded':
        _module = message.module;
        _library = message.library;
      case 'started':
        _onEvent(const PythonStarted());
      case 'output':
        for (final part in message.parts.toDart) {
          final bytes = BytesBuilder(copy: false);
          for (final data in part.data.toDart) {
            bytes.add(data.toDart);
          }
          _onEvent(PythonOutput(bytes.takeBytes(), isError: part.isError));
        }
      case 'wantsInput':
        _onEvent(const PythonWantsInput());
      case 'noInput':
        _onEvent(
          PythonOutput(
            utf8.encode(
              'This browser can’t ask for input. Update it, or use '
              'the s-comm app.\n',
            ),
            isError: true,
          ),
        );
      case 'ended':
        _end(
          PythonEnded(
            message.code,
            newFiles: [for (final name in message.newFiles.toDart) name.toDart],
          ),
        );
      case 'failed':
        _end(PythonFailed(message.message));
    }
  }

  void _end(PythonEvent event) {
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
  void stop() => _end(const PythonEnded(null));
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
    JSAny? module,
    JSAny? library,
    JSArray<JSArray<JSString>> files,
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
