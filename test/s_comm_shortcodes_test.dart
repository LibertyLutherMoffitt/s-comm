// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/s_comm/emoji_names.dart';
import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

void main() {
  test('shortcodes from the list and from emoji keywords', () {
    expect(SCommShortcodes.emojiFor('thumbsup'), '👍');
    expect(SCommShortcodes.emojiFor('watermelon'), '🍉');
    expect(SCommShortcodes.emojiFor('fire'), '🔥');
    expect(SCommShortcodes.emojiFor('not_an_emoji_at_all'), isNull);
  });

  test('only real emoji count as a +reaction', () {
    expect(SCommShortcodes.isEmoji('👍'), isTrue);
    expect(SCommShortcodes.isEmoji('👍🏽'), isTrue);
    expect(SCommShortcodes.isEmoji('❤'), isTrue);
    expect(SCommShortcodes.isEmoji('€'), isFalse);
    expect(SCommShortcodes.isEmoji('é'), isFalse);
    expect(SCommShortcodes.isEmoji('１'), isFalse);
  });

  test('Discord names and suggestion order', () {
    expect(SCommShortcodes.nameFor('🔥'), ':fire:');
    expect(SCommShortcodes.nameFor('❤️'), ':heart:');
    expect(SCommShortcodes.nameFor('👨‍🚒'), ':man_firefighter:');
    expect(SCommShortcodes.emojiFor('man_firefighter'), '👨‍🚒');
    final ranked = SCommShortcodes.rankSuggestions([
      Emoji('👨‍🚒', 'fire | firefighter | firetruck | man'),
      Emoji('🔥', 'fire | flame | tool'),
    ], 'fire');
    expect(ranked.first.emoji, '🔥');
    expect(SCommShortcodes.rankSuggestions([], 'thumbsup').first.emoji, '👍');
  });

  test('the name that matches decides the order, not a shorter other one', () {
    // 🤗 is also :hugs:, which is shorter than :smile: but isn't what :smi is.
    final ranked = SCommShortcodes.rankSuggestions([], 'smi');
    expect(ranked.first.emoji, '😄');
  });

  test('every name shown for an emoji works when typed', () {
    for (final e in sCommEmojiShortcodes.entries) {
      final name = e.value.first;
      expect(SCommShortcodes.emojiFor(name), isNotNull, reason: name);
    }
    expect(SCommShortcodes.nameFor('🇯🇵'), ':flag_for_Japan:');
    expect(SCommShortcodes.emojiFor('flag_for_Japan'), '🇯🇵');
    expect(
      SCommShortcodes.rankSuggestions([], 'flag_for_japan').first.emoji,
      '🇯🇵',
    );
  });

  test('the cursor stays where it was among several shortcodes', () {
    final room = Room(
      id: RoomId('!r:localhost'),
      client: Client('test', database: _NoDatabase()),
    );
    // The cursor is at `|`.
    String? expand(String typed) {
      final value = SCommShortcodes.expand(
        TextEditingValue(
          text: typed.replaceFirst('|', ''),
          selection: TextSelection.collapsed(offset: typed.indexOf('|')),
        ),
        room,
      );
      return value?.text.replaceRange(
        value.selection.start,
        value.selection.start,
        '|',
      );
    }

    expect(expand(':fire: hi|'), '🔥 hi|');
    expect(expand(':fire: :fire:| hello'), '🔥 🔥| hello');
    expect(expand(':fire: :fire: a|b :fire:'), '🔥 🔥 a|b 🔥');
    expect(expand('|a :fire: :fire:'), '|a 🔥 🔥');
    expect(expand(':fire: :fi|re: b'), '🔥 🔥| b');
    expect(expand('no shortcodes|'), isNull);
  });

  test('reactions by name, custom emotes too', () {
    final client = Client('test', database: _NoDatabase());
    final room = Room(id: RoomId('!r:localhost'), client: client);
    // ignore: invalid_use_of_internal_member
    room.setState(
      Event(
        type: 'im.ponies.room_emotes',
        stateKey: 'frogs',
        content: {
          'images': {
            'Pepe': {'url': 'mxc://localhost/pepe'},
          },
        },
        senderId: UserId('@a:localhost'),
        eventId: EventId(r'$1'),
        originServerTs: DateTime(2026),
        room: room,
      ),
    );
    final pack = room.getImagePacks(ImagePackUsage.emoticon).keys.single;
    String? reaction(String text) => SCommShortcodes.reactionFor(text, room);
    expect(reaction('+:flag_for_Japan:'), '🇯🇵');
    expect(reaction('+:Pepe: '), 'mxc://localhost/pepe');
    expect(reaction('+:$pack~Pepe: '), 'mxc://localhost/pepe');
    expect(reaction('+:nope~Pepe:'), isNull);
    expect(reaction('+:not_an_emoji_at_all:'), isNull);
    expect(reaction('+1'), isNull);
  });
}

class _NoDatabase extends Fake implements DatabaseApi {}
