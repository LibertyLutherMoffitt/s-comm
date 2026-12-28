// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/nix_updates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final tags = [
    {
      'name': 'v0.2.0',
      'commit': {'sha': 'c2'},
    },
    {
      'name': 'v0.1.1',
      'commit': {'sha': 'c11'},
    },
    {
      'name': 'v0.1.0',
      'commit': {'sha': 'c1'},
    },
    // Nor do unstable builds: they're tags on s-comm, not releases.
    {
      'name': 'v0.2.1-unstable.1',
      'commit': {'sha': 'u1'},
    },
    // FluffyChat's own tags don't count.
    {
      'name': 'v2.12.0-rc1',
      'commit': {'sha': 'f1'},
    },
  ];

  Future<Object?> Function(String) api(Map<String, Object?> compare) =>
      (path) async {
        if (path.startsWith('/tags')) {
          return path.endsWith('page=1') ? tags : <Object>[];
        }
        if (path.startsWith('/compare/')) return compare;
        return null;
      };

  test('a release build counts newer releases', () async {
    final updates = await SCommNixUpdates.countUpdates('c1', api({}));
    expect(updates!.releases, isTrue);
    expect(updates.count, 2);
  });

  test('the newest release has nothing to update', () async {
    final updates = await SCommNixUpdates.countUpdates('c2', api({}));
    expect(updates!.count, 0);
  });

  test('an s-comm build counts newer commits', () async {
    final updates = await SCommNixUpdates.countUpdates(
      'abc',
      api({'status': 'ahead', 'ahead_by': 7, 'html_url': 'https://x'}),
    );
    expect(updates!.releases, isFalse);
    expect(updates.count, 7);
    expect(updates.description, startsWith('7 new commits'));
  });

  test('a build not from s-comm shows nothing', () async {
    expect(
      await SCommNixUpdates.countUpdates(
        'abc',
        api({'status': 'diverged', 'ahead_by': 3, 'html_url': 'https://x'}),
      ),
      isNull,
    );
    expect(
      await SCommNixUpdates.countUpdates('abc', (path) async => null),
      isNull,
    );
  });

  test('a build of an unstable tag counts commits, not releases', () async {
    final updates = await SCommNixUpdates.countUpdates(
      'u1',
      api({'status': 'ahead', 'ahead_by': 2, 'html_url': 'https://x'}),
    );
    expect(updates!.releases, isFalse);
    expect(updates.count, 2);
  });

  test('reads every page of tags', () async {
    final pages = <String>[];
    final updates = await SCommNixUpdates.countUpdates('c1', (path) async {
      pages.add(path);
      if (path.endsWith('page=1')) {
        return [
          for (var i = 100; i > 0; i--)
            {
              'name': 'v0.2.1-unstable.$i',
              'commit': {'sha': 'u$i'},
            },
        ];
      }
      if (path.endsWith('page=2')) return tags;
      return <Object>[];
    });
    expect(pages, hasLength(2));
    expect(updates!.releases, isTrue);
    expect(updates.count, 2);
  });
}
