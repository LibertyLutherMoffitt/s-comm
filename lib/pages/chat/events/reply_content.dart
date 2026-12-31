// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/live_messages/live_message.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/reply_thumbnail.dart';
import 'package:fluffychat/s_comm/text_direction.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../../config/app_config.dart';

class ReplyContent extends StatelessWidget {
  final Event replyEvent;
  final bool ownMessage;
  final Timeline? timeline;

  const ReplyContent(
    this.replyEvent, {
    this.ownMessage = false,
    super.key,
    this.timeline,
  });

  static const BorderRadius borderRadius = BorderRadius.only(
    topRight: Radius.circular(AppConfig.borderRadius / 2),
    bottomRight: Radius.circular(AppConfig.borderRadius / 2),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final timeline = this.timeline;
    final displayEvent = timeline != null
        ? replyEvent.getDisplayEvent(timeline)
        : replyEvent;
    const fontSize = AppConfig.messageFontSize;
    final color = theme.brightness == Brightness.dark
        ? theme.colorScheme.onTertiaryContainer
        : ownMessage
        ? theme.colorScheme.tertiaryContainer
        : theme.colorScheme.tertiary;

    // s-comm: a tiny picture in place of "sent a picture".
    final thumbnail = sCommReplyThumbnail(displayEvent, fontSize * 2 + 12);

    final body =
        (thumbnail != null
                ? sCommReplyThumbnailText(displayEvent)
                : // s-comm: what its code comes to.
                  LiveMessages.previewOf(
                        displayEvent,
                        original: replyEvent,
                        timeline: timeline,
                      ) ??
                      sCommPollPreview(displayEvent) ??
                      displayEvent.calcLocalizedBody(
                        MatrixLocals(L10n.of(context)),
                        hideReply: true,
                        plaintextBody: true,
                      ))
            .trim()
            .replaceAll('\n', ' ');

    return Material(
      color: Colors.transparent,
      borderRadius: borderRadius,
      child: Row(
        mainAxisSize: .min,
        children: <Widget>[
          Container(
            width: 5,
            height: fontSize * 2 + 16,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppConfig.borderRadius),
              color: color,
            ),
          ),
          const SizedBox(width: 6),
          if (thumbnail != null) ...[thumbnail, const SizedBox(width: 6)],
          Flexible(
            child: Column(
              crossAxisAlignment: .start,
              mainAxisAlignment: .center,
              children: <Widget>[
                FutureBuilder<User?>(
                  initialData: displayEvent.senderFromMemoryOrFallback,
                  future: displayEvent.fetchSenderUser(),
                  builder: (context, snapshot) {
                    final name =
                        (snapshot.data ??
                                displayEvent.senderFromMemoryOrFallback)
                            .sCommName;
                    return Text(
                      '$name:',
                      // s-comm: the direction it's written in, not the app's.
                      textDirection: sCommTextDirection(name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: color,
                        fontSize: fontSize,
                      ),
                    );
                  },
                ),
                Text(
                  body,
                  textDirection: sCommTextDirection(body),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  style: TextStyle(
                    color: theme.brightness == Brightness.dark
                        ? theme.colorScheme.onSurface
                        : ownMessage
                        ? theme.colorScheme.onTertiary
                        : theme.colorScheme.onSurface,
                    fontSize: fontSize,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}
