// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/code_editor/python/python_none.dart'
    if (dart.library.io) 'package:fluffychat/s_comm/code_editor/python/python_native.dart'
    if (dart.library.js_interop) 'package:fluffychat/s_comm/code_editor/python/python_web.dart'
    as system;
import 'package:fluffychat/s_comm/code_editor/python/python_run.dart';

/// Whether this system has a sandbox for Python.
bool get canRunPython => system.canRunPython;

/// Runs [program], which is one of [files], until it ends or is stopped.
PythonRun startPython({
  required Map<String, String> files,
  required String program,
  required void Function(PythonEvent event) onEvent,
}) => system.startPython(files: files, program: program, onEvent: onEvent);
