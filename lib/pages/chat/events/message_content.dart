// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/events/poll.dart';
import 'package:fluffychat/pages/chat/events/video_player.dart';
import 'package:fluffychat/pages/image_viewer/image_viewer.dart';
import 'package:fluffychat/s_comm/big_emoji.dart';
import 'package:fluffychat/s_comm/cards/card_view.dart';
import 'package:fluffychat/s_comm/daily_games/daily_result_card.dart';
import 'package:fluffychat/s_comm/events/event_card.dart';
import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/formatting/timestamps.dart';
import 'package:fluffychat/s_comm/game_cards/game_card.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/go_secure/message.dart';
import 'package:fluffychat/s_comm/link_preview_cards.dart';
import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:fluffychat/s_comm/live_messages/live_message_view.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/look/shared_theme.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/photo_album.dart';
import 'package:fluffychat/s_comm/text_direction.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../../config/app_config.dart';
import '../../../utils/event_checkbox_extension.dart';
import '../../../utils/platform_infos.dart';
import '../../../utils/url_launcher.dart';
import 'audio_player.dart';
import 'cute_events.dart';
import 'html_message.dart';
import 'image_bubble.dart';
import 'map_bubble.dart';
import 'message_download_content.dart';

class MessageContent extends StatelessWidget {
  final Event event;
  final Color textColor;
  final Color linkColor;
  final void Function(Event)? onInfoTab;
  final BorderRadius borderRadius;
  final Timeline timeline;
  final bool selected;
  final Set<String> bigEmojis;

  /// s-comm: the message without its edits, if [event] is one of them.
  final Event? sCommOriginal;

  const MessageContent(
    this.event, {
    this.onInfoTab,
    super.key,
    required this.timeline,
    required this.textColor,
    required this.linkColor,
    required this.borderRadius,
    required this.selected,
    required this.bigEmojis,
    this.sCommOriginal,
  });

