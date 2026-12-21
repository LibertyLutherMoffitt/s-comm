// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:matrix/matrix.dart';

/// The text font to use.
enum SCommFont { system, jetBrainsMono, runic }

/// Fonts that ship with s-comm (SIL Open Font License 1.1).
abstract class SCommFonts {
  /// Noto Color Emoji without its Latin-1 glyphs. Loaded on Linux and
  /// Windows, where the system font often has black and white versions of
  /// many emoji, and put first so emoji always come out in colour.
  static const emojiFamily = 'SCommColorEmoji';
  static const jetBrainsMono = 'JetBrainsMono';

  /// Noto Sans Runic with the Latin letters drawn as runes, made by
  /// scripts/build_runic_font.py. The text itself stays Latin.
  static const runic = 'SCommRunic';

  static bool emojiLoaded = false;

  static Future<void> init() async {
    LicenseRegistry.addLicense(() async* {
      final ofl = await rootBundle.loadString('LICENSES/OFL-1.1.txt');
      yield LicenseEntryWithLineBreaks(
        ['JetBrains Mono', 'Noto Color Emoji', 'SComm Runic'],
        'Copyright 2020 The JetBrains Mono Project Authors '
        '(https://github.com/JetBrains/JetBrainsMono)\n'
        'Copyright 2013 Google LLC\n'
        'Copyright 2022 The Noto Project Authors '
        '(https://github.com/notofonts/runic)\n\n$ofl',
      );
    });
    if (kIsWeb || !(Platform.isLinux || Platform.isWindows)) return;
    try {
      await (FontLoader(emojiFamily)
            ..addFont(rootBundle.load('assets/fonts/emoji/NotoColorEmoji.ttf')))
          .load();
      emojiLoaded = true;
    } catch (e, s) {
      Logs().w('Could not load the colour emoji font', e, s);
    }
  }
}
