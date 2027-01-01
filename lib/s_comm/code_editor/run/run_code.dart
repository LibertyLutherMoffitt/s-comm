// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/code_editor/run/interpreter.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_events.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_none.dart'
    if (dart.library.io) 'package:fluffychat/s_comm/code_editor/run/run_native.dart'
    if (dart.library.js_interop) 'package:fluffychat/s_comm/code_editor/run/run_web.dart'
    as system;

/// Whether this system has a sandbox for programs.
bool get canRunCode => system.canRunCode;

/// Runs [program], which is one of [files], until it ends or is stopped. Of
/// [folders] only those without files matter.
CodeRun startCode({
  required Interpreter interpreter,
  required Map<String, String> files,
  required Iterable<String> folders,
  required String program,
  required void Function(RunEvent event) onEvent,
}) => system.startCode(
  interpreter: interpreter,
  files: files,
  folders: folders,
  program: program,
  onEvent: onEvent,
);
