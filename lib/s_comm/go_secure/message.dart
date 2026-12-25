// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/pages/chat/events/html_message.dart';
import 'package:fluffychat/s_comm/go_secure/cipher.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/go_secure/signal_view.dart';
import 'package:fluffychat/s_comm/go_secure/style.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/text_direction.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
// The SDK's own Markdown, as used for every other message, isn't exported.
// ignore: implementation_imports
import 'package:matrix/src/utils/markdown.dart';

/// A Go Secure message in the timeline.
class GoSecureMessage extends StatelessWidget {
  final Event event;
  final Color textColor;
  final Color linkColor;

  const GoSecureMessage(
    this.event, {
    super.key,
    required this.textColor,
    required this.linkColor,
  });

  @override
  Widget build(BuildContext context) {
    final goSecure = GoSecure.of(event.room.client);
    final signal = GoSecureSignal.tryParse(event.body);
    if (signal == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge([goSecure.changes, SCommSettings.changes]),
      builder: (context, _) => GoSecureSignalView(
        signal: signal,
        hasKey: goSecure.canOpen(event),
        open: () => goSecure.open(event),
        reveal: GoSecureReveal.current,
        style: GoSecureStyle.current,
        color: textColor,
        fresh:
            DateTime.now().difference(event.originServerTs).inSeconds.abs() < 4,
        textBuilder: _buildText,
      ),
    );
  }

  Widget _buildText(BuildContext context, GoSecureText text, Color color) {
    final room = event.room;
    // What the SDK would have sent as formatted_body for text in the clear.
    var html = AppSettings.renderHtml.value
        ? markdown(
            text.text,
            getEmotePacks: () =>
                room.getImagePacksFlat(ImagePackUsage.emoticon),
            getMention: room.getMention,
            convertLinebreaks: room.client.convertLinebreaksInFormatting,
            enableLatex: room.client.enableLatexMarkdown,
          )
        : const HtmlEscape(HtmlEscapeMode.element).convert(text.text);
    if (text.emote) html = '* $html';
    final link = GoSecureStyle.current == GoSecureStyle.bubble
        ? linkColor
        : color;
    return SCommTextDirection(
      html: html,
      child: HtmlMessage(
        html: html,
        textColor: color,
        room: room,
        fontSize: AppConfig.messageFontSize,
        linkStyle: TextStyle(
          // Latin letters, as runes hide capitals.
          fontFamily: SCommLook.exactFont,
          color: link,
          fontSize: AppConfig.messageFontSize,
          decoration: TextDecoration.underline,
          decorationColor: link,
        ),
        onOpen: (url) => UrlLauncher(context, url.url).launchUrl(),
      ),
    );
  }
}
