// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_list/active_call_indicator.dart';
import 'package:fluffychat/pages/chat_list/space_list_item.dart';
import 'package:fluffychat/pages/chat_list/unread_bubble.dart';
import 'package:fluffychat/s_comm/keys/room_list.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/plain_preview.dart';
import 'package:fluffychat/s_comm/reply_thumbnail.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/room_status_extension.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/hover_builder.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

extension SCommSpaceRoomAsChat on SpaceListItem {
  /// The room list's own item: [orSCommChatItem] with the keyboard cursor.
  Widget sCommItem(Room space) =>
      orSCommChatItem(space).withSCommListCursor(item.roomId);

  /// With "Show rooms in spaces like chats" on, a room of [space] that the
  /// user is in is drawn like the chat list draws it: a bigger picture and
  /// its latest message. Subspaces and rooms they haven't joined stay as
  /// they were, since there is no message to show.
  Widget orSCommChatItem(Room space) => ValueListenableBuilder(
    valueListenable: SCommSettings.changes,
    builder: (context, _, _) {
      SCommSpaceChatRow._relayoutIfSwitched(context);
      final room = SCommSpaceChatRow._roomFor(joinedRoom, item);
      if (room == null) return this;
      return SCommSpaceChatRow(
        room,
        key: Key('s_comm_space_chat_${room.id}'),
        activeChat: activeChat == room.id,
        onTap: onTap ?? () {},
        onLongPress: onLongPress,
      );
    },
  );
}

/// How tall the space's row for [item] is. The space's list has a height
/// for each row before it's built, 40 for its own rows. The rooms drawn like
/// chats have [SCommSpaceChatRow.extent].
double sCommSpaceRowExtent(
  BuildContext context,
  Client client,
  SpaceRoomsChunk$2? item,
) {
  SCommSpaceChatRow._laidOutAsChats = SCommSettings.spaceRoomsAsChats.value;
  final room = item == null ? null : client.getRoomById(RoomId(item.roomId));
  return SCommSpaceChatRow._roomFor(room, item) == null
      ? 40
      : SCommSpaceChatRow.extent(context);
}

/// A room of a space as the chat list shows it: its picture, its name and
/// its latest message, the time of that and how many are unread. Unlike the
/// chat list's own item it has the same height every time, which a space's
/// list needs to know before it draws it.
class SCommSpaceChatRow extends StatelessWidget {
  final Room room;
  final bool activeChat;
  final VoidCallback onTap;
  final void Function(BuildContext context, [Offset? globalPosition])?
  onLongPress;

  const SCommSpaceChatRow(
    this.room, {
    super.key,
    required this.activeChat,
    required this.onTap,
    this.onLongPress,
  });

  static const _padding = 8.0;
  static const _nameSize = 15.0;
  static const _previewSize = 13.0;
  static const _lineHeight = 1.3;
  static const _gap = 2.0;

  /// The setting the space's list last measured its rows for.
  static bool? _laidOutAsChats;

  /// The room [item] is, if it's to be drawn like a chat.
  static Room? _roomFor(Room? room, SpaceRoomsChunk$2? item) =>
      !SCommSettings.spaceRoomsAsChats.value ||
          room == null ||
          item == null ||
          room.membership == Membership.leave ||
          item.roomType == 'm.space'
      ? null
      : room;

