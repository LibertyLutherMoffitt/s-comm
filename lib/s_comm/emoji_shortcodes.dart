// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:emoji_picker_flutter/locales/default_emoji_set_locale.dart';
import 'package:fluffychat/s_comm/emoji_names.dart';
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
  // Any name: custom emotes can be called `Pepe` or, from a certain pack,
  // `pack~pepe`.
  static final _reaction = RegExp(r'^\+(?::([^\s:]+):|(\S+))$');

  static Map<String, String>? _byKeyword;
  static Set<String>? _allEmoji;

  /// Whether [text] is one emoji: from the picker's set, where skin tones and
  /// the emoji variation selector don't matter, or any other that Unicode
  /// draws as an emoji, as newer ones the picker doesn't know yet.
  static bool isEmoji(String text) {
    final all = _allEmoji ??= {
      for (final category in getDefaultEmojiLocale(const Locale('en')))
        for (final emoji in category.emoji) _plain(emoji.emoji),
    };
    return all.contains(_plain(text)) || _anyEmoji.hasMatch(text);
  }

  /// One emoji: a flag, a keycap, or a picture drawn as an emoji (by itself,
  /// or with the variation selector), with skin tones, tags and others
  /// joined to it. A © or ™ is text unless it asks to be an emoji.
  // The lint doesn't know Unicode's property classes, which Dart and the
  // browsers do.
  static final _anyEmoji = RegExp(
    // ignore: valid_regexps
    r'^(?:\p{Regional_Indicator}{2}|[#*0-9]\u{FE0F}?\u{20E3}|'
    r'(?:\p{Emoji_Presentation}|\p{Extended_Pictographic}\u{FE0F})'
    r'[\u{1F3FB}-\u{1F3FF}\u{FE0F}\u{E0020}-\u{E007F}]*'
    r'(?:\u{200D}\p{Extended_Pictographic}[\u{1F3FB}-\u{1F3FF}\u{FE0F}]*)*)$',
    unicode: true,
  );

  static String _plain(String emoji) => emoji.replaceAll(
    RegExp('[\u{1F3FB}-\u{1F3FF}\u{FE0F}]', unicode: true),
    '',
  );

  /// The emoji for [name] (no colons): the shortcode list first, then an
  /// emoji whose description has [name] as a whole keyword.
  static String? emojiFor(String name) {
    name = name.toLowerCase();
    final known = emojiShortcodes[name] ?? _byName[name];
    if (known != null) return known;
    final byKeyword = _byKeyword ??= {
      for (final category in getDefaultEmojiLocale(const Locale('en')).reversed)
        for (final emoji in category.emoji.reversed)
          for (final keyword in emoji.keywords)
            keyword.trim().toLowerCase().replaceAll(' ', '_'): emoji.emoji,
    };
    return byKeyword[name];
  }

  /// Every shortcode (`man_firefighter`, `heart`, `+1`) to its emoji, in
  /// lower case (`flag_for_Japan` has a capital).
  static final Map<String, String> _byName = {
    for (final e in sCommEmojiShortcodes.entries)
      for (final name in e.value) name.toLowerCase(): e.key,
  };

  static final Map<String, String> _nameByPlain = {
    for (final e in sCommEmojiShortcodes.entries.toList().reversed)
      _plain(e.key): e.value.first,
  };

  /// The message field's `:emoji` suggestions in Discord's order: an exact
  /// shortcode first, then shortcodes that start with [search], then the
  /// rest as FluffyChat ranked them. Adds emojis that only a shortcode
  /// matches (`:thumbsup`).
  static List<Emoji> rankSuggestions(List<Emoji> matches, String search) {
    search = search.toLowerCase();
    final seen = matches.map((e) => _plain(e.emoji)).toSet();
    final all = [
      ...matches,
      for (final e in sCommEmojiShortcodes.entries)
        if (!seen.contains(_plain(e.key)) &&
            e.value.any((n) => n.toLowerCase().contains(search)))
          Emoji(e.key, e.value.first),
    ];
    int rank(Emoji e) {
      final names =
          (sCommEmojiShortcodes[e.emoji] ??
                  [_nameByPlain[_plain(e.emoji)] ?? ''])
              .map((n) => n.toLowerCase());
      if (names.contains(search)) return 0;
      if (names.any((n) => n.startsWith(search))) return 1;
      if (names.any((n) => n.contains(search))) return 2;
      return 3;
    }

    // Within a rank the shortest shortcode first, so :fir puts :fire:
    // ahead of :first_quarter_moon:.
    // Only names that match count, so 🤗 (:hugs:, also
    // :smiling_face_with_open_hands:) doesn't win :smi from :smile:.
    int length(Emoji e) {
      final names = (sCommEmojiShortcodes[e.emoji] ?? [e.name]).map(
        (n) => n.toLowerCase(),
      );
      final starting = names.where((n) => n.startsWith(search));
      final containing = names.where((n) => n.contains(search));
      return (starting.isNotEmpty
              ? starting
              : containing.isNotEmpty
              ? containing
              : names)
          .map((n) => n.length)
          .reduce(min);
    }

    return [
      for (var r = 0; r < 3; r++)
        ...all.where((e) => rank(e) == r).toList()
          ..sort((a, b) => length(a).compareTo(length(b))),
      ...all.where((e) => rank(e) == 3),
    ];
  }

  /// A `:name:` for [emoji], as Discord shows it, or null if it's not one.
  static String? nameFor(String emoji) {
    final name = _nameByPlain[_plain(emoji)];
    return name == null ? null : ':$name:';
  }

  /// The custom emote called [name] (or `pack~name`) in the packs this room
  /// can use.
  static String? emoteFor(Room room, String name) {
    final packs = room.getImagePacksFlat(ImagePackUsage.emoticon);
    final tilde = name.indexOf('~');
    if (tilde != -1) {
      return packs[name.substring(0, tilde)]?[name.substring(tilde + 1)];
    }
    for (final pack in packs.values) {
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
    final typedAt = value.selection.baseOffset;
    var cursor = typedAt;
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
      if (typedAt >= end) {
        cursor -= (end - start) - emoji.length;
      } else if (typedAt > start) {
        // In the middle of the shortcode: right after its emoji.
        cursor = buffer.length;
      }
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
