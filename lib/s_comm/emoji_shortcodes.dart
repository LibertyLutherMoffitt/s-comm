// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/locales/default_emoji_set_locale.dart';
import 'package:fluffychat/s_comm/keys/vim_macros.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Discord-style emoji shortcodes in the message field:
///
/// * `:fire:` turns into 🔥 as soon as the closing colon is typed. A custom
///   emote of the same name is left alone, because sending turns it into
///   the emote's picture.
/// * A message that is only `+:fire:` (or `+🔥`) reacts to the newest
///   message, or the one being replied to, instead of being sent.
abstract final class SCommShortcodes {
  static final _typed = RegExp(r'(^|[\s+(]):([a-z0-9_+\-]{2,}):$');
  static final _reaction = RegExp(r'^\+(?::([a-z0-9_+\-]+):|(\S+))$');

  static Map<String, String>? _byKeyword;

  /// The emoji for [name] (no colons): the shortcode list first, then an
  /// emoji whose description has [name] as a whole keyword.
  static String? emojiFor(String name) {
    name = name.toLowerCase();
    final known = emojiShortcodes[name];
    if (known != null) return known;
    final byKeyword = _byKeyword ??= {
      for (final category in getDefaultEmojiLocale(const Locale('en')).reversed)
        for (final emoji in category.emoji.reversed)
          for (final keyword in emoji.keywords)
            keyword.trim().toLowerCase().replaceAll(' ', '_'): emoji.emoji,
    };
    return byKeyword[name];
  }

  /// The custom emote called [name] in the packs this room can use.
  static String? emoteFor(Room room, String name) {
    for (final pack in room.getImagePacksFlat(ImagePackUsage.emoticon).values) {
      final mxc = pack[name];
      if (mxc != null) return mxc;
    }
    return null;
  }

  /// [value] with a just-finished `:shortcode:` before the cursor replaced
  /// by its emoji, or null when there is nothing to replace.
  static TextEditingValue? expand(TextEditingValue value, Room room) {
    final cursor = value.selection.baseOffset;
    if (cursor <= 0 || cursor > value.text.length) return null;
    final before = value.text.substring(0, cursor);
    final match = _typed.firstMatch(before);
    if (match == null) return null;
    final name = match[2]!;
    if (emoteFor(room, name) != null) return null;
    final emoji = emojiFor(name);
    if (emoji == null) return null;
    final start = match.start + match[1]!.length;
    final text = value.text.replaceRange(start, cursor, emoji);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  /// The reaction key when [text] is a `+:shortcode:` or `+emoji` message.
  static String? reactionFor(String text, Room room) {
    final match = _reaction.firstMatch(text.trim());
    if (match == null) return null;
    final name = match[1];
    if (name != null) return emoteFor(room, name) ?? emojiFor(name);
    final raw = match[2]!;
    // Only a single emoji, so "+1" and "+50%" still send as text.
    if (raw.characters.length != 1 || raw.runes.every((r) => r < 0x80)) {
      return null;
    }
    return raw;
  }
}
