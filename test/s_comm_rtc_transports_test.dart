// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: implementation_imports, invalid_use_of_internal_member

import 'dart:convert';

import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show Response;
import 'package:http/testing.dart';
import 'package:matrix/matrix.dart';
import 'package:matrix/src/models/timeline_chunk.dart';

class _Database extends Fake implements DatabaseApi {}

void main() {
  test('finds the call service a homeserver announces', () {
    // What Synapse answers.
    expect(
      sCommLiveKitServiceUrls({
        'rtc_transports': [
          {'type': 'other', 'livekit_service_url': 'https://no.example'},
          {'type': 'livekit', 'livekit_service_url': 'https://rtc.example'},
        ],
      }),
      ['https://rtc.example'],
    );
    expect(
      sCommLiveKitServiceUrls({
        'transports': [
          {'type': 'm.livekit', 'url': 'https://rtc.example/jwt'},
          {'type': 'm.livekit', 'url': 'wss://sfu.example'},
        ],
      }),
      ['https://rtc.example/jwt'],
    );
    expect(sCommLiveKitServiceUrls({}), isEmpty);
    expect(sCommLiveKitServiceUrls({'rtc_transports': 'x'}), isEmpty);
  });

  test('asks the homeserver, also if it has no well-known file', () async {
    final client =
        Client(
            'test',
            database: _Database(),
            httpClient: MockClient(
              (request) async => switch (request.url.path) {
                '/_matrix/client/unstable/org.matrix.msc4143/rtc/transports' =>
                  Response(
                    jsonEncode({
                      'rtc_transports': [
                        {
                          'type': 'livekit',
                          'livekit_service_url': 'https://rtc.example',
                        },
                      ],
                    }),
                    200,
                  ),
                _ => Response('{"errcode":"M_UNRECOGNIZED"}', 404),
              },
            ),
          )
          ..homeserver = Uri.parse('https://example.org')
          ..bearerToken = 'token';
    expect(await client.getLiveKitServiceUrls(), ['https://rtc.example']);
  });

  test('shows who raised a hand in a call', () {
    final client = Client('test', database: _Database());
    final room = Room(id: const RoomId('!call:example.org'), client: client);
    const alice = '@alice:example.org', bob = '@bob:example.org';
    Event event(
      String id,
      String sender,
      String type,
      Map<String, Object?> content, [
      String? stateKey,
    ]) => Event(
      room: room,
      eventId: EventId(id),
      senderId: UserId(sender),
      type: type,
      originServerTs: DateTime(2026),
      content: content,
      stateKey: stateKey,
      status: EventStatus.synced,
    );

    for (final user in [alice, bob]) {
      room.setState(
        event(user, user, 'org.matrix.msc3401.call.member', {
          'application': 'm.call',
        }, '_${user}_DEVICE_m.call'),
      );
    }
    final relation = {
      'rel_type': 'm.annotation',
      'event_id': alice,
      'key': '🖐️',
    };
    final timeline = Timeline(
      room: room,
      chunk: TimelineChunk(events: []),
    );
    addTearDown(timeline.cancelSubscriptions);
    timeline.aggregatedEvents[const EventId(alice)] = {
      'm.annotation': {
        event('hand', alice, 'm.reaction', {'m.relates_to': relation}),
      },
    };
    expect(room.participantRaisedHandInMatrixRtcCall(alice, timeline), isTrue);
    expect(room.participantRaisedHandInMatrixRtcCall(bob, timeline), isFalse);
  });
}
