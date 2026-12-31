// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:typed_data';

import 'package:async/async.dart' show Result;
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call_member.dart';
import 'package:matrix/matrix.dart' hide Result;

/// Calls that work with Element Call as it is now (0.30, matrix-js-sdk 45),
/// and with older clients.
///
/// Element Call publishes on its homeserver's SFU through the homeserver
/// (MSC4195 `get_token`), where its LiveKit identity is a hash of its user
/// ID and member ID. Older clients, and Element Call on a homeserver that only
/// has a JWT service, use `/sfu/get`, where the identity is
/// `@user:server:DEVICE`. Both land in the same LiveKit room. So a member's
/// key and tile are looked up under every identity it can have.
abstract class SCommRtc {
  /// The room's call, in the form Element Call writes it.
  static const slotId = 'm.call#ROOM';

  /// The key events of Matrix 2.0 members, besides the legacy
  /// `io.element.call.encryption_keys`.
  static const stableKeyEventType = 'm.rtc.encryption_key';

  /// The identity the homeserver's `get_token` gives this member on the SFU:
  /// unpadded base64 of the SHA-256 of `["@user:server", "member id"]`.
  static String hashedIdentity(String userId, String memberId) => base64Encode(
    sha256.convert(utf8.encode(jsonEncode([userId, memberId]))).bytes,
  ).replaceAll('=', '');

  /// The member ID of a membership: what it says, or what Element Call
  /// assumes when it says nothing.
  static String memberIdOf(MatrixRtcCallMember member) =>
      member.membershipId ?? '${member.senderId}:${member.deviceId}';

  /// Every LiveKit identity [member] can have, the likely one first.
  static List<String> identitiesOf(MatrixRtcCallMember member) {
    final legacy = '${member.senderId}:${member.deviceId}';
    final memberId = memberIdOf(member);
    final hasUrl = member.fociPreferred.any((f) => f.url.isNotEmpty);
    return {
      if (hasUrl && member.senderId != null)
        hashedIdentity(member.senderId!, memberId),
      legacy,
      memberId,
      // Old ones write only a service URL, but may be in a call with
      // newer ones that publish through the homeserver.
      if (!hasUrl && member.senderId != null)
        hashedIdentity(member.senderId!, memberId),
    }.toList();
  }

  /// The identity in a LiveKit token (its `sub`), if it can be read.
  static String? identityInToken(String jwt) {
    final parts = jwt.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      return payload is Map ? payload['sub'] as String? : null;
    } catch (_) {
      return null;
    }
  }
}

/// A call key someone sent us, in whichever shape their client sends it.
class SCommCallKey {
  final String userId, deviceId, memberId, roomId;
  final String? callId;
  final Uint8List key;
  final int index;

  const SCommCallKey({
    required this.userId,
    required this.deviceId,
    required this.memberId,
    required this.roomId,
    required this.callId,
    required this.key,
    required this.index,
  });

  /// Null when it isn't a call key, or one we can't read.
  static SCommCallKey? fromToDevice(ToDeviceEvent event) {
    final content = event.content;
    final roomId = content.tryGet<String>('room_id', TryGet.silent);
    // Element Call sends `media_key`, and the same as `keys` for older ones.
    final mediaKey =
        content.tryGetMap<String, Object?>('media_key', TryGet.silent) ??
        content.tryGetMap<String, Object?>('keys', TryGet.silent);
    final member = content.tryGetMap<String, Object?>('member', TryGet.silent);
    final deviceId = member?.tryGet<String>('claimed_device_id', TryGet.silent);
    final key = mediaKey?.tryGet<String>('key', TryGet.silent);
    final index = mediaKey?.tryGet<int>('index', TryGet.silent);
    if (roomId == null || deviceId == null || key == null || index == null) {
      return null;
    }
    final Uint8List bytes;
    try {
      bytes = base64Decode(base64.normalize(key));
    } catch (_) {
      return null;
    }
    return SCommCallKey(
      userId: event.sender,
      deviceId: deviceId,
      memberId:
          content.tryGet<String>('member_id', TryGet.silent) ??
          member?.tryGet<String>('id', TryGet.silent) ??
          '${event.sender}:$deviceId',
      roomId: roomId,
      // Only older clients say which call it is for.
      callId: content
          .tryGetMap<String, Object?>('session', TryGet.silent)
          ?.tryGet<String>('call_id', TryGet.silent),
      key: bytes,
      index: index,
    );
  }

