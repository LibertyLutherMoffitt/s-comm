// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/image_viewer/image_viewer.dart';
import 'package:fluffychat/s_comm/custom_emoji.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/message_context_menu.dart';
import 'package:fluffychat/s_comm/reactions_dialog.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/file_description.dart';
import 'package:fluffychat/utils/spoiler_extension.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/blur_hash.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Pictures that were sent together, drawn as one grid. They are still a
/// message each, so other apps show them one below the other.
///
/// The oldest one carries the album in the timeline, and the others stay in
/// the list with no height, as other code counts on their places.
class SCommAlbum {
  /// In a picture's content: which album it was sent in.
  static const contentKey = 'top.ws42.scomm.album';

  /// How far apart pictures without that can be, from other apps.
  static const _together = Duration(minutes: 1);

  /// The pictures, oldest first.
  final List<Event> pictures;

  /// Whether this place in the timeline shows nothing, as an older picture
  /// has it too.
  final bool isHidden;

  /// The message after the album.
  final Event? newer;

  const SCommAlbum._(this.pictures, this.isHidden, this.newer);

  bool get _isAlbum => pictures.length > 1;

  bool contains(String? eventId) => pictures.any((e) => e.eventId == eventId);

  /// The album of the message at [i] in [events], newest first. A message on
  /// its own gives an album of one, which changes nothing.
  factory SCommAlbum.at(List<Event> events, int i, Timeline timeline) {
    var oldest = i;
    var newest = i;
    if (SCommSettings.photoAlbums.value &&
        AppSettings.showThumbnailsInTimeline.value &&
        _canJoin(events[i], timeline)) {
      while (oldest + 1 < events.length &&
          _joins(events[oldest + 1], events[oldest], timeline)) {
        oldest++;
      }
      while (newest > 0 &&
          _joins(events[newest], events[newest - 1], timeline)) {
        newest--;
      }
    }
    return SCommAlbum._(
      [for (var n = oldest; n >= newest; n--) events[n]],
      i != oldest,
      newest > 0 ? events[newest - 1] : null,
    );
  }

  static bool _canJoin(Event event, Timeline timeline) =>
      event.type == EventTypes.Message &&
      event.messageType == MessageTypes.Image &&
      !event.redacted &&
      !event.isMsc4193Spoiler &&
      // Its thread would have no way in.
      !event.hasAggregatedEvents(timeline, RelationshipTypes.thread);

  static bool _joins(Event older, Event newer, Timeline timeline) {
    if (older.senderId != newer.senderId ||
        !_canJoin(older, timeline) ||
        !_canJoin(newer, timeline) ||
        !older.originServerTs.sameDay(newer.originServerTs) ||
        newer.inReplyToEventId(includingFallback: false) != null) {
      return false;
    }
    // FluffyChat puts the same caption on all of them.
    final caption = newer.fileDescription;
    if (caption != null && caption != older.fileDescription) return false;
    final album = _idOf(newer);
    if (album != null || _idOf(older) != null) return album == _idOf(older);
    // GIFs are sent one at a time, each to be seen.
    return newer.attachmentMimetype != 'image/gif' &&
        older.attachmentMimetype != 'image/gif' &&
        newer.originServerTs.difference(older.originServerTs).abs() < _together;
  }

  static Object? _idOf(Event event) => event.content[contentKey];

  /// An ID for [count] files that are about to be sent, or null if they won't
  /// be an album.
  static String? newId(
    Room room, {
    required int count,
    required bool pictures,
    required bool spoiler,
  }) => SCommSettings.photoAlbums.value && pictures && !spoiler && count > 1
      ? room.client.generateUniqueTransactionId()
      : null;
}

extension SCommAlbumMessage on Widget {
  /// Draws a message as [album], if it is one, or not at all if an older
  /// message does. Adds the right-click menu too, as with two calls the
  /// formatter would indent FluffyChat's code differently.
  Widget inSCommAlbum(
    SCommAlbum album,
    ChatController controller,
    Event event,
  ) {
    if (album.isHidden) return const SizedBox.shrink();
    final message = withSCommGestures(controller, event);
    return album._isAlbum
        ? _AlbumScope(album: album, controller: controller, child: message)
        : message;
  }
}

/// Hands the album through FluffyChat's Message to what draws its content.
class _AlbumScope extends InheritedWidget {
  final SCommAlbum album;
  final ChatController controller;

  const _AlbumScope({
    required this.album,
    required this.controller,
    required super.child,
  });

  @override
  bool updateShouldNotify(_AlbumScope oldWidget) => true;
}

class SCommAlbumGrid extends StatelessWidget {
  static const width = 300.0;
  static const _gap = 2.0;

  /// The most pictures to show. The last one says how many more there are.
  static const maxShown = 9;

  final SCommAlbum _album;
  final ChatController _controller;
  final Timeline timeline;
  final String? caption;
  final Color textColor;
  final Color linkColor;

  const SCommAlbumGrid._(
    this._album,
    this._controller, {
    required this.timeline,
    required this.caption,
    required this.textColor,
    required this.linkColor,
  });

  /// The grid for [event] if it carries an album.
  static Widget? cardFor(
    BuildContext context,
    Event event,
    Timeline timeline, {
    required Color textColor,
    required Color linkColor,
  }) {
    final scope = context.dependOnInheritedWidgetOfExactType<_AlbumScope>();
    if (scope == null || scope.album.pictures.first.eventId != event.eventId) {
      return null;
    }
    return SCommAlbumGrid._(
      scope.album,
      scope.controller,
      timeline: timeline,
      caption: event.fileDescription,
      textColor: textColor,
      linkColor: linkColor,
    );
  }

