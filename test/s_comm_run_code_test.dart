// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffychat/s_comm/code_editor/run/code_program.dart';
import 'package:fluffychat/s_comm/code_editor/run/interpreter.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_events.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [code] as main.py, or main.lua, and returns what came out of it.
Future<({String out, String err, RunEvent end})> run(
  String code, {
  Interpreter interpreter = Interpreter.python,
  List<String> folders = const [],
  Map<String, String> files = const {},
  List<String> input = const [],
  void Function(CodeRun run, RunEvent event)? onEvent,
}) async {
  final end = Completer<RunEvent>();
  final out = BytesBuilder();
  final err = BytesBuilder();
  final lines = [...input];
  late final CodeRun program;
  final main = 'main${interpreter.ending}';
  program = startCode(
    interpreter: interpreter,
    files: {main: code, ...files},
    folders: folders,
    program: main,
    onEvent: (event) {
      switch (event) {
        case RunOutput(:final bytes, :final isError):
          (isError ? err : out).add(bytes);
        case RunWantsInput():
          if (lines.isNotEmpty) program.enter(lines.removeAt(0));
        case RunEnded() || RunFailed():
          end.complete(event);
        case RunStarted():
      }
      onEvent?.call(program, event);
    },
  );
  return (
    end: await end.future.timeout(const Duration(seconds: 60)),
    out: utf8.decode(out.takeBytes()),
    err: utf8.decode(err.takeBytes()),
  );
}

class _FakeRun implements CodeRun {
  final entered = <String>[];
  bool isStopped = false;

  @override
  void enter(String text) => entered.add(text);

  @override
  void stop() => isStopped = true;
}