  /// The LiveKit identities this key is for: those of the membership it
  /// belongs to, or the ones it could have when that isn't known yet.
  List<String> identities(Room room) {
    final membership = room.getActiveMatrixRtcMembers().firstWhereOrNull(
      (m) =>
          m.senderId == userId &&
          m.deviceId == deviceId &&
          SCommRtc.memberIdOf(m) == memberId,
    );
    if (membership != null) return SCommRtc.identitiesOf(membership);
    return {
      SCommRtc.hashedIdentity(userId, memberId),
      '$userId:$deviceId',
      memberId,
    }.toList();
  }
}

extension SCommRtcClient on Client {
  /// The MatrixRTC transports the homeserver offers: the stable endpoint,
  /// then the unstable one.
  Future<List<Map<String, Object?>>> sCommRtcTransports() async {
    await ensureNotSoftLoggedOut();
    for (final path in const [
      '/client/v1/rtc/transports',
      '/client/unstable/org.matrix.msc4143/rtc/transports',
    ]) {
      final result = await Result.capture(request(.GET, path));
      final json = result.asValue?.value;
      if (json == null) continue;
      final list =
          json.tryGetList<Map<String, Object?>>(
            'rtc_transports',
            TryGet.silent,
          ) ??
          json.tryGetList<Map<String, Object?>>('transports', TryGet.silent);
      if (list != null && list.isNotEmpty) return list;
    }
    return const [];
  }

  /// A token for the SFU at [url] through the homeserver (MSC4195), for the
  /// room's call. [serverName] is the homeserver of the SFU, if not ours.
  Future<String> sCommLiveKitToken({
    required String url,
    required String roomId,
    required String memberId,
    String? serverName,
  }) async {
    final body = {
      'url': url,
      'room_id': roomId,
      'slot_id': SCommRtc.slotId,
      'member_id': memberId,
      if (serverName != null && serverName != userID?.domain)
        'server_name': serverName,
    };
    MatrixException? notFound;
    for (final path in const [
      '/client/v1/rtc/livekit/get_token',
      '/client/unstable/io.element.msc4195/rtc/livekit/get_token',
    ]) {
      try {
        final json = await request(.POST, path, data: body);
        final jwt = json.tryGet<String>('jwt');
        if (jwt != null) return jwt;
        throw Exception('No token in the answer of $path');
      } on MatrixException catch (e) {
        // Only an endpoint the homeserver doesn't have is tried on.
        if (e.error != MatrixError.M_UNRECOGNIZED &&
            e.response?.statusCode != 404 &&
            e.response?.statusCode != 405) {
          rethrow;
        }
        notFound = e;
      }
    }
    throw notFound!;
  }
}

/// Where to publish, in the order it is tried.
class SCommRtcOption {
  /// The SFU itself, reached with a token from the homeserver.
  final String? url;

  /// The SFU's homeserver, when it is someone else's.
  final String? serverName;

  /// A JWT service that hands out tokens itself (`/sfu/get`).
  final String? serviceUrl;

  /// Whether our own homeserver offers it, rather than someone in the call.
  final bool own;

  const SCommRtcOption.sfu(this.url, {this.serverName, this.own = false})
    : serviceUrl = null;
  const SCommRtcOption.service(this.serviceUrl, {this.own = false})
    : url = null,
      serverName = null;

  @override
  String toString() => url ?? serviceUrl ?? '';
}

