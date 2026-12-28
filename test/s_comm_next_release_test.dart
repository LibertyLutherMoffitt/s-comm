// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

@TestOn('linux')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Runs scripts/next-release.sh, which picks the version of each release, in a
/// throwaway repository.
void main() {
  final script = File('scripts/next-release.sh').absolute.path;
  late Directory temp;
  late String repo;
  late String fluffychat;

  String git(String dir, List<String> args) {
    final result = Process.runSync('git', [
      '-c',
      'user.name=test',
      '-c',
      'user.email=test@example.com',
      '-c',
      'commit.gpgsign=false',
      '-c',
      'tag.gpgsign=false',
      ...args,
    ], workingDirectory: dir);
    expect(result.exitCode, 0, reason: '$args: ${result.stderr}');
    return result.stdout as String;
  }

  void commit(String path) {
    final file = File('$repo/$path')..parent.createSync(recursive: true);
    file.writeAsStringSync('x', mode: FileMode.append);
    git(repo, ['add', '-A']);
    git(repo, ['commit', '-qm', path]);
  }

  ProcessResult run(String bump) => Process.runSync(
    script,
    [bump],
    workingDirectory: repo,
    environment: {'FLUFFYCHAT_GIT': fluffychat},
  );

  String next([String bump = 'auto']) {
    final result = run(bump);
    expect(result.exitCode, 0, reason: result.stderr as String);
    return (result.stdout as String).trim();
  }

  setUp(() {
    temp = Directory.systemTemp.createTempSync('next_release');
    repo = '${temp.path}/repo';
    fluffychat = '${temp.path}/fluffychat';
    for (final dir in [repo, fluffychat]) {
      git(temp.path, ['init', '-q', dir]);
      git(dir, ['commit', '-q', '--allow-empty', '-m', 'start']);
    }
    commit('lib/main.dart');
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('an app change is the next patch version', () {
    git(repo, ['tag', 'v0.2.0']);
    commit('lib/main.dart');
    expect(next(), 'v0.2.1');
    expect(next('patch'), 'v0.2.1');
    expect(next('minor'), 'v0.3.0');
    expect(next('major'), 'v1.0.0');
  });

  test('the first release', () => expect(next(), 'v0.0.1'));

  test('nothing to release', () {
    git(repo, ['tag', 'v0.2.0']);
    expect(next(), '');
    expect(next('minor'), '');
    for (final path in [
      'README.md',
      'docs/deep/notes.md',
      '.github/workflows/x.yaml',
      'test/a_test.dart',
      'nix/package.nix',
    ]) {
      commit(path);
    }
    expect(next(), '');
    // Asked for by hand, so there's a reason.
    expect(next('patch'), 'v0.2.1');
  });

  test('an app change counts even when the last merge is only docs', () {
    git(repo, ['tag', 'v0.2.0']);
    commit('android/app/build.gradle.kts');
    commit('README.md');
    expect(next(), 'v0.2.1');
  });

  test('a run for a commit that a newer release has', () {
    commit('lib/main.dart');
    git(repo, ['tag', 'v0.2.0']);
    git(repo, ['checkout', '-q', 'HEAD~1']);
    expect(next(), '');
  });

  test('sorts by number, and carries over 99', () {
    for (final tag in ['v0.2.9', 'v0.2.10']) {
      git(repo, ['tag', tag]);
    }
    commit('lib/main.dart');
    expect(next(), 'v0.2.11');
    git(repo, ['tag', 'v0.2.99', 'HEAD~1']);
    expect(next(), 'v0.3.0');
    git(repo, ['tag', 'v0.99.99', 'HEAD~1']);
    expect(next(), 'v1.0.0');
  });

  test("FluffyChat's tags aren't ours, and their numbers are skipped", () {
    git(fluffychat, ['tag', 'v2.12.0']);
    git(fluffychat, ['tag', '-a', 'v0.2.1', '-m', 'x']);
    for (final tag in ['v0.2.0', 'v2.12.0', 'v2.13.0-rc1', 'vnext']) {
      git(repo, ['tag', tag]);
    }
    commit('lib/main.dart');
    expect(next(), 'v0.2.2');
  });

  test('stops when it can\'t tell which tags are FluffyChat\'s', () {
    fluffychat = '${temp.path}/missing';
    expect(run('auto').exitCode, isNot(0));
    expect(run('auto').stdout, '');
  });

  test('refuses a bump it doesn\'t know', () {
    expect(run('huge').exitCode, isNot(0));
  });

  group('unstable builds', () {
    test('count toward the next patch version', () {
      git(repo, ['tag', 'v0.2.0']);
      expect(next('unstable'), '');
      commit('lib/main.dart');
      expect(next('unstable'), 'v0.2.1-unstable.1');
      git(repo, ['tag', 'v0.2.1-unstable.1']);
      expect(next('unstable'), '');
      commit('lib/main.dart');
      expect(next('unstable'), 'v0.2.1-unstable.2');
    });

    test("don't change which release comes next", () {
      git(repo, ['tag', 'v0.2.0']);
      commit('lib/main.dart');
      git(repo, ['tag', 'v0.2.1-unstable.1']);
      commit('lib/main.dart');
      expect(next(), 'v0.2.1');
      expect(next('minor'), 'v0.3.0');
      git(repo, ['tag', 'v0.2.1']);
      expect(next('unstable'), '');
      commit('lib/main.dart');
      expect(next('unstable'), 'v0.2.2-unstable.1');
    });

    test('need an app change since the last one', () {
      git(repo, ['tag', 'v0.2.0']);
      commit('lib/main.dart');
      git(repo, ['tag', 'v0.2.1-unstable.1']);
      commit('README.md');
      commit('test/a_test.dart');
      expect(next('unstable'), '');
      commit('android/app/build.gradle.kts');
      expect(next('unstable'), 'v0.2.1-unstable.2');
    });

    test('sort by number', () {
      git(repo, ['tag', 'v0.2.0']);
      for (var i = 1; i <= 10; i++) {
        commit('lib/main.dart');
        git(repo, ['tag', 'v0.2.1-unstable.$i']);
      }
      commit('lib/main.dart');
      expect(next('unstable'), 'v0.2.1-unstable.11');
    });

    test('stop after 98', () {
      git(repo, ['tag', 'v0.2.0']);
      commit('lib/main.dart');
      git(repo, ['tag', 'v0.2.1-unstable.98']);
      commit('lib/main.dart');
      final result = run('unstable');
      expect(result.exitCode, isNot(0));
      expect(result.stdout, '');
    });

    test('the very first', () => expect(next('unstable'), 'v0.0.1-unstable.1'));
  });
}
