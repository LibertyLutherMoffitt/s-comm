// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// What a running program does.
sealed class PythonEvent {
  const PythonEvent();
}

/// Python is ready and the program begins.
class PythonStarted extends PythonEvent {
  const PythonStarted();
}

/// Something was printed. Parts of a character can come in two events.
class PythonOutput extends PythonEvent {
  const PythonOutput(this.bytes, {required this.isError});

  final List<int> bytes;
  final bool isError;
}

/// `input()` waits for a line.
class PythonWantsInput extends PythonEvent {
  const PythonWantsInput();
}

/// The last event.
class PythonEnded extends PythonEvent {
  const PythonEnded(this.code, {this.newFiles = const []});

  /// Null if it was stopped.
  final int? code;

  /// Files the program made, which nobody keeps.
  final List<String> newFiles;
}

/// Python itself broke, rather than the program. Also a last event.
class PythonFailed extends PythonEvent {
  const PythonFailed(this.message);

  final String message;
}

/// A program that runs walled off from this device: it sees the project's
/// files and nothing else, and has no network.
abstract interface class PythonRun {
  /// Answers [PythonWantsInput].
  void enter(String text);

  void stop();
}

/// What a program may use, so that it can't take the whole device.
const pythonMemoryLimit = 512 * 1024 * 1024;
const pythonFilesLimit = 100 * 1024 * 1024;

/// Programs run as `python /main.py`, with the project as the root folder.
const pythonEnvironment = {
  'PYTHONHOME': '/python',
  'PYTHONDONTWRITEBYTECODE': '1',
  'PYTHONUNBUFFERED': '1',
  'PYTHONUTF8': '1',
  'NO_COLOR': '1',
};

/// Whether a file can be given to a program. Names come from other people's
/// apps, which may not have checked them.
bool isSafePythonPath(String name) => !name
    .split('/')
    .any(
      (part) =>
          // Also `.. `, which Windows takes for `..`.
          RegExp(r'^[.\s]*$').hasMatch(part) ||
          RegExp(r'[\\:*?"<>|\x00-\x1f\x7f]').hasMatch(part),
    );
