// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:matrix/matrix.dart';

/// The folder of an unpacked Linux release, which the updater replaces with a
/// newer one while s-comm runs from it.
class SCommLinuxBundle {
  final Directory dir;
  final String exeName;

  /// Set once this session has put a newer version in [dir]. The running
  /// version is then in [_old], and still reads its assets from there.
  bool _replaced = false;

  SCommLinuxBundle(String executable)
    : dir = File(executable).parent,
      exeName = executable.split('/').last;

  String get executable => '${dir.path}/$exeName';
  Directory get _old => Directory('${dir.path}.old');
  Directory get _staging => Directory('${dir.path}.update');

  /// The files of an unpacked release and nothing else, so we never move or
  /// delete a folder that holds anything of the user's.
  bool _isBundle(Directory dir) {
    final names = dir.listSync().map((e) => e.path.split('/').last).toSet();
    return names.contains(exeName) &&
        names.contains('data') &&
        names.difference({exeName, 'data', 'lib'}).isEmpty;
  }

  /// Puts the release in [tarball] in place of the current one. False when
  /// that's not possible: the current one is then untouched.
  Future<bool> install(File tarball) async {
    try {
      if (!_isBundle(dir)) return false;
      if (await _staging.exists()) await _staging.delete(recursive: true);
      await _staging.create();
      final tar = await Process.run('tar', [
        '-xzf',
        tarball.path,
        '-C',
        _staging.path,
      ]);
      if (tar.exitCode != 0 || !_isBundle(_staging)) {
        throw FileSystemException('Unexpected release files', _staging.path);
      }
      // The second update of a session replaces one that never ran, and
      // leaves the running version in the .old folder alone.
      final replaced = _replaced ? Directory('${dir.path}.skipped') : _old;
      if (await replaced.exists()) {
        if (!_isBundle(replaced)) return false;
        await replaced.delete(recursive: true);
      }
      await dir.rename(replaced.path);
      try {
        await _staging.rename(dir.path);
      } catch (_) {
        await replaced.rename(dir.path);
        rethrow;
      }
      if (_replaced) await _delete(replaced);
      _replaced = true;
      return true;
    } catch (e, s) {
      Logs().w('Unable to install the s-comm update', e, s);
      return false;
    } finally {
      await _delete(_staging);
    }
  }

  /// Removes the version before this one, once this one runs.
  Future<void> removeOld() async {
    if (_replaced) return;
    if (await _old.exists() && _isBundle(_old)) await _delete(_old);
  }

  Future<void> _delete(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e, s) {
      Logs().w('Unable to remove ${dir.path}', e, s);
    }
  }

  static const _waitThenStart = r'''
i=0
while kill -0 "$1" 2>/dev/null && [ "$i" -lt 100 ]; do
  sleep 0.1
  i=$((i + 1))
done
exec "$2"
''';

  /// Starts [executable] once process [pid] is gone (or after 10 seconds).
  /// Only one s-comm runs at a time: started any sooner, the new one would
  /// just show the old one's window and quit.
  Future<void> startAfter(int pid) => Process.start(
    '/bin/sh',
    ['-c', _waitThenStart, 'sh', '$pid', executable],
    // Not this process's folder, which may be gone by then.
    workingDirectory: Platform.environment['HOME'] ?? '/',
    mode: ProcessStartMode.detached,
  );
}
