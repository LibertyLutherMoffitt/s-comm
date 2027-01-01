// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/s_comm/code_editor/python/python.dart';
import 'package:fluffychat/s_comm/code_editor/python/python_run.dart';
import 'package:flutter/foundation.dart';

enum PythonTextKind { output, error, input }

enum PythonState { loading, running, ended }

/// A program that runs or ran, with what it printed.
class PythonProgram extends ChangeNotifier {
  PythonProgram({
    required Map<String, String> files,
    required this.name,
    @visibleForTesting
    PythonRun Function({
          required Map<String, String> files,
          required String program,
          required void Function(PythonEvent event) onEvent,
        })
        start =
        startPython,
  }) {
    _run = start(files: files, program: name, onEvent: _onEvent);
  }

  /// The file that was started.
  final String name;
  late final PythonRun _run;

  PythonState get state => _state;
  PythonState _state = PythonState.loading;

  bool get wantsInput => _wantsInput;
  bool _wantsInput = false;

  /// What to tell about how it ended.
  String get result => _result;
  String _result = '';

  /// What it printed and was given, without the oldest if it's very long.
  List<(PythonTextKind, String)> get text => _text;
  final _text = <(PythonTextKind, String)>[];
  int _length = 0;

  /// Whether [text] is missing the beginning.
  bool get isCut => _isCut;
  bool _isCut = false;

  @visibleForTesting
  static const maxLength = 50000;

  late final _output = _decoder(PythonTextKind.output);
  late final _errors = _decoder(PythonTextKind.error);
  Timer? _notify;
  bool _isDisposed = false;

  /// Characters can come in pieces.
  ByteConversionSink _decoder(PythonTextKind kind) => const Utf8Decoder(
    allowMalformed: true,
  ).startChunkedConversion(_TextSink((text) => _add(kind, text)));

  void _add(PythonTextKind kind, String text) {
    if (text.isEmpty) return;
    _length += text.length;
    if (_text.lastOrNull case (
      final lastKind,
      final last,
    ) when lastKind == kind && last.length < 2000) {
      _text.last = (kind, last + text);
    } else {
      _text.add((kind, text));
    }
    while (_length > maxLength) {
      _isCut = true;
      final (firstKind, first) = _text.first;
      final extra = _length - maxLength;
      if (first.length > extra) {
        _text.first = (firstKind, first.substring(extra));
        _length -= extra;
      } else {
        _text.removeAt(0);
        _length -= first.length;
      }
    }
  }

  void _onEvent(PythonEvent event) {
    if (_isDisposed) return;
    switch (event) {
      case PythonStarted():
        _state = PythonState.running;
      case PythonOutput(:final bytes, :final isError):
        (isError ? _errors : _output).add(bytes);
      case PythonWantsInput():
        _wantsInput = true;
      case PythonEnded(:final code, :final newFiles):
        _end(switch (code) {
          null => 'Stopped',
          0 => 'Finished',
          _ => 'Ended with an error ($code)',
        }, newFiles);
      case PythonFailed(:final message):
        _add(PythonTextKind.error, '$message\n');
        _end('Python itself failed', const []);
    }
    // Programs can print much faster than it can be drawn.
    _notify ??= Timer(const Duration(milliseconds: 50), () {
      _notify = null;
      notifyListeners();
    });
  }

  void _end(String result, List<String> newFiles) {
    _state = PythonState.ended;
    _wantsInput = false;
    _result = newFiles.isEmpty
        ? result
        : '$result. Files it made aren’t kept: '
              '${newFiles.take(5).join(', ')}${newFiles.length > 5 ? ', …' : ''}';
  }

  void enter(String text) {
    if (_state == PythonState.ended) return;
    _wantsInput = false;
    _add(PythonTextKind.input, '$text\n');
    _run.enter(text);
    notifyListeners();
  }

  void stop() => _run.stop();

  @override
  void dispose() {
    _isDisposed = true;
    _notify?.cancel();
    _run.stop();
    super.dispose();
  }
}

class _TextSink implements Sink<String> {
  const _TextSink(this._add);

  final void Function(String text) _add;

  @override
  void add(String text) => _add(text);

  @override
  void close() {}
}
