// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:async/async.dart';
import 'package:collection/collection.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/call_ring.dart';
import 'package:fluffychat/s_comm/rtc_interop.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/call_keys_event_content.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call_member.dart';
import 'package:matrix/matrix.dart' hide Result;

/// s-comm: The LiveKit services in a homeserver's answer about MatrixRTC
/// transports. The unstable endpoint calls them `rtc_transports`, each with a
/// `livekit_service_url`; `url` can also be the media server itself (wss:).
List<String> sCommLiveKitServiceUrls(Map<String, Object?> json) => [
  for (final transport
      in json.tryGetList<Map<String, Object?>>(
            'rtc_transports',
            TryGet.silent,
          ) ??
          json.tryGetList<Map<String, Object?>>('transports', TryGet.silent) ??
          const <Map<String, Object?>>[])
    if (const {
      'livekit',
      'm.livekit',
    }.contains(transport.tryGet<String>('type', TryGet.silent)))
      if (transport.tryGet<String>('livekit_service_url', TryGet.silent) ??
              transport.tryGet<String>('url', TryGet.silent)
          case final String url when url.startsWith(RegExp('https?://')))
        url,
];

extension MatrixRtcClientExtension on Client {
  Future<List<String>> getLiveKitServiceUrls() async {
    // s-comm: a login that expired while the app was closed is only renewed
    // with the first sync, which can come after this.
    await ensureNotSoftLoggedOut();
    final rtcTransportsResult = await Result.capture(
      request(.GET, '/client/unstable/org.matrix.msc4143/rtc/transports'),
    );
    final rtcTransports = sCommLiveKitServiceUrls(
      rtcTransportsResult.asValue?.value ?? const {},
    );
    if (rtcTransports.isNotEmpty) return rtcTransports;

    // s-comm: not every homeserver has a well-known file.
    final wellKnownResult = await Result.capture(getWellknown());
    final wellKnown =
        wellKnownResult.asValue?.value.additionalProperties ?? const {};

    final rtcFociMap = wellKnown.tryGetMap<String, Object?>(
      'org.matrix.msc4143.rtc_foci',
      TryGet.silent,
    ); // Famedly style
    if (rtcFociMap != null) {
      return [?rtcFociMap.tryGet<String>('livekit_service_url')];
    }

    return wellKnown
            .tryGetList<Map<String, Object?>>('org.matrix.msc4143.rtc_foci')
            ?.map((foci) => foci.tryGet<String>('livekit_service_url'))
            .whereType<String>()
            .toList() ??
        [
          if (AppSettings.fallbackLiveKitInstance.value.isNotEmpty)
            AppSettings.fallbackLiveKitInstance.value,
        ];
  }

  // s-comm: read leniently, as Element Call's keys have no `session`, and
  // also as Matrix 2.0 members send them.
  Stream<SCommCallKey> get onCallEncryptionKeys => onToDeviceEvent.stream
      .where(
        (event) =>
            event.type == CallKeysEventContent.eventType ||
            event.type == SCommRtc.stableKeyEventType,
      )
      .map(SCommCallKey.fromToDevice)
      .where((key) => key != null)
      .cast<SCommCallKey>();
}

extension MatrixRtcRoomExtension on Room {
  bool get hasActiveMatrixRtcCall => getActiveMatrixRtcMembers().isNotEmpty;

  /// s-comm: without this device, which can still be listed from a call that
  /// ended with a reload or crash.
  List<MatrixRtcCallMember> getOtherMatrixRtcMembers() =>
      getActiveMatrixRtcMembers()
          .where(
            (member) =>
                member.senderId != client.userID ||
                member.deviceId != client.deviceID,
          )
          .toList();

  MatrixRtcCallIntent? get activeMatrixRtcCallIntent {
    final members = getActiveMatrixRtcMembers();
    if (members.isEmpty) return null;
    if (members.any((member) => member.callIntent == .video)) return .video;
    return .voice;
  }

  bool get hasPermissionForMatrixRtcCall =>
      canChangeStateEvent(MatrixRtcCallMember.eventType);

