// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

@TestOn('linux')
library;

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/game_cards/game_api.dart';
import 'package:fluffychat/s_comm/game_cards/game_link.dart';
import 'package:fluffychat/s_comm/game_cards/game_state.dart';
import 'package:fluffychat/s_comm/game_cards/site_account.dart';
import 'package:fluffychat/s_comm/sign_in_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  // What the plugin answers without a Secret Service on the bus.
  final missing = PlatformException(
    code: 'Libsecret error',
    message: 'secret_service_get_sync: The name is not activatable',
  );
  final locked = PlatformException(
    code: 'KeyringLocked',
    message: 'KeyringLocked',
  );

  late Map<String, String> keyring;
  PlatformException? problem;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    keyring = {};
    problem = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (problem case final problem?) throw problem;
      final key = call.arguments['key'] as String;
      switch (call.method) {
        case 'read':
          return keyring[key];
        case 'write':
          keyring[key] = call.arguments['value'] as String;
        case 'delete':
          keyring.remove(key);
      }
      return null;
    });
  });

  Future<String?> inSettings() async =>
      (await SharedPreferences.getInstance()).getString('key');

  test('uses the keyring when there is one', () async {
    await SignInStorage.write('key', 'a');
    expect(keyring, {'key': 'a'});
    expect(await inSettings(), isNull);
    expect(await SignInStorage.read('key'), 'a');
    await SignInStorage.write('key', null);
    expect(await SignInStorage.read('key'), isNull);
  });

  test('uses the settings without a keyring', () async {
    problem = missing;
    expect(await SignInStorage.read('key'), isNull);
    await SignInStorage.write('key', 'a');
    expect(await SignInStorage.read('key'), 'a');
    await SignInStorage.write('key', null);
    expect(await SignInStorage.read('key'), isNull);
  });

  test('moves to the keyring once there is one', () async {
    keyring['key'] = 'old';
    problem = missing;
    await SignInStorage.write('key', 'a');
    problem = null;
    expect(await SignInStorage.read('key'), 'a');
    await SignInStorage.write('key', 'b');
    expect(keyring, {'key': 'b'});
    expect(await inSettings(), isNull);
  });

  test("a locked keyring doesn't put it in the settings", () async {
    problem = locked;
    final stillLocked = throwsA(
      isA<PlatformException>().having((e) => e.code, 'code', locked.code),
    );
    await expectLater(SignInStorage.write('key', 'a'), stillLocked);
    await expectLater(SignInStorage.read('key'), stillLocked);
    expect(await inSettings(), isNull);
  });

  test('games know you without a keyring', () async {
    problem = missing;
    await AppSettings.init(loadWebConfigFile: false);
    addTearDown(() => GameApi.testClient = null);
    GameApi.testClient = MockClient((request) async {
      final path = request.url.path;
      if (path == '/o/token/') {
        return http.Response(
          jsonEncode({'access_token': 'a', 'refresh_token': 'r'}),
          200,
        );
      }
      if (path == '/api/hnef/3/state/' &&
          request.headers['Authorization'] == 'Bearer a') {
        return http.Response(
          jsonEncode({'me': 'bob', 'player1': 'alice', 'player2': 'bob'}),
          200,
        );
      }
      return http.Response('{"error": "sign_in"}', 401);
    });
    await SiteAccount.signIn(
      redirectUrl: Uri.parse('http://localhost:3001/login'),
      openBrowser: (url, redirect) async => redirect.replace(
        queryParameters: {
          'state': url.queryParameters['state'],
          'code': 'code',
        },
      ),
    );
    final state = await GameState.load(const GameLink(GameKind.hnef, '3'));
    expect(state.you, 1);
  });
}
