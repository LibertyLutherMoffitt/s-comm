// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/s_comm/code_editor/run/interpreter.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_code.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_events.dart';
import 'package:flutter_test/flutter_test.dart';

/// The code editor's Python and Lua, whose library and sandbox depend on the
/// system.
Future<void> runCode(WidgetTester tester) async {
  expect(canRunCode, isTrue);
  Future<(int?, String)> run(
    String code, {
    Interpreter interpreter = Interpreter.python,
    void Function(CodeRun run)? onOutput,
  }) async {
    final end = Completer<int?>();
    final out = StringBuffer();
    late final CodeRun program;
    program = startCode(
      interpreter: interpreter,
      files: {'main': code, 'util.py': 'x = 42', 'lib/util.lua': 'return 42'},
      folders: const [],
      program: 'main',
      onEvent: (event) {
        switch (event) {
          case RunStarted():
            break;
          case RunOutput(:final bytes):
            out.write(utf8.decode(bytes));
            onOutput?.call(program);
          case RunWantsInput():
            program.enter('hi');
          case RunEnded(:final code):
            end.complete(code);
          case RunFailed(:final message):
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
  expect(
    await run(
      'print(io.read(), require("lib.util"), (pcall(error)))',
      interpreter: Interpreter.lua,
    ),
    (0, 'hi\t42\tfalse\n'),
  );
}
