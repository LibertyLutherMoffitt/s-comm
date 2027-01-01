// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/code_editor/run/interpreter.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_events.dart';

bool get canRunCode => false;

CodeRun startCode({
  required Interpreter interpreter,
  required Map<String, String> files,
  required Iterable<String> folders,
  required String program,
  required void Function(RunEvent event) onEvent,
}) => throw UnsupportedError('Programs can’t run here');