  /// The list keeps its rows' heights until something else makes it lay
  /// them out again, so switching the setting has to.
  static void _relayoutIfSwitched(BuildContext context) {
    if (_laidOutAsChats == null ||
        _laidOutAsChats == SCommSettings.spaceRoomsAsChats.value) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      context.findAncestorRenderObjectOfType<RenderSliver>()?.markNeedsLayout();
    });
  }

  static StrutStyle _strut(double size) =>
      StrutStyle(fontSize: size, height: _lineHeight, forceStrutHeight: true);

  /// The height of every row, from the size the text is shown at.
  static double extent(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final text =
        (scaler.scale(_nameSize) + scaler.scale(_previewSize)) * _lineHeight +
        _gap;
    return 2 * _padding + max(Avatar.defaultSize, text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final displayname = room.sCommDisplayname(MatrixLocals(l10n));
    final lastEvent = room.lastEvent;
    final typing = room.getLocalizedTypingText(context);
    final unread = room.isUnreadOrInvited || room.hasNewMessages;
    final directChatMatrixId = room.directChatMatrixID;

    String preview;
    Widget? thumbnail;
    if (typing.isNotEmpty) {
      preview = typing;
    } else if (room.membership == Membership.invite) {
      preview = l10n.inviteGroupChat;
    } else if (lastEvent == null) {
      preview = l10n.noMessagesYet;
    } else {
      final picture = sCommPicturePreview(lastEvent);
      thumbnail = picture?.thumbnail;
      final body =
          sCommPollPreview(lastEvent) ??
          picture?.text ??
          lastEvent.sCommPlain.calcLocalizedBody(
            MatrixLocals(l10n),
            hideReply: true,
            hideEdit: true,
            plaintextBody: true,
          );
      preview = directChatMatrixId == lastEvent.senderId
          ? body
          : l10n.senderMessage(
              lastEvent.senderId == room.client.userID
                  ? l10n.you
                  : lastEvent.senderFromMemoryOrFallback.sCommName,
              body,
            );
    }
    preview = preview.replaceAll('\n', ' ');

    final onLongPress = this.onLongPress;
    final previewHeight =
        MediaQuery.textScalerOf(context).scale(_previewSize) * _lineHeight;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Material(
        borderRadius: BorderRadius.circular(AppConfig.borderRadius),
        clipBehavior: Clip.hardEdge,
        color: activeChat
            ? theme.colorScheme.secondaryContainer
            : Colors.transparent,
        child: HoverBuilder(
          builder: (context, hovered) => GestureDetector(
            onLongPressStart: onLongPress == null
                ? null
                : (details) {
                    HapticFeedback.heavyImpact();
                    onLongPress(context, details.globalPosition);
                  },
            onSecondaryTapDown: onLongPress == null
                ? null
                : (details) => onLongPress(context, details.globalPosition),
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: _padding,
                ),
                child: Row(
                  children: [
                    Avatar(
                      client: room.client,
                      mxContent: room.avatar,
                      name: displayname,
                      presenceUserId: directChatMatrixId,
                      presenceBackgroundColor: activeChat
                          ? theme.colorScheme.secondaryContainer
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  displayname,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  softWrap: false,
                                  strutStyle: _strut(_nameSize),
                                  style: TextStyle(
                                    fontSize: _nameSize,
                                    fontWeight: unread ? FontWeight.bold : null,
                                  ),
                                ),
                              ),
                              if (room.pushRuleState != PushRuleState.notify)
                                const Padding(
                                  padding: EdgeInsets.only(left: 4),
                                  child: Icon(
                                    Icons.notifications_off_outlined,
                                    size: 14,
                                  ),
                                ),
                              if (lastEvent != null)
                                Padding(
                                  padding: const EdgeInsets.only(left: 4),
                                  child: Text(
                                    room.latestEventReceivedTime
                                        .localizedTimeShort(context),
                                    strutStyle: _strut(_nameSize),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: unread
                                          ? FontWeight.bold
                                          : null,
                                      color: room.highlightCount >= 1
                                          ? theme.colorScheme.error
                                          : unread
                                          ? theme.colorScheme.primary
                                          : null,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: _gap),
                          SizedBox(
                            height: previewHeight,
                            child: Row(
                              children: [
                                if (room.hasActiveMatrixRtcCall)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: FittedBox(
                                      child: ActiveCallIndicator(room: room),
                                    ),
                                  ),
                                if (thumbnail != null) ...[
                                  thumbnail,
                                  const SizedBox(width: 6),
                                ],
                                Expanded(
                                  child: Text(
                                    preview,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    softWrap: false,
                                    strutStyle: _strut(_previewSize),
                                    style: TextStyle(
                                      fontSize: _previewSize,
                                      color: typing.isNotEmpty
                                          ? theme.colorScheme.primary
                                          : theme.colorScheme.onSurfaceVariant,
                                      decoration: lastEvent?.redacted == true
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FittedBox(child: UnreadBubble(room: room)),
                                if (hovered && onLongPress != null)
                                  Builder(
                                    builder: (context) => IconButton(
                                      iconSize: previewHeight,
                                      padding: EdgeInsets.zero,
                                      hoverColor: Colors.transparent,
                                      splashColor: Colors.transparent,
                                      mouseCursor: MouseCursor.defer,
                                      constraints: const BoxConstraints(),
                                      style: IconButton.styleFrom(
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      icon: Icon(Icons.adaptive.more_outlined),
                                      onPressed: () => onLongPress(context),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
