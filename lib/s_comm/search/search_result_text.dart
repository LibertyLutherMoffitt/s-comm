// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/live_messages/live_message.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/plain_preview.dart';
import 'package:fluffychat/s_comm/reply_thumbnail.dart';
import 'package:fluffychat/s_comm/search/search_filter.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The text of a message that was found, with the words that were searched
/// for marked. For an attachment, its file name and caption.
class SearchResultText extends StatefulWidget {
  final Event event;
  final List<String> highlights;

  const SearchResultText({
    required this.event,
    required this.highlights,
    super.key,
  });

  /// Splits [text] into parts that match one of [words] and those that don't.
  static List<(String, bool isMatch)> split(String text, List<String> words) {
    if (words.isEmpty || text.isEmpty) return [(text, false)];
    // The longest first, so that "reports" wins over "report".
    final sorted = [...words]..sort((a, b) => b.length.compareTo(a.length));
    final pattern = RegExp(
      sorted.map(RegExp.escape).join('|'),
      caseSensitive: false,
      unicode: true,
    );
    final parts = <(String, bool)>[];
    var at = 0;
    for (final match in pattern.allMatches(text)) {
      if (match.start > at) parts.add((text.substring(at, match.start), false));
      parts.add((match[0]!, true));
      at = match.end;
    }
    if (at < text.length) parts.add((text.substring(at), false));
    return parts;
  }

  @override
  State<SearchResultText> createState() => _SearchResultTextState();
}

class _SearchResultTextState extends State<SearchResultText> {
  final List<TapGestureRecognizer> _recognizers = [];

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  String _text(BuildContext context) {
    final event = widget.event;
    final searched = SearchedEvent(event);
    final filename = searched.filename;
    if (filename != null) {
      return [
        filename,
        if (searched.body != filename) searched.body,
      ].join('\n').trim();
    }
    final poll = searched.pollTexts;
    if (poll.isNotEmpty) return '📊 ${poll.first}\n${poll.skip(1).join(' · ')}';
    // The same as in the chat list, not the source of a card or live message.
    if (LiveMessages.previewOf(event) ?? sCommPollPreview(event)
        case final text?) {
      return text;
    }
    return event.sCommPlain
        .calcLocalizedBody(
          plaintextBody: true,
          hideReply: true,
          MatrixLocals(L10n.of(context)),
        )
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final mark = TextStyle(
      color: colors.onTertiaryContainer,
      backgroundColor: colors.tertiaryContainer,
      fontWeight: FontWeight.bold,
    );
    final link = TextStyle(
      // Latin letters, as runes hide capitals.
      fontFamily: SCommLook.exactFont,
      color: colors.primary,
      decoration: TextDecoration.underline,
      decorationColor: colors.primary,
    );
    _disposeRecognizers();
    final spans = <TextSpan>[];
    const options = LinkifyOptions(humanize: false);
    final elements = const EmailLinkifier().parse(
      const UrlLinkifier().parse([TextElement(_text(context))], options),
      options,
    );
    for (final element in elements) {
      TapGestureRecognizer? recognizer;
      if (element is LinkableElement) {
        recognizer = TapGestureRecognizer()
          ..onTap = () => UrlLauncher(context, element.url).launchUrl();
        _recognizers.add(recognizer);
      }
      final parts = SearchResultText.split(element.text, widget.highlights);
      for (final (text, isMatch) in parts) {
        spans.add(
          TextSpan(
            text: text,
            recognizer: recognizer,
            style: recognizer == null
                ? (isMatch ? mark : null)
                : (isMatch ? link.merge(mark) : link),
          ),
        );
      }
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        if (SearchedEvent(widget.event).isAttachment)
          const Icon(Icons.attach_file_outlined, size: 16),
        Expanded(
          child: Text.rich(
            TextSpan(
              style: TextStyle(color: colors.onSurface),
              children: spans,
            ),
            maxLines: 7,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
