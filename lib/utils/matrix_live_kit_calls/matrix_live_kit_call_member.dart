// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/call_ring.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:matrix/matrix_api_lite/utils/try_get_map_extension.dart';

class MatrixRtcCallMember {
  static const String eventType = 'org.matrix.msc3401.call.member';

  final String application;
  final String callId;
  final String? deviceId;
  final DateTime? createdAt;
  final Duration expires;
  final List<MatrixRtcFocusPreferred> fociPreferred;
  final MatrixRtcFocusActive? focusActive;
  final MatrixRtcCallIntent callIntent;
  final String? membershipId;
  final String scope;

  /// Not part of JSON content but for convenience
  final String? senderId;

  const MatrixRtcCallMember({
    required this.application,
    required this.callId,
    required this.deviceId,
    required this.expires,
    required this.fociPreferred,
    required this.focusActive,
    required this.callIntent,
    required this.membershipId,
    required this.scope,
    required this.createdAt,
    required this.senderId,
  });

  factory MatrixRtcCallMember.fromJson(
    Map<String, Object?> json, {
    required String? senderId,
  }) => MatrixRtcCallMember(
    application: json.tryGet<String>('application') ?? '',
    callId: json.tryGet<String>('call_id') ?? '',
    deviceId: json.tryGet<String>('device_id'),
    // s-comm: `created_ts` is what Element Call and the MSC write.
    createdAt: switch (json.tryGet<int>('created_ts', TryGet.silent) ??
        json.tryGet<int>('created_at', TryGet.silent)) {
      final int ts => DateTime.fromMillisecondsSinceEpoch(ts),
      null => null,
    },
    expires: Duration(milliseconds: json.tryGet<int>('expires') ?? 0),
    fociPreferred:
        (json['foci_preferred'] as List?)
            ?.whereType<Map>()
            .map(
              (e) => MatrixRtcFocusPreferred.fromJson(
                Map<String, Object?>.from(e),
              ),
            )
            .toList() ??
        [],
    focusActive: json['focus_active'] is Map
        ? MatrixRtcFocusActive.fromJson(
            Map<String, Object?>.from(json['focus_active'] as Map),
          )
        : null,
    // s-comm: Element Call writes "audio" for a voice call.
    callIntent: SCommCallRing.intentOf(json) ?? MatrixRtcCallIntent.video,
    membershipId: json.tryGet<String>('membershipID'),
    scope: json.tryGet<String>('scope') ?? 'm.room',
    senderId: senderId,
  );

  Map<String, Object?> toJson() => {
    'application': application,
    'call_id': callId,
    if (deviceId != null) 'device_id': deviceId,
    'expires': expires.inMilliseconds,
    'foci_preferred': fociPreferred.map((f) => f.toJson()).toList(),
    if (focusActive != null) 'focus_active': focusActive!.toJson(),
    'm.call.intent': SCommCallRing.intentName(callIntent), // s-comm
    if (membershipId != null) 'membershipID': membershipId,
    'scope': scope,
    // s-comm: `created_ts` as in the MSC; `created_at` for older s-comm.
    'created_ts': ?createdAt?.millisecondsSinceEpoch,
    'created_at': ?createdAt?.millisecondsSinceEpoch,
  };
}

class MatrixRtcFocusPreferred {
  final String type;
  final String livekitServiceUrl;
  final String livekitAlias;

  /// s-comm: the SFU itself (MSC4195), which Element Call publishes on, and
  /// the homeserver it belongs to when that isn't the member's.
  final String url, serverName;

  const MatrixRtcFocusPreferred({
    required this.type,
    this.livekitServiceUrl = '',
    this.livekitAlias = '',
    this.url = '',
    this.serverName = '',
  });

  factory MatrixRtcFocusPreferred.fromJson(Map<String, Object?> json) =>
      MatrixRtcFocusPreferred(
        type: json.tryGet<String>('type') ?? '',
        livekitServiceUrl: json.tryGet<String>('livekit_service_url') ?? '',
        livekitAlias: json.tryGet<String>('livekit_alias') ?? '',
        url: json.tryGet<String>('url', TryGet.silent) ?? '',
        serverName: json.tryGet<String>('server_name', TryGet.silent) ?? '',
      );

  // s-comm: without empty fields, as others tell the kind of transport by
  // which fields it has.
  Map<String, Object?> toJson() => {
    'type': type,
    if (livekitServiceUrl.isNotEmpty) 'livekit_service_url': livekitServiceUrl,
    if (livekitAlias.isNotEmpty) 'livekit_alias': livekitAlias,
    if (url.isNotEmpty) 'url': url,
    if (serverName.isNotEmpty) 'server_name': serverName,
  };
}

class MatrixRtcFocusActive {
  final String type;
  final String focusSelection;

  const MatrixRtcFocusActive({
    required this.type,
    required this.focusSelection,
  });

  factory MatrixRtcFocusActive.fromJson(Map<String, Object?> json) =>
      MatrixRtcFocusActive(
        type: json.tryGet<String>('type') ?? '',
        focusSelection: json.tryGet<String>('focus_selection') ?? '',
      );

  Map<String, Object?> toJson() => {
    'type': type,
    'focus_selection': focusSelection,
  };
}
