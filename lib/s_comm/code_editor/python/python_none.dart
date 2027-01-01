// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/code_editor/python/python_run.dart';

bool get canRunPython => false;

PythonRun startPython({
  required Map<String, String> files,
  required String program,
  required void Function(PythonEvent event) onEvent,
}) => throw UnsupportedError('Python can’t run here');
