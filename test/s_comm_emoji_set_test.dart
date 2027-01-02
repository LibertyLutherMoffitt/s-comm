// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/s_comm/emoji_additions.dart';
import 'package:fluffychat/s_comm/emoji_set.dart';
import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const en = Locale('en');
  List<String> emojisOf(Category category) => [
    for (final e in sCommEmojiSet(
      en,
    ).firstWhere((c) => c.category == category).emoji)
      e.emoji,
  ];

  test('has the emojis the package leaves out, in their places', () {
    // emoji_picker_flutter 5 has 🟣 and 🩷 itself, with the other coloured
    // shapes and hearts.
    expect(emojisOf(Category.SYMBOLS), containsAll(['🟣', '🩷']));
    expect(emojisOf(Category.SMILEYS), containsAll(['🙍', '🥲', '🫩']));
    expect(emojisOf(Category.FOODS), contains('🍋‍🟩'));
  });

  test('keeps every emoji of the package, and adds each new one once', () {
    final plain = RegExp('[\u{1F3FB}-\u{1F3FF}\u{FE0F}]', unicode: true);
    String key(String emoji) => emoji.replaceAll(plain, '');
    final before = getEmojiSetFromAllLocales(
      en,
    ).expand((c) => c.emoji).map((e) => e.emoji).toList();
    final all = sCommEmojiSet(
      en,
    ).expand((c) => c.emoji).map((e) => e.emoji).toList();
    expect(all, containsAll(before));
    // Only those the package doesn't have yet.
    final added = [...all]..removeWhere(before.toSet().contains);
    expect(added, isNotEmpty);
    final known = before.map(key).toSet();
    expect(added.where((e) => known.contains(key(e))), isEmpty);
    expect(added.map(key).toSet().length, added.length);
    for (final (_, _, emoji) in sCommEmojiAdditions) {
      expect(all.map(key), contains(key(emoji.emoji)));
    }
  });

  test('other languages get them too', () {
    final de = sCommEmojiSet(const Locale('de')).expand((c) => c.emoji);
    expect(de.map((e) => e.emoji), contains('🟣'));
  });

  test('the added ones are found by name', () async {
    expect(SCommShortcodes.emojiFor('purple_circle'), '🟣');
    final found = await EmojiPickerUtils().searchEmoji(
      'purple circle',
      sCommEmojiSet(en),
      checkPlatformCompatibility: false,
    );
    expect(found.map((e) => e.emoji), contains('🟣'));
  });

  test('one person takes a skin tone, two people do not', () {
    final people = {
      for (final (_, _, emoji) in sCommEmojiAdditions)
        emoji.emoji: emoji.hasSkinTone,
    };
    expect(people['🧑‍💻'], isTrue);
    expect(people['🧑‍🤝‍🧑'], isFalse);
  });
}
