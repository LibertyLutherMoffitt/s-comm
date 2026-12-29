// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:html/dom.dart' as dom;

/// Whether each [HtmlMessage] keeps the newlines in its text, keyed by the
/// widget (see [sCommPrepareNewlines]).
final sCommKeepsNewlines = Expando<bool>('s-comm newlines');

/// Tags that lay out lines themselves. HTML with any of them is drawn the
/// usual way, where a newline in the text is only a space.
const _layoutTags =
    'p, br, div, ul, ol, li, pre, table, tr, blockquote, details, '
    'h1, h2, h3, h4, h5, h6';

/// Whether the newlines in [body] are line breaks: in a plain text message
/// (sent with no HTML, and escaped before it is drawn), and in HTML that has
/// none of [_layoutTags]. Bots often write `<b>Title</b>\nline\nline`, and
/// Element and the other clients show those lines; drawn like HTML they ran
/// together into one paragraph.
///
/// When it returns true it also takes the newlines off the start and end of
/// the message, which would otherwise be empty lines.
bool sCommPrepareNewlines(dom.Element body) {
  if (!body.text.contains('\n')) return false;
  if (body.querySelector(_layoutTags) != null) return false;
  final texts = <dom.Text>[];
  void collect(dom.Node node) {
    for (final child in node.nodes) {
      if (child is dom.Text) {
        texts.add(child);
      } else {
        collect(child);
      }
    }
  }

  collect(body);
  if (texts.isNotEmpty) {
    texts.first.data = texts.first.data.replaceFirst(RegExp(r'^\s+'), '');
    texts.last.data = texts.last.data.replaceFirst(RegExp(r'\s+$'), '');
  }
  return true;
}

/// [raw] with its runs of spaces and tabs made one space, as HTML does, but
/// with its line breaks kept.
String sCommCollapseKeepingNewlines(String raw) => raw
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll(RegExp(r'[^\S\n]+'), ' ')
    .replaceAll(RegExp(r' ?\n ?'), '\n');
