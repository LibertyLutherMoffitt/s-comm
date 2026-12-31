// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/default_emote_pack.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

const _emoteRoomsKey = 'im.ponies.emote_rooms';
const _roomEmotesType = 'im.ponies.room_emotes';

/// Which packs s-comm turned on, so that it can take back only its own when
/// the setting goes off, and doesn't turn a pack back on that the user
/// turned off in Settings > Emotes.
const sCommSpaceEmotePacksKey = 'top.ws42.scomm.space_emote_packs';

/// Turns on the emoji packs of the rooms in the user's main space (the one
/// that holds [sCommDefaultEmotePackRoom]) for every chat, as long as
/// "Emoji from your main space everywhere" is on.
///
/// It does this the way Settings > Emotes does, in the account's
/// `im.ponies.emote_rooms`, rather than only in s-comm's pickers. So the
/// picker, :shortcode:, stickers and sending all see them, a pack turned off
/// by hand stays off, and FluffyChat on the same account has them too.
class SCommSpaceEmotePacks {
  SCommSpaceEmotePacks._(this.client);

  final Client client;
  static final _running = <Client, SCommSpaceEmotePacks>{};
  Timer? _later;
  StreamSubscription<SyncUpdate>? _sub;
  bool _enabled = SCommSettings.spaceEmotePacks.value;
  bool _busy = false;
  bool _again = false;

  static void start(Client client) {
    if (_running.containsKey(client)) return;
    final packs = _running[client] = SCommSpaceEmotePacks._(client);
    packs._sub = client.onSync.stream
        .where(packs._touchesPacks)
        .listen((_) => packs._schedule());
    SCommSettings.changes.addListener(packs._onSettings);
    packs._schedule();
  }

  void _stop() {
    _later?.cancel();
    _sub?.cancel();
    SCommSettings.changes.removeListener(_onSettings);
    _running.remove(client);
  }

  /// Any setting may have changed, and only one matters here.
  void _onSettings() {
    final enabled = SCommSettings.spaceEmotePacks.value;
    if (enabled == _enabled) return;
    _enabled = enabled;
    _schedule();
  }

  /// A sync that changes a pack or a space's rooms, or the user's own
  /// membership somewhere (a room joined or left).
  bool _touchesPacks(SyncUpdate sync) {
    final join = sync.rooms?.join;
    if (sync.rooms?.leave?.isNotEmpty == true) return true;
    if (join == null || join.isEmpty) return false;
    for (final room in join.values) {
      final events = [...?room.state, ...?room.timeline?.events];
      if (events.any(
        (e) =>
            e.type == _roomEmotesType ||
            e.type == EventTypes.SpaceChild ||
            e.type == EventTypes.RoomCanonicalAlias ||
            e.type == EventTypes.RoomMember && e.stateKey == client.userID,
      )) {
        return true;
      }
    }
    return false;
  }

  void _schedule() {
    _later?.cancel();
    _later = Timer(const Duration(seconds: 3), () => unawaited(update()));
  }

  Future<Map<String, Object?>> _fresh(UserId userId, String type) async {
    try {
      return await client.getAccountData(userId, type);
    } on MatrixException catch (e) {
      if (e.error == MatrixError.M_NOT_FOUND) return {};
      rethrow;
    }
  }

  Future<void> _write(
    UserId userId,
    String type,
    Map<String, Object?> content,
  ) async {
    await client.setAccountData(userId, type, content);
    client.accountData[type] = BasicEvent(type: type, content: content);
  }

  /// One at a time, or two could write over each other's changes.
  Future<void> update() async {
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        await _update();
      } while (_again);
    } finally {
      _busy = false;
    }
  }

  Future<void> _update() async {
    // Signed out. Signing in again starts anew.
    if (!client.isLogged()) return _stop();
    try {
      if (client.prevBatch == null) {
        await client.onSync.stream.first.timeout(const Duration(minutes: 2));
      }
      final userId = client.userID;
      if (userId == null) return;
      // From the server, not the local copy: a change made a moment ago in
      // Settings > Emotes only reaches the local copy with the next sync,
      // and writing the old one back would undo it.
      final current = await _fresh(userId, _emoteRoomsKey);
      final marker = await _fresh(userId, sCommSpaceEmotePacksKey);
      final enabled = SCommSettings.spaceEmotePacks.value;
      final wanted = enabled ? mainSpacePacks(client) : <String, Set<String>>{};
      // No main space found (not loaded yet, or the user left it): leave
      // everything as it is rather than take the packs away.
      if (enabled && wanted.isEmpty) return;
      final result = spaceEmotePackChanges(
        emoteRooms: current,
        marker: marker,
        wanted: wanted,
        enabled: enabled,
      );
      if (result == null) return;
      // The marker first: if the second write fails, a pack is on that
      // s-comm knows about, rather than one it would never take back.
      await _write(userId, sCommSpaceEmotePacksKey, result.marker);
      await _write(userId, _emoteRoomsKey, result.emoteRooms);
      Logs().i('Updated the emoji packs from the main space');
    } catch (e, s) {
      Logs().w('Unable to update the emoji packs from the main space', e, s);
    }
  }
}

