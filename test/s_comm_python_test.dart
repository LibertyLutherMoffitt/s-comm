// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fluffychat/s_comm/code_editor/python/python_native.dart';
import 'package:fluffychat/s_comm/code_editor/python/python_program.dart';
import 'package:fluffychat/s_comm/code_editor/python/python_run.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs [code] as main.py and returns what came out of it.
Future<({String out, String err, PythonEvent end})> run(
  String code, {
  Map<String, String> files = const {},
  List<String> input = const [],
  void Function(PythonRun run, PythonEvent event)? onEvent,
}) async {
  final end = Completer<PythonEvent>();
  final out = BytesBuilder();
  final err = BytesBuilder();
  final lines = [...input];
  late final PythonRun program;
  program = startPython(
    files: {'main.py': code, ...files},
    program: 'main.py',
    onEvent: (event) {
      switch (event) {
        case PythonOutput(:final bytes, :final isError):
          (isError ? err : out).add(bytes);
        case PythonWantsInput():
          if (lines.isNotEmpty) program.enter(lines.removeAt(0));
        case PythonEnded() || PythonFailed():
          end.complete(event);
        case PythonStarted():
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

class _FakeRun implements PythonRun {
  final entered = <String>[];
  bool isStopped = false;

  @override
  void enter(String text) => entered.add(text);

  @override
  void stop() => isStopped = true;
}

int? exitCodeOf(PythonEvent end) =>
    end is PythonEnded ? end.code : fail((end as PythonFailed).message);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final folder = Directory.systemTemp.createTempSync('python-test');
  pythonFolder = folder;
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
          if (event is! PythonOutput || isStopping) return;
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
    expect((result.end as PythonEnded).newFiles, ['big']);
  });

  test('only takes names inside the project', () {
    for (final name in ['main.py', 'a/b.py', '.env', 'a b.txt', 'é.py']) {
      expect(isSafePythonPath(name), isTrue, reason: name);
    }
    for (final name in [
      '', '/a', 'a/', 'a//b', '.', '..', '../a', 'a/../b', '.. /a', //
      r'..\a', 'C:a', 'a\x00b',
    ]) {
      expect(isSafePythonPath(name), isFalse, reason: name);
    }
  });

  test('a program keeps what it printed and was told', () {
    final run = _FakeRun();
    late void Function(PythonEvent event) send;
    final program = PythonProgram(
      name: 'main.py',
      files: const {},
      start: ({required files, required program, required onEvent}) {
        send = onEvent;
        return run;
      },
    );
    void output(List<int> bytes, {bool isError = false}) =>
        send(PythonOutput(bytes, isError: isError));

    send(const PythonStarted());
    final bytes = utf8.encode('é?');
    output(bytes.sublist(0, 1));
    output(bytes.sublist(1));
    send(const PythonWantsInput());
    expect(program.wantsInput, isTrue);
    program.enter('yes');
    expect(run.entered, ['yes']);
    output(utf8.encode('oh'), isError: true);
    expect(program.text, [
      (PythonTextKind.output, 'é?'),
      (PythonTextKind.input, 'yes\n'),
      (PythonTextKind.error, 'oh'),
    ]);
    for (var i = 0; i < 100; i++) {
      output(utf8.encode('${'x' * 999}\n'));
    }
    expect(program.isCut, isTrue);
    expect(program.text.fold(0, (n, part) => n + part.$2.length), 50000);
    send(const PythonEnded(0, newFiles: ['a.txt']));
    expect(program.result, 'Finished. Files it made aren’t kept: a.txt');
    program.dispose();
    expect(run.isStopped, isTrue);
  });
}
