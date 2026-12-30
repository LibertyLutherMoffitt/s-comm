// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/live_messages/live_message.dart';
import 'package:fluffychat/s_comm/text_direction.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// A live message's text, drawn with its formatting and formulas but without
/// links and pictures: the code could put what people wrote into an address,
/// and opening it would tell the site.
class LiveText extends StatelessWidget {
  final String text;
  final Room room;
  final Color textColor;

  const LiveText(
    this.text, {
    super.key,
    required this.room,
    required this.textColor,
  });

  static String htmlOf(String text, {bool latex = true}) {
    if (!AppSettings.renderHtml.value) return sCommPlainHtml(text);
    final body = html_parser
        .parse(sCommMarkdown(text, enableLatex: latex))
        .body!;
    for (final picture in body.querySelectorAll('img')) {
      picture.remove();
    }
    for (final link in body.querySelectorAll('a')) {
      for (final child in link.nodes.toList()) {
        link.parentNode!.insertBefore(child, link);
      }
      link.remove();
    }
    return body.innerHtml;
  }

  @override
  Widget build(BuildContext context) {
    final html = htmlOf(text, latex: room.client.enableLatexMarkdown);
    return SCommTextDirection(
      html: html,
      child: HtmlMessage(
        html: html,
        room: room,
        textColor: textColor,
        fontSize: AppConfig.messageFontSize,
        linkStyle: const TextStyle(),
        onOpen: (_) {},
        sCommLinks: false,
      ),
    );
  }
}

/// The message [original], whose newest edit is [event]: what its code comes
/// to if it's a live one that works, and [child] if not.
class LiveMessageView extends StatefulWidget {
  final Event event;
  final Event original;
  final Timeline timeline;
  final Color textColor;
  final Widget child;

  const LiveMessageView({
    super.key,
    required this.event,
    required this.original,
    required this.timeline,
    required this.textColor,
    required this.child,
  });

  @override
  State<LiveMessageView> createState() => _LiveMessageViewState();
}

class _LiveMessageViewState extends State<LiveMessageView> {
  /// The message this one replies to, if it isn't in the timeline.
  Event? _fetched;
  EventId? _asked;
  bool _fetching = false;

  Future<void> _fetch(EventId id) async {
    _asked = id;
    _fetching = true;
    Event? found;
    try {
      found = await widget.timeline.getEventById(id);
    } catch (e, s) {
      Logs().w('s-comm: no message for a live reply', e, s);
    }
    if (!mounted || _asked != id) return;
    setState(() {
      _fetched = found;
      _fetching = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final code = LiveMessages.codeOf(widget.event);
    if (code == null) return widget.child;

    final original = widget.original;
    final replyTo = LiveMessages.replyToOf(
      original,
      widget.timeline,
      fetched: _fetched,
    );
    final replyToId = original.inReplyToEventId(includingFallback: false);
    if (replyTo == null && replyToId != null) {
      if (_asked != replyToId) unawaited(_fetch(replyToId));
      if (_fetching) {
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text('…', style: TextStyle(color: widget.textColor)),
        );
      }
    }

    final text = LiveMessages.resultFor(
      original,
      code,
      widget.timeline,
      replyTo: replyTo,
    ).text;
    if (text == null) return widget.child;
    final faded = widget.textColor.withAlpha(160);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: LiveText(
            text,
            room: original.room,
            textColor: widget.textColor,
          ),
        ),
        Tooltip(
          message: 'Its text can change. Show the code',
          child: InkWell(
            onTap: () => _showCode(context, code),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Icon(Icons.bolt, size: 12, color: faded),
                  Text('live', style: TextStyle(fontSize: 11, color: faded)),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

Future<void> _showCode(BuildContext context, String code) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: const Text('Live message'),
    content: SingleChildScrollView(
      child: SelectableText(code.trim(), style: _codeStyle),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(MaterialLocalizations.of(context).closeButtonLabel),
      ),
    ],
  ),
);

const _codeStyle = TextStyle(fontFamily: 'JetBrainsMono', fontSize: 13);
