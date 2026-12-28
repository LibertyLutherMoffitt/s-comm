// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: depend_on_referenced_packages, invalid_use_of_internal_member

import 'package:fluffychat/l10n/l10n_en.dart';
import 'package:fluffychat/s_comm/call_ring.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

const _channel = MethodChannel('flutter_callkit_incoming');
const _events = 'flutter_callkit_incoming_events';

/// Ringing on phones, with their call screen faked.
void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final ringing = <Map<Object?, Object?>>[];
  final accepted = <String>[];
  late Room room;

  Future<void> happens(String event, Map<Object?, Object?> call) =>
      messenger.handlePlatformMessage(
        _events,
        const StandardMethodCodec().encodeSuccessEnvelope({
          'event': 'com.hiennv.flutter_callkit_incoming.$event',
          'body': call,
        }),
        (_) {},
      );

  void callMember({required bool present}) => room.setState(
    Event(
      room: room,
      eventId: const EventId(r'$member'),
      senderId: UserId('@bob:localhost'),
      type: 'org.matrix.msc3401.call.member',
      originServerTs: DateTime.now(),
      stateKey: '_@bob:localhost_BOB_m.call',
      content: present
          ? {
              'application': 'm.call',
              'call_id': '',
              'device_id': 'BOB',
              'expires': 14400000,
              'created_at': DateTime.now().millisecondsSinceEpoch,
              'foci_preferred': <Object?>[],
              'focus_active': {
                'type': 'livekit',
                'focus_selection': 'oldest_membership',
              },
            }
          : {},
    ),
  );

  Event ring() => Event(
    room: room,
    eventId: const EventId(r'$ring'),
    senderId: UserId('@bob:localhost'),
    type: RtcNotificationContent.eventType,
    originServerTs: DateTime.now(),
    content: {
      'notification_type': 'ring',
      'sender_ts': DateTime.now().millisecondsSinceEpoch,
      'lifetime': 30000,
      'm.call.intent': 'voice',
    },
  );

  bool toldCaller() => FakeMatrixApi.calledEndpoints.keys.any(
    (path) => path.contains(SCommCallRing.declineType),
  );

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
  }

  setUp(() async {
    ringing.clear();
    accepted.clear();
    final client = await prepareTestClient(loggedIn: true);
    room = client.getRoomById(RoomId('!726s6s6q:example.com'))!;
    FakeMatrixApi.calledEndpoints.clear();
    messenger.setMockMethodCallHandler(const MethodChannel(_events), (_) async {
      return null;
    });
    messenger.setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'activeCalls':
          return ringing;
        case 'showCallkitIncoming':
          ringing.add(call.arguments as Map);
        case 'endCall':
          final ended = ringing.toList();
          ringing.clear();
          // What Android does for a call that wasn't answered.
          for (final call in ended) {
            await happens('ACTION_CALL_DECLINE', call);
          }
      }
      return null;
    });
    // As the chat list does.
    final sub = SCommCallRing.phoneEvents.listen((event) {
      if (event is CallEventActionCallAccept) {
        accepted.add(event.callKitParams.id);
      }
    });
    addTearDown(sub.cancel);
  });

  test('tells the caller about a decline, and rings once', () async {
    callMember(present: true);
    final call = showIncomingCall(ring(), L10nEn());
    await until(() => ringing.isNotEmpty);
    expect(ringing.single['type'], 0, reason: 'a voice call');

    // The push came twice.
    await showIncomingCall(ring(), L10nEn());
    expect(ringing, hasLength(1));

    final params = ringing.single;
    ringing.clear();
    await happens('ACTION_CALL_DECLINE', params);
    await until(toldCaller);
    await call;

    // The chat list still hears of the next call.
    await happens('ACTION_CALL_ACCEPT', params);
    await until(() => accepted.isNotEmpty);
  });

  test('a call that the caller ended is no decline', () async {
    callMember(present: true);
    final call = showIncomingCall(ring(), L10nEn());
    await until(() => ringing.isNotEmpty);
    callMember(present: false);
    await call;
    expect(ringing, isEmpty);
    await pumpEventQueue();
    expect(toldCaller(), isFalse);
  });
}
