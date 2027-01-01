// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// What a running program does.
sealed class RunEvent {
  const RunEvent();
}

/// The interpreter is ready and the program begins.
class RunStarted extends RunEvent {
  const RunStarted();
}

/// Something was printed. Parts of a character can come in two events.
class RunOutput extends RunEvent {
  const RunOutput(this.bytes, {required this.isError});

  final List<int> bytes;
  final bool isError;
}

/// The program waits for a line.
class RunWantsInput extends RunEvent {
  const RunWantsInput();
}

/// The last event.
class RunEnded extends RunEvent {
  const RunEnded(this.code, {this.newFiles = const []});

  /// Null if it was stopped.
  final int? code;

  /// Files the program made, which nobody keeps.
  final List<String> newFiles;
}

/// The interpreter itself broke, rather than the program. Also a last event.
class RunFailed extends RunEvent {
  const RunFailed(this.message);

  final String message;
}

/// A program that runs walled off from this device: it sees the project's
/// files and nothing else, and has no network.
abstract interface class CodeRun {
  /// Answers [RunWantsInput].
  void enter(String text);

  void stop();
}

/// What a program may use, so that it can't take the whole device.
const runMemoryLimit = 512 * 1024 * 1024;
const runFilesLimit = 100 * 1024 * 1024;

/// Whether a file can be given to a program. Names come from other people's
/// apps, which may not have checked them.
bool isSafeCodePath(String name) => !name
    .split('/')
    .any(
      (part) =>
          // Also `.. `, which Windows takes for `..`.
          RegExp(r'^[.\s]*$').hasMatch(part) ||
          RegExp(r'[\\:*?"<>|\x00-\x1f\x7f]').hasMatch(part),
    );
