// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// For scripts/s-comm-emoji-additions.py: writes emoji_picker_flutter's own
// English set, by category, to the file EMOJI_SET_OUT names.
//
//   EMOJI_SET_OUT=/tmp/picker.json flutter test scripts/emoji_set_dump_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:emoji_picker_flutter/locales/default_emoji_set_locale.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dump the emoji set', () {
    final out = Platform.environment['EMOJI_SET_OUT'];
    if (out == null) return;
    File(out).writeAsStringSync(
      jsonEncode({
        for (final category in getEmojiSetFromAllLocales(const Locale('en')))
          category.category.name: [for (final e in category.emoji) e.emoji],
      }),
    );
  });
}
