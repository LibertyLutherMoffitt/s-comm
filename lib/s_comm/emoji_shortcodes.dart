// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/locales/default_emoji_set_locale.dart';
import 'package:fluffychat/s_comm/keys/vim_macros.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Discord-style emoji shortcodes in the message field:
///
/// * `:fire:` turns into 🔥 once typing pauses, and on send. A custom
///   emote of the same name is left alone, because sending turns it into
///   the emote's picture.
/// * A message that is only `+:fire:` (or `+🔥`) reacts to the newest
///   message, or the one being replied to, instead of being sent.
abstract final class SCommShortcodes {
  static final _typed = RegExp(
    r'(^|[\s+(]):([a-z0-9_+\-]{2,}):(?=$|[\s.,!?)])',
    caseSensitive: false,
  );
  static final _reaction = RegExp(r'^\+(?::([a-z0-9_+\-]+):|(\S+))$');

  static Map<String, String>? _byKeyword;
  static Set<String>? _allEmoji;

  /// Whether [text] is one emoji from the picker's set. Skin tones and the
  /// emoji variation selector don't matter.
  static bool isEmoji(String text) {
    final all = _allEmoji ??= {
      for (final category in getDefaultEmojiLocale(const Locale('en')))
        for (final emoji in category.emoji) _plain(emoji.emoji),
    };
    return all.contains(_plain(text));
  }

  static String _plain(String emoji) => emoji.replaceAll(
    RegExp('[\u{1F3FB}-\u{1F3FF}\u{FE0F}]', unicode: true),
    '',
  );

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

  /// [value] with every complete `:shortcode:` replaced by its emoji, or
  /// null when there is nothing to replace. Skips text in backticks.
  ///
  /// The chat calls this once typing pauses and again on send, not on every
  /// keystroke: changing the field while keys are still arriving can drop
  /// the next character on Linux.
  static TextEditingValue? expand(TextEditingValue value, Room room) {
    final text = value.text;
    var cursor = value.selection.baseOffset;
    final buffer = StringBuffer();
    var last = 0;
    for (final match in _typed.allMatches(text)) {
      final start = match.start + match[1]!.length;
      if ('`'.allMatches(text.substring(0, start)).length.isOdd) continue;
      final name = match[2]!;
      if (emoteFor(room, name) != null) continue;
      final emoji = emojiFor(name);
      if (emoji == null) continue;
      buffer
        ..write(text.substring(last, start))
        ..write(emoji);
      final end = match.end;
      if (cursor >= end) cursor -= (end - start) - emoji.length;
      last = end;
    }
    if (last == 0) return null;
    buffer.write(text.substring(last));
    final expanded = buffer.toString();
    return TextEditingValue(
      text: expanded,
      selection: TextSelection.collapsed(
        offset: cursor.clamp(0, expanded.length),
      ),
    );
  }

  /// The reaction key when [text] is a `+:shortcode:` or `+emoji` message.
  static String? reactionFor(String text, Room room) {
    final match = _reaction.firstMatch(text.trim());
    if (match == null) return null;
    final name = match[1];
    if (name != null) return emoteFor(room, name) ?? emojiFor(name);
    final raw = match[2]!;
    // Only a single emoji, so "+1", "+€" and "+é" still send as text.
    if (!isEmoji(raw)) return null;
    return raw;
  }
}
