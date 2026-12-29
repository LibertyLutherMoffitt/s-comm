// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat_list/chat_list_item.dart';
import 'package:fluffychat/pages/chat_list/space_list_item.dart';
import 'package:fluffychat/s_comm/keys/room_list.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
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
      final room = joinedRoom;
      if (!SCommSettings.spaceRoomsAsChats.value ||
          room == null ||
          room.membership == Membership.leave ||
          item.roomType == 'm.space') {
        return this;
      }
      return ChatListItem(
        room,
        key: Key('s_comm_space_chat_${room.id}'),
        space: space,
        activeChat: activeChat == room.id,
        onTap: onTap ?? () {},
        onLongPress: onLongPress,
      );
    },
  );
}