int? exitCodeOf(RunEvent end) =>
    end is RunEnded ? end.code : fail((end as RunFailed).message);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final folder = Directory.systemTemp.createTempSync('run-test');
  interpretersFolder = folder;
  tearDownAll(() => folder.deleteSync(recursive: true));

  test('runs a program of several files', () async {
    final result = await run(
      'import util\nfrom lib.more import x\nprint(util.greet("Zoë"), x)\n'
      'print(open("data.txt").read())',
      files: {
        'util.py': 'def greet(name): return f"hi {name} 🐍"',
        'lib/more.py': 'x = 42',
        'data.txt': 'some data',
      },
    );
    expect(result.err, '');
    expect(result.out, 'hi Zoë 🐍 42\nsome data\n');
    expect(exitCodeOf(result.end), 0);
  });

  test('shows errors and exit codes', () async {
    final result = await run('def f():\n    1 / 0\nf()');
    expect(result.err, contains('File "/main.py", line 2, in f'));
    expect(result.err, contains('ZeroDivisionError'));
    expect(exitCodeOf(result.end), 1);
    expect(exitCodeOf((await run('import sys; sys.exit(3)')).end), 3);
  });

  test('has the standard library', () async {
    final result = await run('''
import asyncio, collections, csv, dataclasses, datetime, decimal, enum
import functools, hashlib, itertools, json, math, pathlib, random, re
import statistics, string, textwrap, time, typing, unittest, uuid
print(hashlib.sha256(b"a").hexdigest()[:8], json.dumps({"a": [1, None]}))
async def f():
    await asyncio.sleep(0.05)
    return "slept"
print(asyncio.run(f()))
''');
    expect(result.err, '');
    expect(result.out, 'ca978112 {"a": [1, null]}\nslept\n');
  });

  test('asks for input', () async {
    final long = 'x' * 10000;
    final result = await run(
      'a = input("Name? ")\nb = input()\nprint(a, len(b))',
      input: ['Zoë', long],
    );
    expect(result.out, 'Name? Zoë 10000\n');
  });

  test('sleeps as long as it should', () async {
    final result = await run('''
import time
t = time.monotonic()
time.sleep(0.3)
d = time.monotonic() - t
print("ok" if 0.28 < d < 0.6 else d)
''');
    expect(result.out, 'ok\n');
  });

  for (final (name, code) in [
    ('a loop', 'print("x")\nwhile True: pass'),
    ('a sleep', 'import time\nprint("x")\ntime.sleep(1000)'),
    ('waiting for input', 'print("x")\ninput()'),
    ('endless output', 'while True: print("x" * 1000)'),
    ('a slow pattern', 'import re\nprint("x")\nre.match("(a+)+b", "a" * 60)'),
  ]) {
    test('stops $name', () async {
      var isStopping = false;
      final result = await run(
        code,
        onEvent: (run, event) {
          if (event is! RunOutput || isStopping) return;
          isStopping = true;
          Timer(const Duration(milliseconds: 200), run.stop);
        },
      );
      expect(exitCodeOf(result.end), null);
    });
  }

  test('stops before it started', () async {
    final result = await run(
      'while True: pass',
      onEvent: (run, event) => run.stop(),
    );
    expect(exitCodeOf(result.end), null);
  });

  test('sees nothing of this device', () async {
    final result = await run(
      r'''
import os
def attempt(what, f):
    try: print(what, f())
    except BaseException as e: print(what, type(e).__name__)
print(sorted(os.listdir("/")), dict(os.environ).keys() - {
    "PYTHONHOME", "PYTHONDONTWRITEBYTECODE", "PYTHONUNBUFFERED", "PYTHONUTF8",
    "NO_COLOR"})
attempt("passwd", lambda: open("/etc/passwd").read())
attempt("up", lambda: open("/../../../etc/passwd").read())
attempt("up2", lambda: os.listdir("/lib/../../.."))
def link():
    os.symlink("/etc/passwd", "link")
    return open("link").read()
attempt("link", link)
def link2():
    os.symlink("../../../../../../etc/passwd", "link2")
    return open("link2").read()
attempt("link2", link2)
attempt("library", lambda: open("/python/lib/python314.zip", "ab").write(b"x"))
attempt("library2", lambda: os.remove("/python/lib/python314.zip"))
def net():
    import socket
    socket.create_connection(("1.1.1.1", 80), 1)
attempt("net", net)
def process():
    import subprocess
    subprocess.run(["ls"])
attempt("process", process)
attempt("system", lambda: os.system("ls"))
''',
      files: {'lib/a.py': '', '../out.py': '', '/abs.py': ''},
    );
    expect(result.err, '');
    final lines = const LineSplitter().convert(result.out);
    expect(lines.first, "['lib', 'main.py'] set()");
    expect(lines.skip(1), hasLength(10));
    for (final line in lines.skip(1)) {
      expect(line, matches(r'^\w+ \w*(Error|NotFound|OSError)\w*$'));
    }
    expect(File('${Directory.systemTemp.path}/out.py').existsSync(), false);
  });

  test('can’t take all memory or space', () async {
    final result = await run('''
try:
    x = bytearray(900_000_000)
except MemoryError: print("memory")
try:
    with open("big", "wb") as f:
        for _ in range(300): f.write(bytes(1_000_000))
except OSError as e: print("space", e.errno)
try:
    def f(): f()
    f()
except RecursionError: print("depth")
''');
    expect(result.err, '');
    expect(result.out, 'memory\nspace 51\ndepth\n');
    expect((result.end as RunEnded).newFiles, ['big']);
  });

  group('Lua', () {
    Future<({String out, String err, RunEvent end})> lua(
      String code, {
      Map<String, String> files = const {},
      List<String> folders = const [],
      List<String> input = const [],
      void Function(CodeRun run, RunEvent event)? onEvent,
    }) => run(
      code,
      interpreter: Interpreter.lua,
      files: files,
      folders: folders,
      input: input,
      onEvent: onEvent,
    );

    test('runs a program of several files in folders', () async {
      final result = await lua(
        'local board = require("game.board")\n'
        'print(board.greet("Zoë"), require("lib"), _VERSION)\n'
        'for line in io.lines("data.txt") do print(line) end\n'
        'local f = assert(io.open("out/x.txt", "w"))\n'
        'f:write("x") f:close()\n',
        files: {
          'game/board.lua':
              'local M = {}\n'
              'function M.greet(name) return "hi " .. name .. " 🌙" end\n'
              'return M',
          'lib/init.lua': 'return 42',
          'data.txt': 'some\ndata',
        },
        folders: ['game', 'lib', 'out'],
      );
      expect(result.err, '');
      expect(result.out, 'hi Zoë 🌙\t42\tLua 5.4\nsome\ndata\n');
      expect(exitCodeOf(result.end), 0);
      expect((result.end as RunEnded).newFiles, ['out/x.txt']);
    });

    test('shows errors and exit codes', () async {
      final result = await lua('local function f() error("boom") end\nf()');
      expect(result.err, contains('/main.lua:1: boom'));
      expect(result.err, contains('/main.lua:2: in main chunk'));
      expect(exitCodeOf(result.end), 1);
      expect((await lua('x = = 1')).err, contains("near '='"));
      expect(exitCodeOf((await lua('os.exit(3)')).end), 3);
    });

    test('catches errors, and has coroutines', () async {
      final result = await lua('''
print(pcall(error, "a"))
print(select(2, pcall(function() local x = nil; return x.y end)))
local co = coroutine.wrap(function(a)
  local b = coroutine.yield(a + 1)
  print(pcall(function() coroutine.yield(b * 2); error("in", 0) end))
  error({code = 7})
end)
print(co(1), co(5), co())
''');
      expect(
        result.out,
        'false\ta\n'
        "/main.lua:2: attempt to index a nil value (local 'x')\n"
        'false\tin\n',
      );
      expect(exitCodeOf(result.end), 1);
      final many = await lua('''
local n = 0
for i = 1, 200000 do if not pcall(error) then n = n + 1 end end
print(n)
''');
      expect(many.out, '200000\n');
    });

    test('asks for input after the question is shown', () async {
      var shown = '';
      final result = await lua(
        'io.write("Name? ")\nlocal a = io.read()\n'
        'print("hi " .. a, io.read("n") + 1)',
        input: ['Zoë', '41'],
        onEvent: (_, event) {
          if (event is RunOutput) shown += utf8.decode(event.bytes);
          if (event is RunWantsInput) expect(shown, 'Name? ');
        },
      );
      expect(result.out, 'Name? hi Zoë\t42\n');
    });

    for (final (name, code) in [
      ('a loop', 'print("x") while true do end'),
      (
        'a loop that catches errors',
        '''
print("x")
while true do pcall(function() while true do end end) end''',
      ),
      ('waiting for input', 'print("x") io.read()'),
      ('endless output', 'while true do print("x") end'),
    ]) {
      test('stops $name', () async {
        var isStopping = false;
        final result = await lua(
          code,
          onEvent: (run, event) {
            if (event is! RunOutput || isStopping) return;
            isStopping = true;
            Timer(const Duration(milliseconds: 200), run.stop);
          },
        );
        expect(exitCodeOf(result.end), null);
      });
    }

    test('sees nothing of this device, and can’t take all of it', () async {
      final result = await lua('''
print(io.open("/etc/passwd"))
print(io.open("/../../../etc/passwd"))
print(os.getenv("HOME"), os.getenv("PATH"))
print(os.execute("ls"))
print(pcall(io.popen, "ls"))
print(pcall(require, "socket") and "socket" or "no socket")
print(pcall(function()
  local t = {}
  for i = 1, 1e9 do t[i] = ("x"):rep(1e6) .. i end
end))
collectgarbage()
local function f() return 1 + f() end
print((select(2, pcall(f)):match("stack overflow")))
local big = io.open("big", "wb")
local part, n = ("x"):rep(1000000), 0
while n < 300 and big:write(part) do n = n + 1 end
print(n < 110)
''');
      final lines = const LineSplitter().convert(result.out);
      expect(lines[0], startsWith('nil\t/etc/passwd: '));
      expect(lines[1], startsWith('nil\t/../../../etc/passwd: '));
      expect(lines.skip(2), [
        'nil\tnil',
        startsWith('nil'),
        "false\t'popen' not supported",
        'no socket',
        'false\tnot enough memory',
        'stack overflow',
        'true',
      ]);
      expect(result.err, '');
    });
  });

  test('programs are found by their names', () {
    expect(Interpreter.of('game/main.PY'), Interpreter.python);
    expect(Interpreter.of('main.lua'), Interpreter.lua);
    expect(Interpreter.of('notes.txt'), null);
    expect(Interpreter.of('lua'), null);
  });

  test('only takes names inside the project', () {
    for (final name in ['main.py', 'a/b.py', '.env', 'a b.txt', 'é.py']) {
      expect(isSafeCodePath(name), isTrue, reason: name);
    }
    for (final name in [
      '', '/a', 'a/', 'a//b', '.', '..', '../a', 'a/../b', '.. /a', //
      r'..\a', 'C:a', 'a\x00b',
    ]) {
      expect(isSafeCodePath(name), isFalse, reason: name);
    }
  });

  test('a program keeps what it printed and was told', () {
    final run = _FakeRun();
    late void Function(RunEvent event) send;
    final program = CodeProgram(
      interpreter: Interpreter.python,
      name: 'main.py',
      files: const {},
      start:
          ({
            required interpreter,
            required files,
            required folders,
            required program,
            required onEvent,
          }) {
            send = onEvent;
            return run;
          },
    );
    void output(List<int> bytes, {bool isError = false}) =>
        send(RunOutput(bytes, isError: isError));

    send(const RunStarted());
    final bytes = utf8.encode('é?');
    output(bytes.sublist(0, 1));
    output(bytes.sublist(1));
    send(const RunWantsInput());
    expect(program.wantsInput, isTrue);
    program.enter('yes');
    expect(run.entered, ['yes']);
    output(utf8.encode('oh'), isError: true);
    expect(program.text, [
      (RunTextKind.output, 'é?'),
      (RunTextKind.input, 'yes\n'),
      (RunTextKind.error, 'oh'),
    ]);
    for (var i = 0; i < 100; i++) {
      output(utf8.encode('${'x' * 999}\n'));
    }
    expect(program.isCut, isTrue);
    expect(program.text.fold(0, (n, part) => n + part.$2.length), 50000);
    send(const RunEnded(0, newFiles: ['a.txt']));
    expect(program.result, 'Finished. Files it made aren’t kept: a.txt');
    program.dispose();
    expect(run.isStopped, isTrue);
  });
}
