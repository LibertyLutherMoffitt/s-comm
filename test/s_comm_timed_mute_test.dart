// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/scheduled_send.dart';
import 'package:fluffychat/s_comm/timed_mute.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

/// Keeps one room's mute, and passes everything else on.
class _Server extends http.BaseClient {
  final http.Client inner;
  final calls = <String>[];
  Map<String, Object?>? until;
  bool muted = false;
  bool offline = false;
  _Server(this.inner);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = Uri.decodeComponent(request.url.path);
    final isTime = path.endsWith(SCommTimedMute.accountDataKey);
    final isRule = path.contains('/pushrules/global/room/');
    if (!isTime && !isRule) return inner.send(request);
    if (offline) throw http.ClientException('offline');
    calls.add('${request.method} ${isTime ? 'time' : 'rule'}');
    var status = 200;
    Object? answer = <String, Object?>{};
    final missing = {'errcode': 'M_NOT_FOUND', 'error': ''};
    switch ((request.method, isTime)) {
      case ('GET', true):
        answer = until ?? missing;
        if (until == null) status = 404;
      case ('PUT', true):
        until = jsonDecode((request as http.Request).body);
      case ('PUT', false):
        muted = true;
      case ('DELETE', false):
        if (!muted) {
          answer = missing;
          status = 404;
        }
        muted = false;
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(answer))),
      status,
      request: request,
    );
  }
}

void main() {
  late Client client;
  late Room room;
  late _Server server;

  /// What a sync would bring.
  void syncRules() => client.accountData['m.push_rules'] = BasicEvent(
    type: 'm.push_rules',
    content: {
      'global': {
        'room': [
          if (server.muted)
            {
              'rule_id': room.id,
              'actions': <Object?>[],
              'default': false,
              'enabled': true,
            },
        ],
      },
    },
  );

  Future<void> muteFor(Duration time) async {
    await room.sCommMute(until: DateTime.now().add(time));
    syncRules();
    server.calls.clear();
  }

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    client = await prepareTestClient();
    server = _Server(client.httpClient);
    client.httpClient = server;
    room = Room(id: RoomId('!mute:example.org'), client: client);
    client.rooms.add(room);
    syncRules();
  });

  tearDown(() async {
    SCommTimedMute.reset();
    SCommScheduledSend.stop();
    await client.dispose();
  });

  test('is muted until its time, and not a moment longer', () async {
    await muteFor(const Duration(hours: 1));
    expect(room.pushRuleState, PushRuleState.mentionsOnly);
    expect(SCommTimedMute.next([client]), room.sCommMutedUntil);
    await SCommTimedMute.endDue([client]);
    expect(server.calls, isEmpty);

    await muteFor(const Duration(seconds: -1));
    await SCommTimedMute.endDue([client]);
    expect(server.muted, isFalse);
    expect(server.until, isEmpty);
    expect(SCommTimedMute.next([client]), isNull);
  });

  test('the scheduled messages\' run ends it too', () async {
    await muteFor(const Duration(seconds: -1));
    SCommScheduledSend.start([client]);
    await SCommScheduledSend.sendDue();
    expect(server.muted, isFalse);
  });

  test('the time is stored before the mute', () async {
    await room.sCommMute(until: DateTime.now().add(const Duration(hours: 1)));
    expect(server.calls, ['PUT time', 'PUT rule']);
  });

  test('a mute without an end is left alone', () async {
    await muteFor(const Duration(seconds: -1));
    await room.sCommUnmute();
    syncRules();
    await room.sCommMute();
    syncRules();
    expect(room.sCommMutedUntil, isNull);
    await SCommTimedMute.endDue([client]);
    expect(server.muted, isTrue);
  });

  test('made longer on another device: stays muted', () async {
    await muteFor(const Duration(seconds: -1));
    final later = DateTime.now().add(const Duration(hours: 2));
    server.until = {'until': later.millisecondsSinceEpoch};
    await SCommTimedMute.endDue([client]);
    expect(server.muted, isTrue);
    expect(
      SCommTimedMute.next([client])?.millisecondsSinceEpoch,
      later.millisecondsSinceEpoch,
    );
  });

  test('unmuted already in another app: only the time goes', () async {
    await muteFor(const Duration(seconds: -1));
    server.muted = false;
    await SCommTimedMute.endDue([client]);
    expect(room.sCommMutedUntil, isNull);
  });

  test('offline: tried again later, not at once', () async {
    await muteFor(const Duration(seconds: -1));
    server.offline = true;
    await SCommTimedMute.endDue([client]);
    expect(SCommTimedMute.next([client])!.isAfter(DateTime.now()), isTrue);
    server.offline = false;
    await SCommTimedMute.endDue([client]);
    expect(server.muted, isTrue, reason: 'not before its next try');
    await SCommTimedMute.endDue([client], retryNow: true);
    expect(server.muted, isFalse);
  });

  testWidgets('asks for how long, and unmutes with one tap', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => sCommToggleMute(context, room),
              child: const Text('toggle'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('toggle'));
    await tester.pumpAndSettle();
    expect(find.text('Until I unmute it'), findsOneWidget);
    await tester.tap(find.text('For 8 hours'));
    await tester.pumpAndSettle();
    final hours = room.sCommMutedUntil!.difference(DateTime.now()).inMinutes;
    expect(hours, inInclusiveRange(478, 480));
    expect(server.muted, isTrue);

    syncRules();
    await tester.tap(find.text('toggle'));
    await tester.pumpAndSettle();
    expect(server.muted, isFalse);
    expect(room.sCommMutedUntil, isNull);
  });
}
