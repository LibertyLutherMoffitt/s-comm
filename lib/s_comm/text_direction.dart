// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/widgets.dart';

final _firstLetter = RegExp(r'\p{L}', unicode: true);
final _rightToLeft = RegExp(
  r'[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFF\u{10800}-\u{10FFF}\u{1E800}-\u{1EFFF}]',
  unicode: true,
);

/// The direction [text] is written in, by its first letter. Null without one,
/// such as for numbers or emojis.
TextDirection? sCommTextDirection(String text) {
  final letter = _firstLetter.firstMatch(text)?[0];
  if (letter == null) return null;
  return _rightToLeft.hasMatch(letter) ? TextDirection.rtl : TextDirection.ltr;
}

final _markup = RegExp(r'<mx-reply>.*?</mx-reply>|<[^>]*>|&\w+;', dotAll: true);

/// Lays out [child] in the direction of [html] instead of the app's, so a
/// Hebrew message in an English app, or the other way around, doesn't get its
/// punctuation at the wrong end.
class SCommTextDirection extends StatelessWidget {
  final String html;
  final Widget child;

  const SCommTextDirection({
    super.key,
    required this.html,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection:
        sCommTextDirection(html.replaceAll(_markup, ' ')) ??
        Directionality.of(context),
    child: child,
  );
}
