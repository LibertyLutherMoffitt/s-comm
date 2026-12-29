// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/space_emote_packs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const wanted = {
    '!memes:ws42.top': {''},
    '!general:ws42.top': {'', 'cats'},
  };

  test('turns the main space packs on, and remembers which', () {
    final r = spaceEmotePackChanges(
      emoteRooms: {
        'rooms': {
          '!general:ws42.top': {'': {}},
          '!other:example.com': {'x': {}},
        },
      },
      marker: {},
      wanted: wanted,
    )!;
    expect(r.emoteRooms['rooms'], {
      '!general:ws42.top': {'': {}, 'cats': {}},
      '!other:example.com': {'x': {}},
      '!memes:ws42.top': {'': {}},
    });
    // The pack that was on already isn't s-comm's.
    expect(r.marker['added'], {
      '!general:ws42.top': ['cats'],
      '!memes:ws42.top': [''],
    });
  });

  test('nothing to do is no write', () {
    final first = spaceEmotePackChanges(
      emoteRooms: {},
      marker: {},
      wanted: wanted,
    )!;
    expect(
      spaceEmotePackChanges(
        emoteRooms: first.emoteRooms,
        marker: first.marker,
        wanted: wanted,
      ),
      isNull,
    );
  });

  test('a pack turned off by hand stays off', () {
    final first = spaceEmotePackChanges(
      emoteRooms: {},
      marker: {},
      wanted: wanted,
    )!;
    final rooms = Map.of(first.emoteRooms['rooms'] as Map)
      ..remove('!memes:ws42.top');
    final second = spaceEmotePackChanges(
      emoteRooms: {'rooms': rooms},
      marker: first.marker,
      wanted: wanted,
    )!;
    expect(
      (second.emoteRooms['rooms'] as Map).containsKey('!memes:ws42.top'),
      isFalse,
    );
    expect(second.marker['declined'], {
      '!memes:ws42.top': [''],
    });
    expect(
      spaceEmotePackChanges(
        emoteRooms: second.emoteRooms,
        marker: second.marker,
        wanted: wanted,
      ),
      isNull,
    );
  });

  test('the setting off takes back only what s-comm turned on', () {
    final on = spaceEmotePackChanges(
      emoteRooms: {
        'rooms': {
          '!general:ws42.top': {'': {}},
        },
      },
      marker: {},
      wanted: wanted,
    )!;
    final off = spaceEmotePackChanges(
      emoteRooms: on.emoteRooms,
      marker: on.marker,
      wanted: {},
      enabled: false,
    )!;
    expect(off.emoteRooms['rooms'], {
      '!general:ws42.top': {'': {}},
    });
    expect(off.marker['added'], isEmpty);
  });

  test('a room that left the space loses its pack', () {
    final on = spaceEmotePackChanges(
      emoteRooms: {},
      marker: {},
      wanted: wanted,
    )!;
    final after = spaceEmotePackChanges(
      emoteRooms: on.emoteRooms,
      marker: on.marker,
      wanted: {
        '!general:ws42.top': {'', 'cats'},
      },
    )!;
    expect(
      (after.emoteRooms['rooms'] as Map).containsKey('!memes:ws42.top'),
      isFalse,
    );
  });
}
