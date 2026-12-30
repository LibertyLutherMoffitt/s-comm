// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/utils/code_highlight_theme.dart';
import 'package:flutter/painting.dart';
import 'package:highlight/highlight.dart';

/// A stretch of a file in one style. Offsets are UTF-16.
typedef CodeColor = ({int start, int end, TextStyle style});

/// The syntax colours of [text], in order and without overlaps.
///
/// [language] is a language's name or a file extension. A language nobody
/// knows gives no colours.
List<CodeColor> codeColors(String text, String language) {
  final colors = <CodeColor>[];
  var at = 0;

  void add(Node node, TextStyle? outer) {
    final own = atomOneDarkTheme[node.className];
    final style = own == null ? outer : (outer?.merge(own) ?? own);
    final value = node.value;
    if (value != null) {
      if (style != null && value.isNotEmpty) {
        colors.add((start: at, end: at + value.length, style: style));
      }
      at += value.length;
    }
    for (final child in node.children ?? const <Node>[]) {
      add(child, style);
    }
  }

  for (final node
      in highlight.parse(text, language: language).nodes ?? const <Node>[]) {
    add(node, null);
  }
  // Colours that don't fit the text would be worse than none.
  return at == text.length ? colors : const [];
}
