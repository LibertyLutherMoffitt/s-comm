// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

/// What runs programs, compiled to WebAssembly by `assets/<name>/build.sh`.
///
/// Programs run as `python /main.py`, with the project as the root folder.
enum Interpreter {
  python(
    title: 'Python',
    ending: '.py',
    library: 'python314.zip',
    environment: {
      'PYTHONHOME': '/python',
      'PYTHONDONTWRITEBYTECODE': '1',
      'PYTHONUNBUFFERED': '1',
      'PYTHONUTF8': '1',
      'NO_COLOR': '1',
    },
  ),
  lua(
    title: 'Lua',
    ending: '.lua',
    environment: {'LUA_PATH': '/?.lua;/?/init.lua'},
  );

  const Interpreter({
    required this.title,
    required this.ending,
    required this.environment,
    this.library,
  });

  final String title;

  /// Of the names of its programs.
  final String ending;
  final Map<String, String> environment;

  /// Its standard library, if that isn't a part of it. Programs see it in
  /// `/<name>/lib`.
  final String? library;

  /// The one for a file, or null if it's no program.
  static Interpreter? of(String fileName) {
    final name = fileName.toLowerCase();
    for (final interpreter in values) {
      if (name.endsWith(interpreter.ending)) return interpreter;
    }
    return null;
  }
}