  List<MatrixRtcCallMember> getActiveMatrixRtcMembers() {
    final states = this.states[MatrixRtcCallMember.eventType];
    if (states == null) return [];
    // Empty content {} means the member has left — filter those out
    final activeMemberStates = states.values.where((event) {
      if (event.content.isEmpty) return false;
      if (event is! Event) return false;
      try {
        final validContent = MatrixRtcCallMember.fromJson(
          event.content,
          senderId: event.senderId,
        );
        if (validContent.focusActive?.type != 'livekit') return false;
        final expiresAt = (validContent.createdAt ?? event.originServerTs).add(
          validContent.expires,
        );
        if (expiresAt.isBefore(DateTime.now())) return false;
        return true;
      } catch (e, s) {
        Logs().d('Invalid "org.matrix.msc3401.call.member" event!', e, s);
        return false;
      }
    });
    return activeMemberStates
        .map(
          (state) => MatrixRtcCallMember.fromJson(
            state.content,
            senderId: state.senderId,
          ),
        )
        .toList();
  }

  String get _ownMatrixRtcMembershipStateKey =>
      '_${client.userID}_${client.deviceID}_m.call';

  MatrixRtcCallMember? get ownMatrixRtcMembership {
    final state = getState(
      MatrixRtcCallMember.eventType,
      _ownMatrixRtcMembershipStateKey,
    );
    if (state == null || state.content.isEmpty) return null;
    try {
      return MatrixRtcCallMember.fromJson(
        state.content,
        senderId: state.senderId,
      );
    } catch (e, s) {
      Logs().d(
        'Unknown format for ${MatrixRtcCallMember.eventType} event',
        e,
        s,
      );
      return null;
    }
  }

  /// s-comm: returns the membership's event ID, which a ring refers to.
  /// s-comm: [joinedAt] keeps the time we joined when sending it again, as
  /// Element Call takes a new one for a new join.
  Future<String> setMatrixRtcMembershipState(
    List<MatrixRtcFocusPreferred> fociPreferred, {
    MatrixRtcCallIntent intent = MatrixRtcCallIntent.video,
    DateTime? joinedAt,
  }) => client.setRoomStateWithKey(
    id,
    MatrixRtcCallMember.eventType,
    _ownMatrixRtcMembershipStateKey,
    MatrixRtcCallMember(
      application: 'm.call',
      callId: '',
      deviceId: client.deviceID,
      // Valid until 4 hours from now, counted from when we joined.
      expires:
          Duration(hours: 4) +
          (joinedAt == null
              ? Duration.zero
              : DateTime.now().difference(joinedAt)),
      createdAt: joinedAt ?? DateTime.now(),
      fociPreferred: fociPreferred,
      focusActive: MatrixRtcFocusActive(
        focusSelection: 'oldest_membership',
        type: 'livekit',
      ),
      callIntent: intent,
      membershipId: '${client.userID}:${client.deviceID}',
      scope: 'm.room',
      senderId: null,
    ).toJson(),
  );

  bool participantRaisedHandInMatrixRtcCall(
    String matrixId,
    Timeline timeline,
  ) {
    // s-comm: a hand is raised by reacting to one's own membership, so look at
    // theirs. This looked at ours, so nobody else's hand was ever shown.
    final memberships = states[MatrixRtcCallMember.eventType]?.values
        .whereType<Event>()
        .where((event) => event.senderId == matrixId);
    return memberships?.any(
          (membership) =>
              timeline.aggregatedEvents[membership.eventId]?['m.annotation']
                  ?.any(
                    (event) =>
                        event.senderId == matrixId &&
                        event.content
                                .tryGetMap<String, Object?>('m.relates_to')
                                ?.tryGet<String>('key') ==
                            '🖐️',
                  ) ??
              false,
        ) ??
        false;
  }

  Future<String?> raiseHandInMatrixRtcCall() async {
    final ownMemberStateEvent =
        states[MatrixRtcCallMember.eventType]?[_ownMatrixRtcMembershipStateKey]
            as Event?;
    if (ownMemberStateEvent == null) return null;
    return await sendReaction(ownMemberStateEvent.eventId, '🖐️');
  }

  Future<String?> lowerHandInMatrixRtcCall(Timeline timeline) async {
    final ownMemberStateEvent =
        states[MatrixRtcCallMember.eventType]?[_ownMatrixRtcMembershipStateKey]
            as Event?;
    if (ownMemberStateEvent == null) return null;
    final reaction = timeline.events.firstWhereOrNull(
      (event) =>
          event.type == EventTypes.Reaction &&
          event.relationshipEventId == ownMemberStateEvent.eventId &&
          event.senderId == client.userID &&
          event.status.isSent &&
          event.content
                  .tryGetMap<String, Object?>('m.relates_to')
                  ?.tryGet<String>('key') ==
              '🖐️',
    );
    if (reaction == null) {
      throw Exception('Hand raise reaction event not found!');
    }
    return await reaction.redactEvent();
  }

