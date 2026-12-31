// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' show parseFragment;
import 'package:matrix/matrix.dart';

/// For previews: the chat list, notifications, search results and threads.
extension SCommPlainPreview on Event {
  /// This message without its formatting, for [Event.calcLocalizedBody] with
  /// `plaintextBody`, which hides its spoilers.
  ///
  /// The SDK's own way (`removeMarkdown`) reads the text as Markdown once more.
  /// That makes a formula of "$5/$6", and `&lt;int&gt;` of `<int>`.
  Event get sCommPlain {
    if (type != EventTypes.Message || redacted) return this;
    final edited = content.tryGetMap<String, Object?>('m.new_content');
    if (!_hasHtml(content) && (edited == null || !_hasHtml(edited))) {
      return this;
    }
    final json = toJson();
    json['content'] = {
      ..._withoutFormatting(content),
      if (edited != null) 'm.new_content': _withoutFormatting(edited),
    };
    return Event.fromJson(json, room);
  }
}

extension SCommNewest on Iterable<Event> {
  /// The newest of a thread's messages. The SDK has them in the order they were
  /// loaded in, with what only just came last.
  Event get sCommNewest =>
      reduce((a, b) => b.originServerTs.isAfter(a.originServerTs) ? b : a);
}

bool _hasHtml(Map<String, Object?> content) =>
    content['format'] == 'org.matrix.custom.html' &&
    content['formatted_body'] is String;

Map<String, Object?> _withoutFormatting(Map<String, Object?> content) {
  if (!_hasHtml(content)) return content;
  final html = (content['formatted_body'] as String).replaceAll(_reply, '');
  final fragment = parseFragment(html);
  _unwrap(fragment);
  return {...content, 'formatted_body': fragment.outerHtml};
}

/// As the SDK takes these out: before the HTML is parsed, which could be
/// broken so that a made-up reply looks like the message.
final _reply = RegExp(
  '<mx-reply>.*</mx-reply>',
  caseSensitive: false,
  dotAll: true,
);

/// What the SDK would put Markdown around.
const _inline = {'em', 'i', 'strong', 'b', 'u', 'ins', 'del', 'strike', 's'};
const _blocks = {'blockquote', 'pre', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'hr'};

void _unwrap(dom.Node parent) {
  for (final node in parent.nodes.toList()) {
    _unwrap(node);
    if (node is! dom.Element) continue;
    final isBlock = _blocks.contains(node.localName);
    if (!isBlock &&
        node.localName != 'code' &&
        !_inline.contains(node.localName)) {
      continue;
    }
    final inside = node.nodes.toList();
    // On lines of its own.
    if (isBlock && node.previousElementSibling?.localName != 'br') {
      parent.insertBefore(dom.Element.tag('br'), node);
    }
    for (final child in inside) {
      parent.insertBefore(child, node);
    }
    if (isBlock) parent.insertBefore(dom.Element.tag('br'), node);
    node.remove();
  }
}
