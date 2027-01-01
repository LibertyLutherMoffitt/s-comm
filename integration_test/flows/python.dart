// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/s_comm/code_editor/python/python.dart';
import 'package:fluffychat/s_comm/code_editor/python/python_run.dart';
import 'package:flutter_test/flutter_test.dart';

/// The code editor's Python, whose library and sandbox depend on the system.
Future<void> python(WidgetTester tester) async {
  expect(canRunPython, isTrue);
  Future<(int?, String)> run(
    String code, {
    void Function(PythonRun run)? onOutput,
  }) async {
    final end = Completer<int?>();
    final out = StringBuffer();
    late final PythonRun program;
    program = startPython(
      files: {'main.py': code, 'util.py': 'x = 42'},
      program: 'main.py',
      onEvent: (event) {
        switch (event) {
          case PythonStarted():
            break;
          case PythonOutput(:final bytes):
            out.write(utf8.decode(bytes));
            onOutput?.call(program);
          case PythonWantsInput():
            program.enter('hi');
          case PythonEnded(:final code):
            end.complete(code);
          case PythonFailed(:final message):
            end.completeError(message);
        }
      },
    );
    final exitCode = await end.future.timeout(const Duration(minutes: 2));
    return (exitCode, '$out');
  }

  final watch = Stopwatch()..start();
  expect(await run('import util\nprint(input(), util.x)'), (0, 'hi 42\n'));
  final first = watch.elapsed;
  watch.reset();
  expect((await run('open("/etc/hosts")')).$1, 1);
  // ignore: avoid_print
  print('Python took $first to start, and then ${watch.elapsed}');
  expect(
    (await run('print(1)\nwhile True: pass', onOutput: (run) => run.stop())).$1,
    null,
  );
  final deep = await run('''
def f(): f()
try: f()
except RecursionError: print("deep")
''');
  expect(deep, (0, 'deep\n'));
}
