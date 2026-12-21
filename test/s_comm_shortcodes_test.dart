// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
