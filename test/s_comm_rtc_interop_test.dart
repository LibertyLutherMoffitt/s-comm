// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: invalid_use_of_internal_member

import 'dart:convert';

import 'package:fluffychat/s_comm/call_ring.dart';
import 'package:fluffychat/s_comm/rtc_interop.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call_member.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show Request, Response;
import 'package:http/testing.dart';
import 'package:matrix/matrix.dart';

class _Database extends Fake implements DatabaseApi {}

const _me = '@me:ws42.top', _bob = '@bob:ws42.top';
const _sfu = 'wss://ws42.top/_livekit/';
const _service = 'https://ws42.top/_lk-jwt/';

/// A membership as Element Call 0.30 (matrix-js-sdk 45.4) writes it.
Map<String, Object?> _elementMembership(String userId, String deviceId) => {
  'application': 'm.call',
  'call_id': '',
  'scope': 'm.room',
  'device_id': deviceId,
  'membershipID': '$userId:$deviceId',
  'expires': 14400000,
  'm.call.intent': 'audio',
  'focus_active': {'type': 'livekit', 'focus_selection': 'multi_sfu'},
  'foci_preferred': [
    {'type': 'livekit', 'url': _sfu},
  ],
  'created_ts': DateTime.now().millisecondsSinceEpoch,
};

