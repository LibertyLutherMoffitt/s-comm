// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

/// Single letters in JetBrains Mono, laid out once and then only painted,
/// because the animations draw hundreds of them in every frame.
abstract class GoSecureGlyphs {
  static final Map<(int, int, double, bool, bool), TextPainter> _cache = {};
  static bool _listening = false;

  static TextPainter of(
    int char, {
    required Color color,
    required double size,
    bool bold = false,
    bool glow = false,
  }) {
    if (!_listening) {
      _listening = true;
      // They were laid out in another font if this one wasn't loaded yet.
      PaintingBinding.instance.systemFonts.addListener(clear);
    }
    if (_cache.length > 2000) clear();
    return _cache[(char, color.toARGB32(), size, bold, glow)] ??= TextPainter(
      text: TextSpan(
        text: String.fromCharCode(char),
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          fontSize: size,
          height: 1,
          color: color,
          shadows: glow ? [Shadow(color: color, blurRadius: 9)] : null,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  static void clear() {
    for (final glyph in _cache.values) {
      glyph.dispose();
    }
    _cache.clear();
  }

  /// [color] at one of ten opacities, so that fading letters share glyphs.
  static Color faded(Color color, double opacity) =>
      color.withAlpha((opacity.clamp(0.0, 1.0) * 10).round() * 255 ~/ 10);
}
