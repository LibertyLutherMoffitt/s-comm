// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/live_messages/live_message.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/text_direction.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The text of a live message as HTML, like that of any message somebody
/// writes. Pictures are `mxc:` addresses, as in all messages, so that no
/// other site sees who looks. `![200x100](mxc://...)` sets the size.
String liveMessageHtml(String text, Room room) {
  if (!AppSettings.renderHtml.value) return sCommPlainHtml(text);
  final body = html_parser
      .parse(
        sCommMarkdown(
          text,
          getEmotePacks: () => room.getImagePacksFlat(ImagePackUsage.emoticon),
          enableLatex: room.client.enableLatexMarkdown,
        ),
      )
      .body!;
  for (final picture in body.querySelectorAll('img')) {
    final size = _size.firstMatch(picture.attributes['alt'] ?? '');
    if (size == null) continue;
    for (final (i, side) in const ['width', 'height'].indexed) {
      picture.attributes[side] = '${int.parse(size[i + 1]!).clamp(1, 400)}';
    }
  }
  return body.innerHtml;
}

final _size = RegExp(r'^(\d{1,4})x(\d{1,4})$');

/// The message [original], whose newest edit is [event]: what its code comes
/// to if it's a live one that works, and [child] if not.
class LiveMessageView extends StatefulWidget {
  final Event event;
  final Event original;
  final Timeline timeline;
  final Color textColor;
  final Color linkColor;
  final Widget child;

  const LiveMessageView({
    super.key,
    required this.event,
    required this.original,
    required this.timeline,
    required this.textColor,
    required this.linkColor,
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
    final html = liveMessageHtml(text, original.room);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: SCommTextDirection(
        html: html,
        child: HtmlMessage(
          html: html,
          room: original.room,
          textColor: widget.textColor,
          fontSize: AppConfig.messageFontSize,
          linkStyle: TextStyle(
            // Latin letters, as runes hide capitals.
            fontFamily: SCommLook.exactFont,
            color: widget.linkColor,
            fontSize: AppConfig.messageFontSize,
            decoration: TextDecoration.underline,
            decorationColor: widget.linkColor,
          ),
          onOpen: (url) => UrlLauncher(context, url.url).launchUrl(),
        ),
      ),
    );
  }
}
