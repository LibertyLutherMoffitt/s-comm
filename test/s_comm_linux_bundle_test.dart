// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

@TestOn('linux')
library;

import 'dart:io';

import 'package:fluffychat/s_comm/linux_bundle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late Directory app;
  late SCommLinuxBundle bundle;

  void write(String path, String content) => File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  void unpack(String dir, String version) {
    write('$dir/s-comm', '#!/bin/sh\necho $version > "${temp.path}/ran"\n');
    Process.runSync('chmod', ['+x', '$dir/s-comm']);
    write('$dir/data/version', version);
    write('$dir/lib/libapp.so', version);
  }

  File tarball(String version) {
    final dir = '${temp.path}/build-$version';
    unpack(dir, version);
    // As the build workflow packs it.
    final file = '${temp.path}/$version.tar.gz';
    final result = Process.runSync('tar', ['-czf', file, '-C', '$dir/', '.']);
    expect(result.exitCode, 0);
    return File(file);
  }

  String version([String suffix = '']) =>
      File('${app.path}$suffix/data/version').readAsStringSync();

  List<String> folders() =>
      temp
          .listSync()
          .map((e) => e.path.split('/').last)
          .where((name) => name.startsWith('app'))
          .toList()
        ..sort();

  setUp(() {
    temp = Directory.systemTemp.createTempSync('linux_bundle');
    app = Directory('${temp.path}/app');
    unpack(app.path, '1');
    bundle = SCommLinuxBundle('${app.path}/s-comm');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('swaps in the new version, and removes the old one next time', () async {
    expect(await bundle.install(tarball('2')), isTrue);
    expect(version(), '2');
    // Still running from there.
    expect(version('.old'), '1');
    await bundle.removeOld();
    expect(version('.old'), '1');

    await SCommLinuxBundle('${app.path}/s-comm').removeOld();
    expect(folders(), ['app']);
  });

  test('a second update leaves the running version alone', () async {
    expect(await bundle.install(tarball('2')), isTrue);
    expect(await bundle.install(tarball('3')), isTrue);
    expect(version(), '3');
    expect(version('.old'), '1');
    expect(folders(), ['app', 'app.old']);
  });

  test("leaves a folder with the user's files alone", () async {
    write('${app.path}/notes.txt', 'mine');
    expect(await bundle.install(tarball('2')), isFalse);
    expect(version(), '1');
    expect(File('${app.path}/notes.txt').existsSync(), isTrue);
    expect(folders(), ['app']);
  });

  test("never deletes an .old folder that isn't s-comm's", () async {
    write('${app.path}.old/thesis.txt', 'mine');
    expect(await bundle.install(tarball('2')), isFalse);
    await bundle.removeOld();
    expect(version(), '1');
    expect(File('${app.path}.old/thesis.txt').existsSync(), isTrue);
    expect(folders(), ['app', 'app.old']);
  });

  test('a broken download changes nothing', () async {
    final file = File('${temp.path}/broken.tar.gz')..writeAsStringSync('?');
    expect(await bundle.install(file), isFalse);
    expect(version(), '1');
    expect(folders(), ['app']);
  });

  test('restarts only once the old process is gone', () async {
    final old = await Process.start('sleep', ['1']);
    await bundle.install(tarball('2'));
    await bundle.startAfter(old.pid);
    final ran = File('${temp.path}/ran');
    await Future.delayed(const Duration(milliseconds: 500));
    expect(ran.existsSync(), isFalse);
    await old.exitCode;
    for (var i = 0; i < 50 && !ran.existsSync(); i++) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
    expect(ran.readAsStringSync().trim(), '2');
  });
}
