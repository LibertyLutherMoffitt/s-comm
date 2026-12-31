// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/pages/call/call_view_model.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call_member.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = binding.defaultBinaryMessenger;
  late Room room;

  setUpAll(() async {
    messenger.setMockMessageHandler(
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi'
      '.toggle',
      (_) async => const StandardMessageCodec().encodeMessage([null]),
    );
    final client = await prepareTestClient();
    room = client.getRoomById(RoomId('!726s6s6q:example.com'))!;
    final other = UserId('@alice:example.com');
    client.accountData['m.direct'] = BasicEvent(
      type: 'm.direct',
      content: {
        other: [room.id],
      },
    );
    // ignore: invalid_use_of_internal_member
    room.setState(
      Event(
        eventId: EventId(r'$call'),
        type: MatrixRtcCallMember.eventType,
        stateKey: '_${other}_PHONE_m.call',
        senderId: other,
        originServerTs: DateTime.now(),
        room: room,
        content: {
          'expires': const Duration(hours: 4).inMilliseconds,
          'focus_active': {
            'type': 'livekit',
            'focus_selection': 'oldest_membership',
          },
          'foci_preferred': [
            {
              'type': 'livekit',
              'livekit_service_url': 'https://sfu.example.com',
            },
          ],
        },
      ),
    );
    expect(room.isDirectChat, isTrue);
  });

  Future<void> expectNotJoined(CallViewModel call) async {
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(call.value.error, isNull);
    expect(
      FakeMatrixApi.calledEndpoints.entries
          .where((e) => e.key.contains(MatrixRtcCallMember.eventType))
          .expand((e) => e.value)
          .where((content) => '$content' != '{}'),
      isEmpty,
    );
  }

  test('hanging up while a call is being set up does not join it', () async {
    // Setting up waits for WebRTC, which a real phone takes a moment for.
    final reached = Completer<void>(), webRtc = Completer<void>();
    messenger.setMockMethodCallHandler(
      const MethodChannel('FlutterWebRTC.Method'),
      (call) async {
        if (call.method == 'initialize') {
          reached.complete();
          await webRtc.future;
        }
        return {'keyProviderId': 'k'};
      },
    );
    FakeMatrixApi.calledEndpoints.clear();
    final call = CallViewModel(room: room);
    await reached.future.timeout(const Duration(seconds: 5));
    call.dispose();
    webRtc.complete();
    await expectNotJoined(call);
  });

  test('hanging up just before joining does not join either', () async {
    messenger.setMockMethodCallHandler(
      const MethodChannel('FlutterWebRTC.Method'),
      (call) async => {'keyProviderId': 'k'},
    );
    FakeMatrixApi.calledEndpoints.clear();
    final joining = Completer<void>();
    final call = CallViewModel(room: room);
    call.addListener(() {
      if (call.value.isLoading && !joining.isCompleted) joining.complete();
    });
    await joining.future.timeout(const Duration(seconds: 5));
    call.dispose();
    await expectNotJoined(call);
  });

  test('hanging up while being listed again leaves the call', () async {
    messenger.setMockMethodCallHandler(
      const MethodChannel('FlutterWebRTC.Method'),
      (call) async => {'keyProviderId': 'k'},
    );
    List<Object?> sent() => [
      for (final MapEntry(:key, :value)
          in FakeMatrixApi.calledEndpoints.entries)
        if (key.contains(MatrixRtcCallMember.eventType)) ...value,
    ];
    final call = CallViewModel(room: room);
    // Let the call that starts by itself fail, as there is no server for it.
    // That lists nobody, as it never got a token: find where we would be.
    await Future<void>.delayed(const Duration(seconds: 1));
    FakeMatrixApi.calledEndpoints.clear();
    // Which the fake server doesn't know yet.
    await room.setMatrixRtcMembershipState(const []).catchError((_) => '');
    final path = FakeMatrixApi.calledEndpoints.keys.singleWhere(
      (path) => path.contains(MatrixRtcCallMember.eventType),
    );
    var hungUp = false;
    FakeMatrixApi.currentApi!.api['PUT']![path] = (_) {
      // Hangs up while the server is still answering.
      if (!hungUp) call.dispose();
      hungUp = true;
      return {'event_id': r'$own'};
    };
    FakeMatrixApi.calledEndpoints.clear();
    // Without a call server it would count as lost.
    call.value.isLoading = true;
    call.value.error = null;
    call.startTime = DateTime.now();
    await call.stayListed(.voice, const []);
    expect(sent(), hasLength(2));
    expect('${sent().last}', '{}');
  });
}