  Future<void> shareMatrixRtcCallKey({
    required Uint8List key,
    required int index,
    required String memberId,
    required List<DeviceKeys> deviceKeys,
  }) async {
    if (deviceKeys.isEmpty) {
      Logs().d('No devices to share call keys with');
      return;
    }
    Logs().d(
      'Share call keys with',
      deviceKeys.map((key) => '${key.userId}:${key.deviceId}'),
    );

    final doNotEncryptTo = deviceKeys.where((d) => !d.encryptToDevice);
    if (doNotEncryptTo.isNotEmpty) {
      Logs().w(
        'Not sharing keys with ${doNotEncryptTo.length} device(s) because of key sharing restrictions!',
      );
      deviceKeys.removeWhere((d) => !d.encryptToDevice);
    }

    await client.sendToDeviceEncrypted(
      deviceKeys,
      CallKeysEventContent.eventType,
      CallKeysEventContent(
        keys: CallKeysEntry(index: index, key: base64Encode(key)),
        member: CallKeysMember(id: memberId, claimedDeviceId: client.deviceID!),
        roomId: id,
        sentTs: DateTime.now().millisecondsSinceEpoch,
        session: CallKeysSession(
          application: 'm.call',
          callId: '',
          scope: 'm.room',
        ),
      ).toJson()..addAll({
        // s-comm: what Element Call reads first.
        'member_id': memberId,
        'media_key': {'index': index, 'key': base64Encode(key)},
      }),
    );
  }

