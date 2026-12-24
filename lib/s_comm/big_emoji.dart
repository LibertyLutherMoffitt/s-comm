// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Like Discord: a message of nothing but emoji (custom emotes included),
/// up to 27 of them, is drawn this many times bigger. FluffyChat only did
/// it for exactly one built-in emoji, and five times bigger.
const sCommBigEmojiScale = 2.4;

const _maxBigEmoji = 27;

// The analyzer's check doesn't know \p{...} with `unicode: true`; the
// tests in test/s_comm_big_emoji_test.dart run this expression.
final _emojiGrapheme = RegExp(
  // ignore: valid_regexps
  r'^(?:\p{Extended_Pictographic}|[\u{1F1E6}-\u{1F1FF}]|[0-9#*]\uFE0F?\u20E3)',
  unicode: true,
);

final _customEmote = RegExp(
  r'<img\b[^>]*\bdata-mx-emoticon\b[^>]*>',
  caseSensitive: false,
);

final _replyFallback = RegExp(r'<mx-reply>.*</mx-reply>', dotAll: true);

final _space = RegExp(r'\s+|&nbsp;|</?p>|<br\s*/?>', caseSensitive: false);

/// How many emoji [text] is made of, or null if it has anything else.
int? _emojiCount(String text) {
  var count = 0;
  for (final grapheme in text.replaceAll(_space, '').characters) {
    if (!_emojiGrapheme.hasMatch(grapheme)) return null;
    count++;
  }
  return count;
}

/// Whether [event]'s text is only emoji, to draw it bigger.
bool sCommIsBigEmoji(Event event) {
  if (event.redacted) return false;
  final int? count;
  if (event.isRichMessage) {
    final html = event.formattedText.replaceAll(_replyFallback, '');
    final emotes = _customEmote.allMatches(html).length;
    final rest = _emojiCount(html.replaceAll(_customEmote, ''));
    count = rest == null ? null : rest + emotes;
  } else {
    count = _emojiCount(event.calcUnlocalizedBody(hideReply: true));
  }
  return count != null && count > 0 && count <= _maxBigEmoji;
}
