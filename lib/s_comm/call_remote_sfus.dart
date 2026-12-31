// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/rtc_interop.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix/matrix.dart';

/// The others' SFUs, for people in the call from other homeservers.
///
/// Element Call publishes on its own homeserver's SFU, and only listens on
/// everyone else's. So someone from another homeserver is never on ours: to
/// see and hear them, s-comm connects to their SFU too, only to listen, with
/// a token our homeserver gets for it over federation (or from their JWT
/// service). They get our key as everyone does, so the same key provider
/// decrypts them.
class SCommRemoteSfus {
  final Room room;
  final lk.BaseKeyProvider keyProvider;

  /// Called when a connection or what it receives changes.
  final void Function() onChange;

  /// What our own connection is: who publishes on these is on our SFU.
  final Set<String> ownTransports;

  SCommRemoteSfus({
    required this.room,
    required this.keyProvider,
    required this.onChange,
    required this.ownTransports,
  });

  /// The connections to others' SFUs, by transport.
  final Map<String, lk.Room> rooms = {};
  final Set<String> _connecting = {};
  bool _closed = false;

  /// After a failure, a transport is tried again only after this.
  final Map<String, DateTime> _failedAt = {};
  static const _retryAfter = Duration(seconds: 30);

  /// Connects to the SFUs of those in the call that aren't on ours, and
  /// leaves those nobody publishes on any more.
  Future<void> update() async {
    if (_closed) return;
    final wanted = <String, SCommRtcOption>{};
    for (final member in room.getOtherMatrixRtcMembers()) {
      final option = SCommRtcRoom.publishedBy(member);
      if (option == null || ownTransports.contains('$option')) continue;
      wanted['$option'] = option;
    }
    for (final key in rooms.keys.toList()) {
      if (!wanted.containsKey(key)) await _leave(key);
    }
    for (final MapEntry(:key, :value) in wanted.entries) {
      if (rooms.containsKey(key) || _connecting.contains(key)) continue;
      final failed = _failedAt[key];
      if (failed != null && DateTime.now().difference(failed) < _retryAfter) {
        continue;
      }
      unawaited(_join(key, value));
    }
  }

  Future<void> _join(String key, SCommRtcOption option) async {
    _connecting.add(key);
    final liveKit = lk.Room(
      roomOptions: lk.RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        encryption: room.encrypted
            ? lk.E2EEOptions(keyProvider: keyProvider)
            : null,
      ),
    );
    try {
      final (url, jwt) = await room.sCommToken(
        option,
        memberId: '${room.client.userID}:${room.client.deviceID}',
      );
      if (_closed) {
        await liveKit.dispose();
        return;
      }
      await liveKit.connect(url, jwt);
      if (_closed) {
        await liveKit.disconnect();
        await liveKit.dispose();
        return;
      }
      Logs().i('Listening on the SFU of others too', option);
      _failedAt.remove(key);
      rooms[key] = liveKit;
      liveKit.addListener(onChange);
      liveKit.events.on<lk.RoomDisconnectedEvent>((_) {
        // Reconnecting failed: try again with the next change.
        if (rooms[key] != liveKit) return;
        rooms.remove(key);
        _failed(key);
        liveKit.removeListener(onChange);
        liveKit.dispose();
        onChange();
      });
      onChange();
    } catch (e, s) {
      Logs().w('Unable to listen on the SFU $option', e, s);
      _failed(key);
      await liveKit.dispose();
    } finally {
      _connecting.remove(key);
    }
  }

  /// Tried again a little later.
  void _failed(String key) {
    _failedAt[key] = DateTime.now();
    Timer(_retryAfter + const Duration(seconds: 1), update);
  }

  Future<void> _leave(String key) async {
    final liveKit = rooms.remove(key);
    if (liveKit == null) return;
    liveKit.removeListener(onChange);
    await liveKit.disconnect();
    await liveKit.dispose();
    onChange();
  }

  Future<void> close() async {
    _closed = true;
    for (final key in rooms.keys.toList()) {
      await _leave(key);
    }
  }
}