void main() {
  test('names members as the homeserver does on the SFU', () {
    // lk-jwt-service's own test vector for livekit_identity_for.
    expect(
      SCommRtc.hashedIdentity('@alice:example.com', 'memberABC'),
      'M3VnsLXrkbxIDINXO64u8PZzFyD9ZYFiQULR2dshWYs',
    );
    final element = MatrixRtcCallMember.fromJson(
      _elementMembership(_bob, 'DESKTOP'),
      senderId: _bob,
    );
    expect(element.callIntent, MatrixRtcCallIntent.voice);
    expect(element.createdAt, isNotNull);
    expect(element.fociPreferred.single.url, _sfu);
    expect(element.fociPreferred.single.livekitServiceUrl, isEmpty);
    // The hash first, as it publishes through the homeserver.
    expect(SCommRtc.identitiesOf(element), [
      SCommRtc.hashedIdentity(_bob, '$_bob:DESKTOP'),
      '$_bob:DESKTOP',
    ]);

    final old = MatrixRtcCallMember.fromJson({
      'device_id': 'PHONE',
      'focus_active': {'type': 'livekit'},
      'foci_preferred': [
        {'type': 'livekit', 'livekit_service_url': _service},
      ],
    }, senderId: _bob);
    expect(SCommRtc.identitiesOf(old).first, '$_bob:PHONE');
    expect(SCommRtc.memberIdOf(old), '$_bob:PHONE');
  });

  test('reads the call keys of Element Call and of older clients', () {
    // Element Call: no `session`, the key as `media_key` and `keys`.
    final element = SCommCallKey.fromToDevice(
      ToDeviceEvent(
        sender: UserId(_bob),
        type: 'io.element.call.encryption_keys',
        content: {
          'room_id': '!call:ws42.top',
          'member_id': '$_bob:DESKTOP',
          'media_key': {
            'index': 3,
            'key': base64Encode([1, 2, 3, 4]),
          },
          'keys': {
            'index': 3,
            'key': base64Encode([1, 2, 3, 4]),
          },
          'member': {'claimed_device_id': 'DESKTOP', 'id': '$_bob:DESKTOP'},
        },
      ),
    )!;
    expect(element.deviceId, 'DESKTOP');
    expect(element.memberId, '$_bob:DESKTOP');
    expect(element.index, 3);
    expect(element.key, [1, 2, 3, 4]);
    expect(element.callId, isNull);

    // Older s-comm and FluffyChat.
    final old = SCommCallKey.fromToDevice(
      ToDeviceEvent(
        sender: UserId(_bob),
        type: 'io.element.call.encryption_keys',
        content: {
          'room_id': '!call:ws42.top',
          'keys': {
            'index': 0,
            'key': base64Encode([9]),
          },
          'member': {'claimed_device_id': 'PHONE', 'id': '$_bob:PHONE'},
          'session': {
            'application': 'm.call',
            'call_id': '',
            'scope': 'm.room',
          },
        },
      ),
    )!;
    expect(old.callId, '');
    expect(old.memberId, '$_bob:PHONE');

    expect(
      SCommCallKey.fromToDevice(
        ToDeviceEvent(
          sender: UserId(_bob),
          type: 'x',
          content: {'room_id': '!a'},
        ),
      ),
      isNull,
    );
  });

  test('says what kind of call it is the way Element Call does', () {
    expect(SCommCallRing.intentName(MatrixRtcCallIntent.voice), 'audio');
    expect(
      SCommCallRing.intentOf({'m.call.intent': 'audio'}),
      MatrixRtcCallIntent.voice,
    );
    expect(
      SCommCallRing.intentOf({'m.call.intent': 'm.video'}),
      MatrixRtcCallIntent.video,
    );
    expect(
      SCommCallRing.intentOf({'m.call.intent': 'voice'}),
      MatrixRtcCallIntent.voice,
    );
    final json = const MatrixRtcFocusPreferred(
      type: 'livekit',
      url: _sfu,
    ).toJson();
    // Others tell the kind of transport by the fields it has.
    expect(json, {'type': 'livekit', 'url': _sfu});
  });

  group('joining', () {
    late Client client;
    late Room room;
    final requests = <Request>[];

    setUp(() {
      requests.clear();
      client =
          Client(
              'test',
              database: _Database(),
              httpClient: MockClient((request) async {
                requests.add(request);
                return switch (request.url.path) {
                  '/_matrix/client/v1/rtc/transports' => Response(
                    jsonEncode({
                      'rtc_transports': [
                        {'type': 'm.livekit', 'url': _sfu},
                        {'type': 'livekit', 'livekit_service_url': _service},
                      ],
                    }),
                    200,
                  ),
                  '/_matrix/client/v1/rtc/livekit/get_token' => Response(
                    jsonEncode({
                      'jwt':
                          'a.${base64Url.encode(utf8.encode(jsonEncode({'sub': 'me-hash'})))}.c',
                    }),
                    200,
                  ),
                  final p when p.contains('/state/') => Response(
                    jsonEncode({'event_id': r'$membership'}),
                    200,
                  ),
                  final p when p.contains('/send/') => Response(
                    jsonEncode({'event_id': r'$ring'}),
                    200,
                  ),
                  _ => Response('{"errcode":"M_UNRECOGNIZED"}', 404),
                };
              }),
            )
            ..homeserver = Uri.parse('https://ws42.top')
            ..bearerToken = 'token';
      client.userID = UserId(_me);
      room = Room(id: const RoomId('!call:ws42.top'), client: client);
    });

    test('prefers our own SFU, and knows Element Call\'s', () async {
      room.setState(
        Event(
          eventId: EventId(r'$bob'),
          type: MatrixRtcCallMember.eventType,
          stateKey: '_${_bob}_DESKTOP_m.call',
          senderId: UserId(_bob),
          originServerTs: DateTime.now(),
          room: room,
          content: {
            ..._elementMembership(_bob, 'DESKTOP'),
            'foci_preferred': [
              {'type': 'livekit', 'url': 'wss://other.example/sfu'},
            ],
          },
        ),
      );
      final options = await room.sCommRtcOptions();
      // The JWT service first, which every client knows us by.
      expect(options.map((o) => '$o'), [
        _service,
        _sfu,
        'wss://other.example/sfu',
      ]);
      expect(options.map((o) => o.own), [true, true, false]);
      expect(options.last.serverName, 'ws42.top');
      // Not one with an empty service URL, as before.
      expect(options.map((o) => '$o'), isNot(contains('')));

      // Both of ours, the SFU first, whichever we used.
      final foci = room.sCommFociFor(options.first, options);
      expect(
        room.sCommFociFor(options[1], options).map((f) => f.toJson()),
        foci.map((f) => f.toJson()),
      );
      expect(room.sCommFociFor(options.last, options).map((f) => f.toJson()), [
        {
          'type': 'livekit',
          'url': 'wss://other.example/sfu',
          'server_name': 'ws42.top',
        },
      ]);
      expect(foci.map((f) => f.toJson()), [
        {'type': 'livekit', 'url': _sfu},
        {
          'type': 'livekit',
          'livekit_service_url': _service,
          'livekit_alias': room.id,
        },
      ]);
    });

    test('gets a token through the homeserver', () async {
      final jwt = await client.sCommLiveKitToken(
        url: _sfu,
        roomId: room.id,
        memberId: '$_me:DEV',
      );
      expect(SCommRtc.identityInToken(jwt), 'me-hash');
      final body = jsonDecode(requests.last.body) as Map<String, Object?>;
      expect(body, {
        'url': _sfu,
        'room_id': room.id,
        'slot_id': 'm.call#ROOM',
        'member_id': '$_me:DEV',
      });
    });
  });
}