/// The packs of the main space: every pack (room ID and state key) of the
/// space and of the joined rooms in it and in its subspaces. The main space
/// is each joined space that has [sCommDefaultEmotePackRoom] in it.
Map<String, Set<String>> mainSpacePacks(Client client) {
  final general = client.rooms
      .where((r) => r.canonicalAlias == sCommDefaultEmotePackRoom)
      .map((r) => r.id)
      .toSet();
  if (general.isEmpty) return const {};
  final spaces = client.rooms.where(
    (r) =>
        r.isSpace &&
        r.membership == Membership.join &&
        r.spaceChildren.any((c) => general.contains(c.roomId)),
  );

  final packs = <String, Set<String>>{};
  final seen = <String>{};
  void visit(Room room) {
    if (!seen.add(room.id) || room.membership != Membership.join) return;
    final keys = room.states[_roomEmotesType]?.entries
        .where((e) => e.value.content['images'] is Map)
        .map((e) => e.key);
    if (keys != null && keys.isNotEmpty) packs[room.id] = keys.toSet();
    if (!room.isSpace) return;
    for (final child in room.spaceChildren) {
      final id = child.roomId;
      final childRoom = id == null ? null : client.getRoomById(RoomId(id));
      if (childRoom != null) visit(childRoom);
    }
  }

  spaces.forEach(visit);
  return packs;
}

/// What `im.ponies.emote_rooms` and s-comm's marker become so that the
/// [wanted] packs are on, or null when nothing changes.
///
/// - A wanted pack that is on already, turned on by the user or by
///   [enableDefaultEmotePack], isn't s-comm's to take back later.
/// - A pack in the marker that is off again was turned off by the user, and
///   stays off.
/// - A pack in the marker that isn't wanted any more (the setting went off,
///   or the room left the space) is turned off again.
/// - With the setting off ([enabled] false), the user's earlier "no" is
///   forgotten, so turning it on again starts afresh.
@visibleForTesting
({Map<String, Object?> emoteRooms, Map<String, Object?> marker})?
spaceEmotePackChanges({
  required Map<String, Object?> emoteRooms,
  required Map<String, Object?> marker,
  required Map<String, Set<String>> wanted,
  bool enabled = true,
}) {
  final rooms = <String, Map<String, Object?>>{
    for (final e
        in (emoteRooms.tryGetMap<String, Object?>('rooms') ?? {}).entries)
      if (e.value is Map) e.key: Map<String, Object?>.from(e.value as Map),
  };
  bool isOn(String roomId, String key) =>
      rooms[roomId]?.containsKey(key) ?? false;

  Map<String, Set<String>> readMap(String name) => {
    for (final e in (marker.tryGetMap<String, Object?>(name) ?? {}).entries)
      if (e.value is List) e.key: (e.value as List).whereType<String>().toSet(),
  };
  // Turned on by s-comm, and still on as far as it knows.
  final added = readMap('added');
  // Turned on by s-comm once and then off by the user.
  final declined = readMap('declined');
  var changed = false;

  // Take back what isn't wanted any more.
  for (final MapEntry(key: roomId, value: keys) in added.entries.toList()) {
    for (final key in keys.toList()) {
      if (wanted[roomId]?.contains(key) == true) continue;
      if (isOn(roomId, key)) {
        rooms[roomId]!.remove(key);
        if (rooms[roomId]!.isEmpty) rooms.remove(roomId);
      }
      keys.remove(key);
      changed = true;
    }
    if (keys.isEmpty) added.remove(roomId);
  }
  // A pack s-comm turned on that is off now: the user's choice.
  for (final MapEntry(key: roomId, value: keys) in added.entries.toList()) {
    for (final key in keys.toList()) {
      if (isOn(roomId, key)) continue;
      keys.remove(key);
      (declined[roomId] ??= {}).add(key);
      changed = true;
    }
    if (keys.isEmpty) added.remove(roomId);
  }
  // Turn on what is wanted.
  for (final MapEntry(key: roomId, value: keys) in wanted.entries) {
    for (final key in keys) {
      if (isOn(roomId, key) || declined[roomId]?.contains(key) == true) {
        continue;
      }
      (rooms[roomId] ??= {})[key] = <String, Object?>{};
      (added[roomId] ??= {}).add(key);
      changed = true;
    }
  }
  if (!enabled && declined.isNotEmpty) {
    declined.clear();
    changed = true;
  }
  if (!changed) return null;

  List<String> sorted(Set<String> s) => s.toList()..sort();
  return (
    emoteRooms: {...emoteRooms, 'rooms': rooms},
    marker: {
      'added': {for (final e in added.entries) e.key: sorted(e.value)},
      'declined': {for (final e in declined.entries) e.key: sorted(e.value)},
    },
  );
}