extension SCommRtcRoom on Room {
  /// The SFU's address and a token for it, for this room's call: through
  /// the homeserver for an SFU, or from a JWT service with `/sfu/get`.
  Future<(String, String)> sCommToken(
    SCommRtcOption option, {
    required String memberId,
  }) async {
    if (option.url case final String sfu) {
      return (
        sfu,
        await client.sCommLiveKitToken(
          url: sfu,
          roomId: id,
          memberId: memberId,
          serverName: option.serverName,
        ),
      );
    }
    final openId = await client.requestOpenIdToken(client.userID!, {});
    final response = await client.httpClient.post(
      Uri.parse('${option.serviceUrl!.replaceAll(RegExp(r'/+$'), '')}/sfu/get'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'room': id,
        'openid_token': openId.toJson(),
        'device_id': client.deviceID,
      }),
    );
    if (response.statusCode != 200) {
      throw Exception(response.reasonPhrase ?? response.body);
    }
    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, Object?>;
    return (json['url'] as String, json['jwt'] as String);
  }

  /// Where [member] publishes: the first LiveKit transport it names, as
  /// Element Call picks it.
  static SCommRtcOption? publishedBy(MatrixRtcCallMember member) {
    final focus = member.fociPreferred.firstWhereOrNull(
      (f) => f.url.isNotEmpty || f.livekitServiceUrl.isNotEmpty,
    );
    if (focus == null) return null;
    if (focus.url.isNotEmpty) {
      return SCommRtcOption.sfu(
        focus.url,
        serverName: focus.serverName.isNotEmpty
            ? focus.serverName
            : member.senderId?.domain,
      );
    }
    return SCommRtcOption.service(focus.livekitServiceUrl);
  }

  /// Our own homeserver's first, as each member publishes on its own
  /// homeserver's SFU. Then those that others in the call use, for a
  /// homeserver without one.
  ///
  /// Of our own, a JWT service (`/sfu/get`) comes before the SFU itself:
  /// both lead to the same LiveKit room, but a token from `/sfu/get` makes
  /// us `@user:server:DEVICE` there, which every client finds, older
  /// FluffyChat and Element Call included. Through the homeserver we'd be a
  /// hash that only current Element Call and s-comm know.
  Future<List<SCommRtcOption>> sCommRtcOptions() async {
    final options = <SCommRtcOption>[];
    void add(SCommRtcOption option) {
      if (!options.any((o) => o.toString() == option.toString())) {
        options.add(option);
      }
    }

    final sfus = <SCommRtcOption>[];
    for (final transport in await client.sCommRtcTransports()) {
      if (!const {'m.livekit', 'livekit'}.contains(transport['type'])) continue;
      final url = transport.tryGet<String>('url', TryGet.silent);
      final service = transport.tryGet<String>(
        'livekit_service_url',
        TryGet.silent,
      );
      if (url != null && url.startsWith(RegExp('wss?://'))) {
        sfus.add(
          SCommRtcOption.sfu(
            url,
            serverName: transport.tryGet<String>('server_name', TryGet.silent),
            own: true,
          ),
        );
      } else if ((service ?? url) case final String s
          when s.startsWith(RegExp('https?://'))) {
        add(SCommRtcOption.service(s, own: true));
      }
    }
    sfus.forEach(add);
    // The well-known file and the fallback setting, for older homeservers.
    if (options.isEmpty) {
      for (final url in await client.getLiveKitServiceUrls()) {
        if (url.isNotEmpty) add(SCommRtcOption.service(url, own: true));
      }
    }
    for (final member in getOtherMatrixRtcMembers()) {
      for (final focus in member.fociPreferred) {
        if (focus.livekitServiceUrl.isNotEmpty) {
          add(SCommRtcOption.service(focus.livekitServiceUrl));
        } else if (focus.url.isNotEmpty) {
          add(
            SCommRtcOption.sfu(
              focus.url,
              serverName: focus.serverName.isNotEmpty
                  ? focus.serverName
                  : member.senderId?.domain,
            ),
          );
        }
      }
    }
    return options;
  }

  /// The transports our membership names. On our own homeserver both its
  /// SFU and its JWT service, which lead to the same LiveKit room: the SFU
  /// first, which current Element Call connects to (once, as it is the one
  /// it publishes on itself), then the service, which older clients only
  /// know. On someone else's, the one we used.
  List<MatrixRtcFocusPreferred> sCommFociFor(
    SCommRtcOption used,
    List<SCommRtcOption> all,
  ) {
    MatrixRtcFocusPreferred focus(SCommRtcOption o) => o.url != null
        ? MatrixRtcFocusPreferred(
            type: 'livekit',
            url: o.url!,
            serverName: o.serverName ?? '',
          )
        : MatrixRtcFocusPreferred(
            type: 'livekit',
            livekitServiceUrl: o.serviceUrl!,
            livekitAlias: id,
          );
    if (!used.own) return [focus(used)];
    final own = all.where((o) => o.own);
    return [
      ?(used.url != null ? used : own.firstWhereOrNull((o) => o.url != null)),
      ?(used.serviceUrl != null
          ? used
          : own.firstWhereOrNull((o) => o.serviceUrl != null)),
    ].map(focus).toList();
  }
}