  /// How many pictures go in each row: up to three, with the shorter row
  /// first, where the pictures are bigger.
  @visibleForTesting
  static List<int> rowsFor(int count) => count == 4
      ? const [2, 2]
      : [if (count % 3 != 0) count % 3, for (var i = 0; i < count ~/ 3; i++) 3];

  @override
  Widget build(BuildContext context) {
    final pictures = _album.pictures;
    final shown = pictures.take(maxShown).toList();
    final more = pictures.length - shown.length;
    final caption = this.caption;
    var next = 0;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(AppConfig.borderRadius),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: _gap,
              children: [
                for (final inRow in rowsFor(shown.length))
                  Row(
                    spacing: _gap,
                    children: [
                      for (var n = 0; n < inRow; n++)
                        _AlbumTile(
                          album: _album,
                          controller: _controller,
                          timeline: timeline,
                          event: shown[next],
                          number: ++next,
                          width: (width - _gap * (inRow - 1)) / inRow,
                          height: inRow == 3 ? 100 : 150,
                          more: next == shown.length ? more : 0,
                        ),
                    ],
                  ),
              ],
            ),
          ),
          if (caption != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Linkify(
                text: caption,
                textScaleFactor: MediaQuery.textScalerOf(context).scale(1),
                style: TextStyle(
                  color: textColor,
                  fontSize: AppConfig.messageFontSize,
                ),
                options: const LinkifyOptions(humanize: false),
                linkStyle: TextStyle(
                  fontFamily: SCommLook.exactFont,
                  color: linkColor,
                  fontSize: AppConfig.messageFontSize,
                  decoration: TextDecoration.underline,
                  decorationColor: linkColor,
                ),
                onOpen: (url) => UrlLauncher(context, url.url).launchUrl(),
              ),
            ),
        ],
      ),
    );
  }
}

/// One picture of an album.
class _AlbumTile extends StatelessWidget {
  final SCommAlbum album;
  final ChatController controller;
  final Timeline timeline;
  final Event event;

  /// Its place in the album, from 1.
  final int number;
  final double width;
  final double height;

  /// How many pictures after it aren't shown.
  final int more;

  const _AlbumTile({
    required this.album,
    required this.controller,
    required this.timeline,
    required this.event,
    required this.number,
    required this.width,
    required this.height,
    required this.more,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = controller.selectedEvents.any(
      (e) => e.eventId == event.eventId,
    );
    final reactions = {
      // Those of the first picture are below the album, as on any message.
      if (number > 1)
        for (final reaction in event.aggregatedEvents(
          timeline,
          RelationshipTypes.reaction,
        ))
          ?reaction.content
              .tryGetMap<String, Object?>('m.relates_to')
              ?.tryGet<String>('key'),
    };
    final overlay = more > 0
        ? Text(
            '+$more',
            style: const TextStyle(color: Colors.white, fontSize: 24),
          )
        : event.status.isError
        ? const Icon(Icons.error_outlined, color: Colors.white)
        : event.status.isSending
        ? const SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white,
            ),
          )
        : null;
    return Semantics(
      key: ValueKey('album_${event.transactionId ?? event.eventId}'),
      label: 'Picture $number of ${album.pictures.length}',
      button: true,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Hero(
              tag: event.eventId,
              child: MxcImage(
                // Another size than the bubble's, but the same file.
                cacheKey: event.transactionId ?? event.eventId,
                cacheName: event.room.id,
                event: event,
                width: width,
                height: height,
                fit: BoxFit.cover,
                isThumbnail: true,
                placeholder: (_) => BlurHash(
                  blurhash:
                      event.infoMap.tryGet<String>('xyz.amorgan.blurhash') ??
                      'LEHV6nWB2yk8pyo0adR*.7kCMdnj',
                  width: width,
                  height: height,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            if (overlay != null)
              ColoredBox(
                color: Colors.black45,
                child: Center(child: overlay),
              ),
            Material(
              color: selected
                  ? theme.colorScheme.primary.withAlpha(96)
                  : Colors.transparent,
              child: InkWell(
                onTap: () => controller.selectedEvents.isNotEmpty
                    ? sCommOnSelectMessage(controller, event)
                    : showDialog(
                        context: context,
                        builder: (_) => ImageViewer(
                          event,
                          timeline: timeline,
                          outerContext: context,
                        ),
                      ),
                onLongPress: controller.selectedEvents.isNotEmpty
                    ? null
                    : () => sCommOnSelectMessage(controller, event),
              ),
            ),
            if (selected)
              const Positioned(
                top: 4,
                right: 4,
                child: IgnorePointer(
                  child: Icon(Icons.check_circle, color: Colors.white),
                ),
              ),
            if (reactions.isNotEmpty)
              Positioned(
                left: 4,
                bottom: 4,
                child: Material(
                  color: theme.colorScheme.surface.withAlpha(220),
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.hardEdge,
                  child: InkWell(
                    onTap: () =>
                        showSCommReactionsDialog(context, event, timeline),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 2,
                        children: [
                          for (final key in reactions.take(3))
                            SCommEmojiGlyph(
                              key,
                              size: 12,
                              client: event.room.client,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        // The menu for this picture, not for the first one.
      ).withSCommGestures(controller, event),
    );
  }
}
