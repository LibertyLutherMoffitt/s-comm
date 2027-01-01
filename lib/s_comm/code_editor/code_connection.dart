// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fluffychat/s_comm/code_editor/code_session.dart';
import 'package:fluffychat/s_comm/code_editor/shared_project.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/string_color.dart';
import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:matrix/matrix.dart';

/// Keeps a [CodeSession] connected over LiveKit, the server for our calls.
///
/// It uses a LiveKit room of its own beside the one of a call, so that both can
/// go on at once.
class CodeConnection implements CodeTransport {
  CodeConnection(this.room, SharedProject project) {
    session = CodeSession(
      roomId: room.id,
      me: (userId: client.userID!, deviceId: client.deviceID!),
      project: project,
      transport: this,
      isMember: (userId) =>
          room.unsafeGetUserFromMemoryOrFallback(UserId(userId)).membership ==
          .join,
      describe: (userId) => (
        name: room
            .unsafeGetUserFromMemoryOrFallback(UserId(userId))
            .calcDisplayname(),
        color: userId.colorScheme.primaryContainer,
      ),
    );
    _keys = client.onToDeviceEvent.stream
        .where((event) => event.type == _keyType)
        .listen(_receiveKey);
    _members = client.onRoomState.stream
        .where(
          (update) =>
              update.roomId == room.id &&
              update.state.type == EventTypes.RoomMember,
        )
        .listen((_) => session.membersChanged());
    _connect();
  }

  static const _topic = 'top.ws42.scomm.code';
  static const _keyType = 'top.ws42.scomm.code.key';

  /// Another one than `#room`, where the first version with its one file is.
  static const _slot = 'top.ws42.scomm.code#project';
  static const _longestWait = Duration(seconds: 30);

  final Room room;
  late final CodeSession session;
  late final StreamSubscription<ToDeviceEvent> _keys;
  late final StreamSubscription<({String roomId, StrippedStateEvent state})>
  _members;

  /// Whether edits reach the others right now.
  final ValueNotifier<bool> isConnected = ValueNotifier(false);
  lk.Room? _liveKit;
  Timer? _retry;
  int _failures = 0;
  bool _closed = false;

  Client get client => room.client;

  Future<void> _connect() async {
    final liveKit = _liveKit = lk.Room();
    try {
      await room.postLoad();
      await room.requestParticipants([.join]);
      final (url, token) = await _signIn();
      if (_closed) return;
      liveKit.events
        ..on<lk.DataReceivedEvent>((event) {
          if (event.topic != _topic) return;
          session.receive(
            event.participantIdentity,
            Uint8List.fromList(event.data),
          );
        })
        ..on<lk.ParticipantConnectedEvent>(
          (event) => session.joined(event.participant.identity),
        )
        ..on<lk.ParticipantDisconnectedEvent>(
          (event) => session.left(event.participant.identity),
        )
        ..on<lk.RoomReconnectingEvent>((_) {
          if (!_closed) isConnected.value = false;
        })
        ..on<lk.RoomReconnectedEvent>((_) => _nowConnected())
        ..on<lk.RoomDisconnectedEvent>((_) => _lost(liveKit));
      await _leavingSoundAlone(
        () => liveKit.connect(
          url,
          token,
          connectOptions: const lk.ConnectOptions(autoSubscribe: false),
        ),
      );
      if (_closed) {
        await _end(liveKit);
        return;
      }
      _failures = 0;
      _nowConnected();
    } catch (e, s) {
      Logs().w('Unable to connect the shared code file', e, s);
      _lost(liveKit);
    }
  }

  void _nowConnected() {
    if (_closed) return;
    isConnected.value = true;
    session.connected();
  }

  /// Tries again, less and less often.
  void _lost(lk.Room liveKit) {
    if (_closed || _liveKit != liveKit) return;
    _liveKit = null;
    isConnected.value = false;
    session.disconnected();
    _end(liveKit);
    final wait = Duration(seconds: 1 << min(_failures++, 5));
    _retry = Timer(wait < _longestWait ? wait : _longestWait, _connect);
  }

  Future<(String, String)> _signIn() async {
    final urls = await client.getLiveKitServiceUrls();
    if (urls.isEmpty) {
      throw Exception('This server has no LiveKit for shared code');
    }
    final openId = await client.requestOpenIdToken(client.userID!, {});
    final response = await client.httpClient.post(
      Uri.parse('${urls.first.replaceAll(RegExp(r'/+$'), '')}/get_token'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'room_id': room.id,
        'slot_id': _slot,
        'openid_token': openId.toJson(),
        'member': {
          'id': '${client.userID}:${client.deviceID}',
          'claimed_user_id': client.userID,
          'claimed_device_id': client.deviceID,
        },
      }),
    );
    if (response.statusCode != 200) {
      throw Exception(
        'LiveKit sign-in failed: ${response.statusCode} ${response.body}',
      );
    }
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    return switch (json) {
      {'url': final String url, 'jwt': final String token} => (url, token),
      _ => throw const FormatException('Not an answer to a LiveKit sign-in'),
    };
  }

  /// On Android, LiveKit takes over the phone's sound when a room connects and
  /// gives it back when one ends, which would also end the sound of a call.
  // ignore_for_file: experimental_member_use
  static Future<void> _leavingSoundAlone(Future<void> Function() action) async {
    if (!PlatformInfos.isAndroid) return action();
    final audio = lk.AudioManager.instance;
    final mode = audio.managementMode;
    if (mode == .manual) return action();
    await audio.setAudioSessionManagementMode(.manual);
    try {
      await action();
    } finally {
      await audio.setAudioSessionManagementMode(mode);
    }
  }

  static Future<void> _end(lk.Room liveKit) async {
    try {
      await _leavingSoundAlone(() async {
        await liveKit.disconnect();
        await liveKit.dispose();
      });
    } catch (e, s) {
      Logs().d('Unable to end the shared code connection', e, s);
    }
  }

  @override
  Future<void> send(Uint8List packet, {String? to}) async {
    final participant = _liveKit?.localParticipant;
    if (participant == null || !isConnected.value) return;
    await participant.publishData(
      packet,
      reliable: true,
      destinationIdentities: to == null ? null : [to],
      topic: _topic,
    );
  }

  @override
  Future<void> sendKey(CodeDevice to, Map<String, Object?> content) async {
    DeviceKeys? find() =>
        client.userDeviceKeys[to.userId]?.deviceKeys[to.deviceId];
    if (find() == null) {
      await client.updateUserDeviceKeys(additionalUsers: {to.userId});
    }
    final device = find();
    if (device == null || !device.encryptToDevice) {
      throw Exception('Not sharing the code key with $to');
    }
    await client.sendToDeviceEncrypted([device], _keyType, content);
  }

  void _receiveKey(ToDeviceEvent event) {
    // Unencrypted ones could be from anyone.
    final senderKey = event.encryptedContent?.tryGet<String>('sender_key');
    if (senderKey == null) return;
    final device = client.getUserDeviceKeysByCurve25519Key(senderKey);
    if (device == null || device.userId != event.sender || device.blocked) {
      return;
    }
    session.receiveKey((
      userId: device.userId,
      deviceId: device.deviceId!,
    ), event.content);
  }

  Future<void> dispose() async {
    _closed = true;
    _retry?.cancel();
    final liveKit = _liveKit;
    await _keys.cancel();
    await _members.cancel();
    try {
      await session.leave().timeout(const Duration(seconds: 1));
    } on TimeoutException {
      // They notice it a bit later.
    }
    session.dispose();
    isConnected.dispose();
    if (liveKit != null) await _end(liveKit);
  }
}