  @override
  Widget build(BuildContext context) {
    // s-comm: a theme someone sent, with a button to use it.
    final sCommTheme = SCommSharedTheme.cardFor(event, textColor);
    if (sCommTheme != null) return sCommTheme;
    // s-comm: how people did in Wordle or Quotes.
    final sCommResult = DailyResultCard.cardFor(event, timeline);
    if (sCommResult != null) return sCommResult;
    // s-comm: something to do together, and a message that describes a card.
    final sCommCard =
        ChatEventCard.cardFor(event, timeline, original: sCommOriginal) ??
        SCommCardView.cardFor(event);
    if (sCommCard != null) return sCommCard;
    // s-comm: pictures that were sent together.
    final sCommAlbum = SCommAlbumGrid.cardFor(
      context,
      event,
      timeline,
      textColor: textColor,
      linkColor: linkColor,
    );
    if (sCommAlbum != null) return sCommAlbum;
    const fontSize = AppConfig.messageFontSize;
    final buttonTextColor = textColor;
    switch (event.type) {
      case EventTypes.Message:
      case EventTypes.Encrypted:
      case EventTypes.Sticker:
        switch (event.messageType) {
          case MessageTypes.Image:
          case MessageTypes.Sticker:
            if (event.redacted) continue textmessage;
            final maxSize = event.messageType == MessageTypes.Sticker
                ? 128.0
                : 256.0;
            final w = event.content
                .tryGetMap<String, Object?>('info')
                ?.tryGet<int>('w');
            final h = event.content
                .tryGetMap<String, Object?>('info')
                ?.tryGet<int>('h');
            var width = maxSize;
            var height = maxSize;
            var fit = event.messageType == MessageTypes.Sticker
                ? BoxFit.contain
                : BoxFit.cover;
            if (w != null && h != null && w > 0 && h > 0) {
              fit = BoxFit.contain;
              if (w > h) {
                width = maxSize;
                height = max(32, maxSize * (h / w));
              } else {
                height = maxSize;
                width = max(32, maxSize * (w / h));
              }
            }
            return ImageBubble(
              event,
              width: width,
              height: height,
              fit: fit,
              borderRadius: borderRadius,
              timeline: timeline,
              textColor: textColor,
              onTap: () => showDialog(
                context: context,
                builder: (_) => ImageViewer(
                  event,
                  timeline: timeline,
                  outerContext: context,
                ),
              ),
            );
          case CuteEventContent.eventType:
            return CuteContent(event);
          case MessageTypes.Audio:
            if (PlatformInfos.isMobile ||
                PlatformInfos.isMacOS ||
                PlatformInfos.isWeb ||
                PlatformInfos.isLinux) {
              return AudioPlayerWidget(
                event,
                color: textColor,
                linkColor: linkColor,
                fontSize: fontSize,
              );
            }
            return MessageDownloadContent(
              event,
              textColor: textColor,
              linkColor: linkColor,
            );
          case MessageTypes.Video:
            return EventVideoPlayer(
              event,
              textColor: textColor,
              linkColor: linkColor,
              timeline: timeline,
            );
          case MessageTypes.File:
            return MessageDownloadContent(
              event,
              textColor: textColor,
              linkColor: linkColor,
            );
          case MessageTypes.Location:
            final geoUri = Uri.tryParse(
              event.content.tryGet<String>('geo_uri')!,
            );
            if (geoUri != null && geoUri.scheme == 'geo') {
              final latlong = geoUri.path
                  .split(';')
                  .first
                  .split(',')
                  .map(double.tryParse)
                  .toList();
              if (latlong.length == 2 &&
                  latlong.first != null &&
                  latlong.last != null) {
                return MapBubble(
                  onTap: () =>
                      UrlLauncher(context, geoUri.toString()).launchUrl(),
                  latitude: latlong.first!,
                  longitude: latlong.last!,
                );
              }
            }
            continue textmessage;
          case MessageTypes.Text:
          case MessageTypes.Notice:
          case MessageTypes.Emote:
          case MessageTypes.None:
          textmessage:
          default:
            if (event.redacted) {
              return RedactionWidget(
                event: event,
                buttonTextColor: buttonTextColor,
                onInfoTab: onInfoTab,
                fontSize: fontSize,
              );
            }
            // s-comm: Go Secure messages.
            if (GoSecure.isSignal(event)) {
              return GoSecureMessage(
                event,
                textColor: textColor,
                linkColor: linkColor,
              );
            }
            var html = AppSettings.renderHtml.value && event.isRichMessage
                ? event.formattedText
                // s-comm: with its line breaks.
                : sCommPlainHtml(event.calcUnlocalizedBody(hideReply: true));
            // s-comm: times that somebody typed in another app.
            html = SCommTimestamps.mark(html);
            if (event.messageType == MessageTypes.Emote) {
              html = '* $html';
            }

            // s-comm: up to 27 emoji or custom emotes, a bit bigger.
            final bigEmotes = sCommIsBigEmoji(event);

            final text = Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              // s-comm: in the message's own direction, not the app's.
              child: SCommTextDirection(
                html: html,
                child: HtmlMessage(
                  html: html,
                  textColor: textColor,
                  room: event.room,
                  fontSize:
                      AppConfig.messageFontSize *
                      (bigEmotes ? sCommBigEmojiScale : 1),
                  linkStyle: TextStyle(
                    // s-comm: Latin letters, as runes hide capitals.
                    fontFamily: SCommLook.exactFont,
                    color: linkColor,
                    fontSize: AppConfig.messageFontSize,
                    decoration: TextDecoration.underline,
                    decorationColor: linkColor,
                  ),
                  onOpen: (url) => UrlLauncher(context, url.url).launchUrl(),
                  eventId: event.eventId,
                  checkboxCheckedEvents: event.aggregatedEvents(
                    timeline,
                    EventCheckboxRoomExtension.relationshipType,
                  ),
                ),
              ),
            );
            // s-comm: link previews the sender put in the message.
            final message = !event.content.containsKey(SCommLinkPreviews.key)
                ? text
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      text,
                      SCommLinkPreviewCards(
                        event: event,
                        textColor: textColor,
                        linkColor: linkColor,
                      ),
                    ],
                  );
            // s-comm: rhysfuller.com game links get a card with the board.
            final withCards = SCommGameCards(
              text: event.calcUnlocalizedBody(
                hideReply: true,
                plaintextBody: true,
              ),
              room: event.room,
              child: message,
            );
            // s-comm: code that makes the message's text.
            return LiveMessageView(
              event: event,
              original: sCommOriginal ?? event,
              timeline: timeline,
              textColor: textColor,
              linkColor: linkColor,
              child: withCards,
            );
        }
      case PollEventContent.startType:
        if (event.redacted) {
          return RedactionWidget(
            event: event,
            buttonTextColor: buttonTextColor,
            onInfoTab: onInfoTab,
            fontSize: fontSize,
          );
        }
        return PollWidget(
          event: event,
          timeline: timeline,
          textColor: textColor,
          linkColor: linkColor,
        );
      case EventTypes.CallInvite:
        return FutureBuilder<User?>(
          future: event.fetchSenderUser(),
          builder: (context, snapshot) {
            return _ButtonContent(
              label: L10n.of(context).startedACall(
                snapshot.data?.sCommName ??
                    event.senderFromMemoryOrFallback.sCommName,
              ),
              icon: '📞',
              textColor: buttonTextColor,
              onPressed: () => onInfoTab!(event),
              fontSize: fontSize,
            );
          },
        );
      default:
        return FutureBuilder<User?>(
          future: event.fetchSenderUser(),
          builder: (context, snapshot) {
            return _ButtonContent(
              label: L10n.of(context).userSentUnknownEvent(
                snapshot.data?.sCommName ??
                    event.senderFromMemoryOrFallback.sCommName,
                event.type,
              ),
              icon: 'ℹ️',
              textColor: buttonTextColor,
              onPressed: () => onInfoTab!(event),
              fontSize: fontSize,
            );
          },
        );
    }
  }
}

class RedactionWidget extends StatelessWidget {
  const RedactionWidget({
    super.key,
    required this.event,
    required this.buttonTextColor,
    required this.onInfoTab,
    required this.fontSize,
  });

  final Event event;
  final Color buttonTextColor;
  final void Function(Event p1)? onInfoTab;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<User?>(
      future: event.redactedBecause?.fetchSenderUser(),
      builder: (context, snapshot) {
        final reason = event.redactedBecause?.content.tryGet<String>('reason');
        final redactedBy =
            snapshot.data?.sCommName ??
            event.redactedBecause?.senderId.localpart ??
            L10n.of(context).user;
        return _ButtonContent(
          label: reason == null
              ? L10n.of(context).redactedBy(redactedBy)
              : L10n.of(context).redactedByBecause(redactedBy, reason),
          icon: '🗑️',
          textColor: buttonTextColor.withAlpha(128),
          onPressed: () => onInfoTab!(event),
          fontSize: fontSize,
        );
      },
    );
  }
}

class _ButtonContent extends StatelessWidget {
  final void Function() onPressed;
  final String label;
  final String icon;
  final Color? textColor;
  final double fontSize;

  const _ButtonContent({
    required this.label,
    required this.icon,
    required this.textColor,
    required this.onPressed,
    required this.fontSize,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: InkWell(
        onTap: onPressed,
        child: Text(
          '$icon  $label',
          style: TextStyle(color: textColor, fontSize: fontSize),
        ),
      ),
    );
  }
}
