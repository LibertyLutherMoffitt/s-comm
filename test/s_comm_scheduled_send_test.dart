// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/scheduled_send.dart';
import 'package:fluffychat/s_comm/scheduled_send_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/test_client.dart';

/// Answers sends with [answer] and passes everything else on.
class _Server extends http.BaseClient {
  final http.Client inner;
  http.Response Function() answer = _ok;
  http.Response Function() joinedRooms = () =>
      http.Response(jsonEncode({'joined_rooms': <String>[]}), 200);
  final sends = <({String txid, Map<String, Object?> content})>[];
  _Server(this.inner);

  static http.Response _ok() =>
      http.Response(jsonEncode({'event_id': r'$sent'}), 200);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path.endsWith('/joined_rooms')) {
      final response = joinedRooms();
      return http.StreamedResponse(
        Stream.value(response.bodyBytes),
        response.statusCode,
        request: request,
      );
    }
    if (!request.url.path.contains('/send/')) return inner.send(request);
    sends.add((
      txid: request.url.pathSegments.last,
      content: jsonDecode((request as http.Request).body),
    ));
    final response = answer();
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      request: request,
    );
  }
}

void main() {
  test('the next 8:00 is today or tomorrow', () {
    expect(
      nextTimeAt(8, DateTime(2026, 12, 31, 7, 59)),
      DateTime(2026, 12, 31, 8),
    );
    expect(nextTimeAt(8, DateTime(2026, 12, 31, 8)), DateTime(2027, 1, 1, 8));
  });

  test('only commands that write a message can wait', () {
    for (final text in ['hi', '/me waves', '/plain *x*', 'a /leave', '/ x']) {
      expect(SCommScheduledSend.canSchedule(text), isTrue, reason: text);
    }
    for (final text in [
      '/leave',
      '/kick @a:b',
      '/LOGOUT',
      'Go secure @bob',
      'go insecure!',
    ]) {
      expect(SCommScheduledSend.canSchedule(text), isFalse, reason: text);
    }
  });

  group('sending', () {
    late Client client;
    late Room room;
    late _Server server;

    ScheduledMessage message(
      String id, {
      String text = 'good morning',
      Duration ago = const Duration(minutes: 1),
    }) => ScheduledMessage(
      id: id,
      clientName: client.clientName,
      roomId: room.id,
      text: text,
      sendAt: DateTime.now().subtract(ago),
    );
    List<ScheduledMessage> waiting() => SCommScheduledSend.forRoom(room);

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      client = await prepareTestClient();
      server = _Server(client.httpClient);
      client.httpClient = server;
      room = Room(id: RoomId('!later:example.org'), client: client);
      client.rooms.add(room);
      SCommScheduledSend.start([client]);
      await SCommScheduledSend.sendDue();
    });

    tearDown(() async {
      SCommScheduledSend.stop();
      await client.dispose();
    });

    test('sends what is due, once, and keeps the rest', () async {
      await SCommScheduledSend.save(
        message('later', ago: const Duration(hours: -1)),
      );
      await SCommScheduledSend.save(message('due', text: '/me **waves**'));
      await Future.wait([
        SCommScheduledSend.sendDue(),
        SCommScheduledSend.sendDue(),
      ]);
      await SCommScheduledSend.sendDue();
      expect(server.sends.single.txid, 'due');
      expect(server.sends.single.content['msgtype'], 'm.emote');
      expect(server.sends.single.content['body'], '**waves**');
      expect(waiting().single.id, 'later');
    });

    test('a failure is tried again later with the same transaction', () async {
      server.answer = () =>
          http.Response(jsonEncode({'errcode': 'M_UNKNOWN', 'error': ''}), 500);
      await SCommScheduledSend.save(message('a'));
      await SCommScheduledSend.sendDue();
      expect(waiting().single.attempts, 1);
      expect(waiting().single.due.isAfter(DateTime.now()), isTrue);
      await SCommScheduledSend.sendDue();
      expect(server.sends.length, 1, reason: 'not before its next try');

      server.answer = _Server._ok;
      await SCommScheduledSend.sendDue(retryNow: true);
      expect(server.sends.map((s) => s.txid), ['a', 'a']);
      expect(waiting(), isEmpty);
    });

    test('a refused message waits for the user', () async {
      server.answer = () => http.Response(
        jsonEncode({'errcode': 'M_FORBIDDEN', 'error': ''}),
        403,
      );
      await SCommScheduledSend.save(message('a'));
      await SCommScheduledSend.sendDue();
      await SCommScheduledSend.sendDue(retryNow: true);
      expect(server.sends.length, 1);
      expect(waiting().single.refused, isTrue);

      server.answer = _Server._ok;
      await SCommScheduledSend.sendNow(waiting().single);
      expect(waiting(), isEmpty);
    });

    test('a message for a room that was left waits for the user', () async {
      client.rooms.remove(room);
      await SCommScheduledSend.save(message('a'));

      // Can't tell while offline, or while another device's join isn't here.
      server.joinedRooms = () => http.Response('{}', 502);
      await SCommScheduledSend.sendDue();
      expect(waiting().single.refused, isFalse);
      server.joinedRooms = () => http.Response(
        jsonEncode({
          'joined_rooms': [room.id],
        }),
        200,
      );
      await SCommScheduledSend.sendDue(retryNow: true);
      expect(waiting().single.refused, isFalse);
      expect(SCommScheduledSend.forLeftRooms(client), isEmpty);

      server.joinedRooms = () =>
          http.Response(jsonEncode({'joined_rooms': <String>[]}), 200);
      await SCommScheduledSend.sendDue(retryNow: true);
      expect(waiting().single.refused, isTrue);
      expect(SCommScheduledSend.forLeftRooms(client).single.id, 'a');
      expect(server.sends, isEmpty);
    });

    test('survives a restart, and goes when the account does', () async {
      final saved = message('a');
      await SCommScheduledSend.save(
        saved.changed(sendAt: DateTime.now().add(const Duration(days: 1))),
      );
      await AppSettings.store.reload();
      expect(waiting().single.text, saved.text);
      await SCommScheduledSend.removeForClient('someone else');
      expect(waiting(), hasLength(1));
      await SCommScheduledSend.removeForClient(client.clientName);
      expect(waiting(), isEmpty);
    });
  });

  testWidgets('schedules from the sheet, and deletes from the list', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final client = _FakeClient();
    final room = _NamedRoom(id: RoomId('!later:example.org'), client: client);
    bool? scheduled;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                LeftChatScheduledMessages(client),
                ScheduledMessagesBar(room),
                // The way the send button is built.
                GestureDetector(
                  onSecondaryTap: () async => scheduled = await scheduleMessage(
                    context,
                    room,
                    text: 'good morning',
                    bubble: null,
                  ),
                  child: IconButton(
                    tooltip: 'Send',
                    onPressed: () => fail('sent at once'),
                    onLongPress: () async => scheduled = await scheduleMessage(
                      context,
                      room,
                      text: 'good morning',
                      bubble: null,
                    ),
                    icon: const Icon(Icons.send_outlined),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.send_outlined), buttons: 0x02);
    await tester.pumpAndSettle();
    expect(find.text('Send later'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(scheduled, isFalse);

    await tester.longPress(find.byIcon(Icons.send_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('8:00 AM'));
    await tester.pumpAndSettle();
    expect(scheduled, isTrue);
    final message = SCommScheduledSend.forRoom(room).single;
    expect((message.sendAt.hour, message.sendAt.minute), (8, 0));

    await tester.tap(find.textContaining('Scheduled:'));
    await tester.pumpAndSettle();
    expect(find.text('good morning'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.adaptive.more));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(SCommScheduledSend.forRoom(room), isEmpty);
    expect(find.text('None left'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // The client doesn't know the room any more.
    await SCommScheduledSend.save(
      message.failed(refused: true, now: DateTime.now()),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('no longer in Breakfast'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.delete_outlined));
    await tester.pumpAndSettle();
    expect(find.textContaining('no longer in'), findsNothing);
    expect(SCommScheduledSend.forRoom(room), isEmpty);
  });
}

class _FakeClient extends Fake implements Client {
  @override
  final accountData = <String, BasicEvent>{};
  @override
  String get clientName => 'test';
  @override
  String generateUniqueTransactionId() => 'txid';
  @override
  Room? getRoomById(RoomId id) => null;
}

class _NamedRoom extends Room {
  _NamedRoom({required super.id, required super.client});

  @override
  String getLocalizedDisplayname([
    MatrixLocalizations i18n = const MatrixDefaultLocalizations(),
  ]) => 'Breakfast';
}