  Future<MatrixRtcCredentials> joinMatrixRtcCall({
    MatrixRtcCallIntent intent = MatrixRtcCallIntent.video,
    List<String>? urls,
    void Function(String? eventId)? onRing,
  }) async {
    await postLoad();
    if (ownMatrixRtcMembership != null) {
      Logs().w(
        'User has already an active rtc membership state in this room. Resetting it now...',
      );
    }
    Logs().d('[Join MatrixRtc Call] (1/5) Get LiveKit Backend Urls...');

    // s-comm: not if it's only our own leftover, or nobody would be rung.
    final hasActiveMatrixRtcCall = getOtherMatrixRtcMembers().isNotEmpty;

    // s-comm: our own homeserver's SFU first, as Element Call publishes on
    // its own. The others' only use a JWT service URL: Element Call's
    // memberships name the SFU itself, which this looked for in vain.
    final options = urls != null
        ? urls.map(SCommRtcOption.service).toList()
        : await sCommRtcOptions();

    Logs().v('Available SFUs', options);
    if (options.isEmpty) {
      throw Exception('This server does not support livekit calls!');
    }

    Logs().v('[Join MatrixRtc Call] (2/5) Request OpenId Token...');
    final memberId = '${client.userID}:${client.deviceID}';
    OpenIdCredentials? openIdCredentials;
    ({SCommRtcOption option, String url, String jwt})? found;

    for (final option in options) {
      try {
        Logs().d(
          '[Join MatrixRtc Call] (3/5) Try authenticate to LiveKit instance $option...',
        );
        final String url, jwt;
        if (option.url case final String sfu) {
          url = sfu;
          jwt = await client.sCommLiveKitToken(
            url: sfu,
            roomId: id,
            memberId: memberId,
            serverName: option.serverName,
          );
        } else {
          openIdCredentials ??= await client.requestOpenIdToken(
            client.userID!,
            {},
          );
          final response = await client.httpClient.post(
            Uri.parse(
              '${option.serviceUrl!.replaceAll(RegExp(r'/+$'), '')}/sfu/get',
            ),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'room': id,
              'openid_token': openIdCredentials.toJson(),
              'device_id': client.deviceID,
            }),
          );
          if (response.statusCode != 200) {
            throw Exception(response.reasonPhrase ?? response.body);
          }
          final json =
              jsonDecode(utf8.decode(response.bodyBytes))
                  as Map<String, Object?>;
          url = json['url'] as String;
          jwt = json['jwt'] as String;
        }
        Logs().d('Use SFU', option);
        found = (option: option, url: url, jwt: jwt);
        break;
      } catch (e) {
        Logs().v(
          '[Join MatrixRtc Call] (3/5) Unable to authenticate to $option',
          e,
        );
      }
    }
    if (found == null) {
      throw Exception(
        'Unable to authenticate to any of the visible LiveKit instances!\nSFU list: $options\nActive Call: $hasActiveMatrixRtcCall',
      );
    }
    final foci = sCommFociFor(found.option, options);

    Logs().d(
      '[Join MatrixRtc Call] (4/5) Set "${MatrixRtcCallMember.eventType}" State event...',
    );
    final membershipEventId = await setMatrixRtcMembershipState(
      foci,
      intent: intent,
    );

    // s-comm: tells what kind of call it is, and can be declined.
    if (!hasActiveMatrixRtcCall) {
      onRing?.call(
        await SCommCallRing.start(
          this,
          intent,
          membershipEventId: membershipEventId,
        ).catchError((Object e) {
          Logs().w('Unable to ring', e);
          return null;
        }),
      );
    }
    return MatrixRtcCredentials(url: found.url, jwt: found.jwt, foci: foci);
  }

  /// s-comm: where the ID of the scheduled leave is kept.
  String get _delayedLeaveKey =>
      'top.ws42.scomm.call.delayed_leave.${client.deviceID}';

  /// MSC4140: Schedules our leave on the homeserver, which sends it unless the
  /// returned timer keeps restarting it, so a crashed client leaves the call.
  /// Returns null if the homeserver does not support delayed events.
  Future<DelayedMatrixRtcLeave?> scheduleDelayedMatrixRtcLeave({
    // Same timings as Element Call uses by default.
    int delayMs = 18000,
  }) async {
    final versions = await client.getVersions();
    if (versions.unstableFeatures?['org.matrix.msc4140'] != true) return null;
    // s-comm: a reload or crash leaves one behind, which would take us off
    // this call soon after joining it.
    final leftover = AppSettings.store.getString(_delayedLeaveKey);
    if (leftover != null) {
      await AppSettings.store.remove(_delayedLeaveKey);
      try {
        await client.manageDelayedEvent(leftover, .send);
      } catch (e) {
        Logs().d('The last delayed leave was already sent', e);
      }
    }
    final String delayId;
    try {
      delayId = await client.setRoomStateWithKeyWithDelay(
        id,
        MatrixRtcCallMember.eventType,
        _ownMatrixRtcMembershipStateKey,
        delayMs,
        {},
      );
    } on MatrixException catch (e) {
      // The homeserver caps the delay and tells us its maximum.
      final maxDelay = e.raw.tryGet<int>('org.matrix.msc4140.max_delay');
      if (e.raw['org.matrix.msc4140.errcode'] != 'M_MAX_DELAY_EXCEEDED' ||
          maxDelay == null ||
          maxDelay >= delayMs) {
        rethrow;
      }
      return scheduleDelayedMatrixRtcLeave(delayMs: maxDelay);
    }
    await AppSettings.store.setString(_delayedLeaveKey, delayId);
    final restartTimer = Timer.periodic(
      Duration(milliseconds: min(4000, delayMs ~/ 2)),
      (timer) => client.manageDelayedEvent(delayId, .restart).catchError((e) {
        Logs().w('Unable to restart delayed leave event', e);
        // Already sent or cancelled, so there is nothing left to restart.
        if (e is MatrixException && e.error == MatrixError.M_NOT_FOUND) {
          timer.cancel();
        }
      }),
    );
    return (delayId: delayId, restartTimer: restartTimer);
  }

  Future<void> leaveMatrixRtcCall({DelayedMatrixRtcLeave? delayedLeave}) async {
    if (delayedLeave != null) {
      delayedLeave.restartTimer.cancel();
      try {
        // Sends the scheduled leave now, so it can not fire after a rejoin.
        await client.manageDelayedEvent(delayedLeave.delayId, .send);
        await AppSettings.store.remove(_delayedLeaveKey);
        return;
      } catch (e) {
        Logs().w('Unable to send delayed leave event', e);
      }
    }
    await client.setRoomStateWithKey(
      id,
      MatrixRtcCallMember.eventType,
      _ownMatrixRtcMembershipStateKey,
      {},
    );
  }
}

typedef DelayedMatrixRtcLeave = ({String delayId, Timer restartTimer});

class MatrixRtcCredentials {
  final String url, jwt;

  /// s-comm: what our membership says, to send it again.
  final List<MatrixRtcFocusPreferred> foci;

  /// s-comm: our identity on the SFU, which our key is set for.
  String? get identity => SCommRtc.identityInToken(jwt);

  const MatrixRtcCredentials({
    required this.url,
    required this.jwt,
    required this.foci,
  });
  factory MatrixRtcCredentials.fromJson(
    Map<String, Object?> json,
    List<MatrixRtcFocusPreferred> foci,
  ) => MatrixRtcCredentials(
    foci: foci,
    url: json['url'] as String,
    jwt: json['jwt'] as String,
  );
}

enum MatrixRtcCallIntent {
  voice(callKitType: 0),
  video(callKitType: 1);

  final int callKitType;
  const MatrixRtcCallIntent({required this.callKitType});
}
