// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/input_bar.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'utils/test_client.dart';

class _Server extends http.BaseClient {
  final http.Client inner;
  Map<String, Object?>? stored;
  _Server(this.inner);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!request.url.path.endsWith(SCommNicknames.accountDataKey)) {
      return inner.send(request);
    }
    if (request.method == 'PUT') {
      stored = jsonDecode((request as http.Request).body);
    }
    final found = request.method == 'PUT' || stored != null;
    return http.StreamedResponse(
      Stream.value(
        utf8.encode(
          jsonEncode(
            request.method == 'PUT'
                ? <String, Object?>{}
                : stored ?? {'errcode': 'M_NOT_FOUND', 'error': ''},
          ),
        ),
      ),
      found ? 200 : 404,
      request: request,
    );
  }
}

void main() {
  const bob = '@bob:example.org';
  late Client client;
  late Room room;
  late _Server server;

  User user() => room.unsafeGetUserFromMemoryOrFallback(UserId(bob));

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    client = await prepareTestClient();
    server = _Server(client.httpClient);
    client.httpClient = server;
    room = Room(id: RoomId('!nick:example.org'), client: client);
    client.rooms.add(room);
    // ignore: invalid_use_of_internal_member
    room.setState(
      StrippedStateEvent(
        type: EventTypes.RoomMember,
        stateKey: bob,
        senderId: UserId(bob),
        content: {'membership': 'join', 'displayname': 'Robert'},
      ),
    );
    client.accountData['m.direct'] = BasicEvent(
      type: 'm.direct',
      content: {
        bob: [room.id],
      },
    );
  });

  tearDown(() => client.dispose());

  test('is shown for the person and their direct chat', () async {
    expect(user().sCommName, 'Robert');
    expect(room.sCommDisplayname(), 'Robert');
    await client.setSCommNickname(bob, ' Bobby ');
    expect(user().sCommName, 'Bobby');
    expect(room.sCommDisplayname(), 'Bobby');

    await client.setSCommNickname(bob, ' ');
    expect(user().sCommName, 'Robert');
    expect(room.sCommDisplayname(), 'Robert');
  });

  test('a chat with a name of its own keeps it', () async {
    await client.setSCommNickname(bob, 'Bobby');
    // ignore: invalid_use_of_internal_member
    room.setState(
      StrippedStateEvent(
        type: EventTypes.RoomName,
        stateKey: '',
        senderId: UserId(bob),
        content: {'name': 'Plans'},
      ),
    );
    expect(room.sCommDisplayname(), 'Plans');
  });

  test('is never in what is sent', () async {
    await client.setSCommNickname(bob, 'Bobby');
    expect(user().mention, '@Robert');
    expect(user().calcDisplayname(), 'Robert');
    expect(room.getLocalizedDisplayname(), 'Robert');
  });

  test('keeps names given on other devices meanwhile', () async {
    server.stored = {
      'names': {'@eve:example.org': 'E'},
    };
    await client.setSCommNickname(bob, 'Bobby');
    expect(server.stored, {
      'names': {'@eve:example.org': 'E', bob: 'Bobby'},
    });
  });

  test('malformed account data gives no nickname', () {
    for (final names in <Object?>[
      null,
      'x',
      [1],
      {bob: 3},
      {bob: ' '},
    ]) {
      client.accountData[SCommNicknames.accountDataKey] = BasicEvent(
        type: SCommNicknames.accountDataKey,
        content: {'names': names},
      );
      expect(user().sCommName, 'Robert', reason: '$names');
    }
  });

  testWidgets('an @ finds the nickname, and inserts their own name', (
    tester,
  ) async {
    await tester.runAsync(() => client.setSCommNickname(bob, 'Bobbykins'));
    final controller = TextEditingController(text: '@bobbyk');
    controller.selection = const TextSelection.collapsed(offset: 7);
    final bar = InputBar(
      room: room,
      controller: controller,
      decoration: const InputDecoration(),
      suggestionEmojis: const [],
    );
    final found = bar.getSuggestions(controller.value);
    expect(found.single['displayname'], 'Bobbykins');
    expect(bar.insertSuggestion(found.single).trim(), '@Robert');
  });

  testWidgets('the profile asks for it, and redraws with it', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(
          body: SCommProfileName(
            client: client,
            userId: bob,
            ownName: 'Robert',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Give a nickname'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Bobby');
    await tester.tap(find.text('Ok').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Bobby'), findsOneWidget);
    expect(find.text('Robert'), findsOneWidget);
    expect(find.byTooltip('Change nickname'), findsOneWidget);
  });
}
