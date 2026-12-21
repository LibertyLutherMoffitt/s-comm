// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:matrix/matrix.dart';

/// The ws42.top room whose emotes (MSC2545 `im.ponies.room_emotes`
/// state) are the default pack. Everyone is already in #general, so nobody
/// joins a new room, and a new emoji needs no release.
const sCommDefaultEmotePackRoom = '#general:ws42.top';
const _homeserver = 'ws42.top';
const _doneKey = 'top.ws42.scomm.default_emote_pack';
const _emoteRoomsKey = 'im.ponies.emote_rooms';

/// Turns the ws42.top emoji pack on for ws42.top accounts, once. Afterwards
/// the account data marker stops it from coming back if the user turns the
/// pack off in Settings > Emotes.
Future<void> enableDefaultEmotePack(Client client) async {
  try {
    final userId = client.userID;
    if (userId == null || !userId.endsWith(':$_homeserver')) return;
    if (client.prevBatch == null) {
      await client.onSync.stream.first.timeout(const Duration(minutes: 2));
    }
    if (client.accountData[_doneKey] != null) return;

    final roomId = (await client.getRoomIdByAlias(
      RoomAlias(sCommDefaultEmotePackRoom),
    )).roomId;
    if (roomId == null) return;

    var room = client.getRoomById(roomId);
    if (room?.membership != Membership.join) {
      await client.joinRoom(sCommDefaultEmotePackRoom);
      await client
          .waitForRoomInSync(roomId, join: true)
          .timeout(const Duration(seconds: 30));
      room = client.getRoomById(roomId);
    }
    if (room == null) return;

    final stateKeys =
        room.states['im.ponies.room_emotes']?.keys.toList() ?? const [''];
    final content = Map<String, Object?>.from(
      client.accountData[_emoteRoomsKey]?.content ?? {},
    );
    final rooms = Map<String, Object?>.from(
      content.tryGetMap<String, Object?>('rooms') ?? {},
    );
    final packs = Map<String, Object?>.from(
      rooms.tryGetMap<String, Object?>(roomId) ?? {},
    );
    for (final key in stateKeys.isEmpty ? const [''] : stateKeys) {
      packs.putIfAbsent(key, () => <String, Object?>{});
    }
    rooms[roomId] = packs;
    content['rooms'] = rooms;
    await client.setAccountData(client.userID!, _emoteRoomsKey, content);
    await client.setAccountData(client.userID!, _doneKey, {
      'room_id': roomId,
      'enabled_at': DateTime.now().millisecondsSinceEpoch,
    });
    Logs().i('Turned on the ws42.top emoji pack');
  } on MatrixException catch (e) {
    // M_NOT_FOUND: the pack room doesn't exist (yet). Try again next start.
    Logs().v('ws42.top emoji pack not turned on', e);
  } catch (e, s) {
    Logs().w('Unable to turn on the ws42.top emoji pack', e, s);
  }
}
