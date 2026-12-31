// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/browser_sign_in.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/translation/android_os_translation_engine.dart';
import 'package:fluffychat/s_comm/translation/libre_translate_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_server_account.dart';
import 'package:fluffychat/s_comm/translation/translation_service.dart';
import 'package:fluffychat/s_comm/translation/translation_settings.dart';
import 'package:fluffychat/s_comm/translation/translators.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryStore implements TranslationSessionStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String? value) async => this.value = value;
}

const pair = TranslationPair(
  TranslationLanguage.norwegian,
  TranslationLanguage.english,
);
final server = Uri.parse('https://example.org/translate');
final redirect = Uri.parse('s-comm:/login');

/// A translation server with sign-in, like rhysfuller.com.
class FakeServer {
  int issued = 0;
  bool tokenServerDown = false;
  bool noAccess = false;
  String? validAccess;
  String? validRefresh;
  String? challenge;
  final tokenRequests = <Map<String, String>>[];
  final revoked = <String>[];
  final texts = <String>[];

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  http.Response issue() {
    issued++;
    validAccess = 'access$issued';
    validRefresh = 'refresh$issued';
    return json({'access_token': validAccess, 'refresh_token': validRefresh});
  }

  Future<http.Response> handle(http.Request request) async {
    switch (request.url.path) {
      case '/o/token/':
        final body = request.bodyFields;
        tokenRequests.add(body);
        if (tokenServerDown) return json({}, 500);
        if (body['grant_type'] == 'refresh_token') {
          return body['refresh_token'] == validRefresh
              ? issue()
              : json({'error': 'invalid_grant'}, 400);
        }
        final hash = sha256.convert(ascii.encode(body['code_verifier']!));
        return body['code'] == 'code1' &&
                base64UrlEncode(hash.bytes).replaceAll('=', '') == challenge
            ? issue()
            : json({'error': 'invalid_grant'}, 400);
      case '/o/revoke_token/':
        revoked.add(request.bodyFields['token']!);
        return json({});
    }
    if (request.method == 'POST') texts.add(request.body);
    if (request.headers['Authorization'] != 'Bearer $validAccess') {
      return json({
        'error': 'Sign in to use the translator',
        'sign_in': {
          'authorize_url': 'https://example.org/o/authorize/',
          'token_url': 'https://example.org/o/token/',
          'revoke_url': 'https://example.org/o/revoke_token/',
          'client_id': 's-comm',
          'scope': 'translate',
        },
      }, 401);
    }
    if (noAccess) return json({'error': 'Ask for access.'}, 403);
    return request.url.path.endsWith('languages')
        ? json([
            {
              'code': 'en',
              'targets': ['nb'],
            },
            {
              'code': 'nb',
              'targets': ['en'],
            },
          ])
        : json({'translatedText': 'Hi'});
  }

  /// The user approving in the browser.
  Future<Uri> approve(Uri url, Uri redirectUrl) async {
    expect(url.path, '/o/authorize/');
    expect(url.queryParameters['redirect_uri'], redirectUrl.toString());
    expect(url.queryParameters['code_challenge_method'], 'S256');
    challenge = url.queryParameters['code_challenge'];
    return redirectUrl.replace(
      queryParameters: {'code': 'code1', 'state': url.queryParameters['state']},
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeServer fake;
  late MemoryStore store;
  late TranslationServerAccount account;
  late LibreTranslateEngine engine;

  TranslationServerAccount newAccount() => TranslationServerAccount(
    store: store,
    createClient: () => MockClient(fake.handle),
  );
  LibreTranslateEngine newEngine() => LibreTranslateEngine(
    server: () => server,
    createClient: () => MockClient(fake.handle),
    account: account,
  );

  setUp(() {
    fake = FakeServer();
    store = MemoryStore();
    account = newAccount();
    engine = newEngine();
  });

  Future<TranslationSignInInfo> wanted() async {
    try {
      await engine.fetchLanguages(server);
    } on TranslationSignInRequired catch (e) {
      return e.info;
    }
    fail('should have asked to sign in');
  }

  Future<void> signIn() async => account.signIn(
    server,
    await wanted(),
    redirectUrl: redirect,
    openBrowser: fake.approve,
  );

  test('asks to sign in, then translates', () async {
    await expectLater(
      TranslationService([engine]).translate('Hei', pair),
      throwsA(isA<TranslationNeedsSignInException>()),
    );
    await signIn();
    expect(await engine.translate('Hei', pair), 'Hi');
  });

  test('gets no text before the user signs in', () async {
    await expectLater(
      engine.detect('Hei'),
      throwsA(isA<TranslationSignInRequired>()),
    );
    await expectLater(
      engine.translate('Hei', pair),
      throwsA(isA<TranslationNeedsSignInException>()),
    );
    expect(fake.texts, isEmpty);
  });

  test('a missing download on the phone hides neither the sign-in nor a '
      'refusal by the server', () async {
    final phone = AndroidOsTranslationEngine(isAndroid: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel(AndroidOsTranslationEngine.channelName),
          (_) async => [
            {'source': 'no', 'target': 'en', 'state': 'needsDownload'},
          ],
        );
    final service = TranslationService([phone, engine]);
    await expectLater(
      service.translate('Hei', pair),
      throwsA(isA<TranslationNeedsSignInException>()),
    );

    await signIn();
    fake.noAccess = true;
    await expectLater(
      service.translate('Hei', pair),
      throwsA(
        isA<TranslationNeedsDownloadException>().having(
          (e) => e.otherFailure?.reason,
          'reason',
          'Ask for access.',
        ),
      ),
    );

    fake.noAccess = false;
    expect((await service.translate('Hei', pair)).text, 'Hi');
  });

  test('stays signed in after a restart, renewing when needed', () async {
    await signIn();
    account = newAccount();
    engine = newEngine();
    fake.validAccess = 'expired';
    expect(await engine.translate('Hei', pair), 'Hi');
    expect(fake.issued, 2);
    expect(store.value, contains('refresh2'));
  });

  test('requests at the same time renew only once', () async {
    await signIn();
    await engine.fetchLanguages(server);
    fake.validAccess = 'expired';
    final results = await Future.wait([
      for (var i = 0; i < 5; i++) engine.translate('Hei', pair),
    ]);
    expect(results, everyElement('Hi'));
    expect(fake.issued, 2);
  });

  test('asks again when the server ended the sign-in', () async {
    await signIn();
    fake
      ..validAccess = null
      ..validRefresh = null;
    await expectLater(
      engine.translate('Hei', pair),
      throwsA(isA<TranslationNeedsSignInException>()),
    );
    expect(store.value, isNull);
  });

  test('a server having a bad moment does not sign the user out', () async {
    await signIn();
    fake
      ..validAccess = 'expired'
      ..tokenServerDown = true;
    await expectLater(
      engine.translate('Hei', pair),
      throwsA(isA<TranslationFailedException>()),
    );
    fake.tokenServerDown = false;
    expect(await engine.translate('Hei', pair), 'Hi');
  });

  test('signing out forgets and revokes the sign-in', () async {
    await signIn();
    await account.signOut();
    expect(store.value, isNull);
    expect(fake.revoked, ['refresh1']);
    expect(await account.accessToken(server), isNull);
    expect(await account.signedInServer(), isNull);
  });

  test('gets no text after signing out, though it was just used', () async {
    await signIn();
    expect(await account.signedInServer(), server);
    expect(await engine.translate('Hei', pair), 'Hi');
    await account.signOut();
    fake.texts.clear();
    await expectLater(
      engine.translate('Hemmelig', pair),
      throwsA(isA<TranslationNeedsSignInException>()),
    );
    await expectLater(
      engine.detect('Hemmelig'),
      throwsA(isA<TranslationSignInRequired>()),
    );
    expect(fake.texts, isEmpty);
  });

  test('never sends the token to another server', () async {
    await signIn();
    expect(await account.accessToken(server), 'access1');
    expect(
      await account.accessToken(Uri.parse('https://evil.example/translate')),
      isNull,
    );
  });

  test('refuses an answer to someone else\'s sign-in, or a refusal', () async {
    final info = await wanted();
    for (final answer in [
      {'code': 'code1', 'state': 'other'},
      {'code': 'code1'},
    ]) {
      await expectLater(
        account.signIn(
          server,
          info,
          redirectUrl: redirect,
          openBrowser: (_, _) async =>
              redirect.replace(queryParameters: answer),
        ),
        throwsA(isA<BrowserSignInException>()),
      );
    }
    await expectLater(
      account.signIn(
        server,
        info,
        redirectUrl: redirect,
        openBrowser: (url, _) async => redirect.replace(
          queryParameters: {
            'error': 'access_denied',
            'state': url.queryParameters['state'],
          },
        ),
      ),
      throwsA(
        isA<BrowserSignInException>().having(
          (e) => e.message,
          'message',
          'You declined access',
        ),
      ),
    );
    expect(fake.tokenRequests, isEmpty);
    expect(store.value, isNull);
  });

  test('a server cannot send the sign-in elsewhere', () {
    final json = {
      'authorize_url': 'https://example.org/o/authorize/',
      'token_url': 'https://example.org/o/token/',
      'client_id': 's-comm',
      'scope': 'translate',
    };
    expect(TranslationSignInInfo.parse(json, server), isNotNull);
    for (final url in [
      'https://evil.example/o/token/',
      'http://example.org/o/token/',
      '/o/token/',
    ]) {
      expect(
        TranslationSignInInfo.parse({...json, 'token_url': url}, server),
        isNull,
        reason: url,
      );
    }
  });

  testWidgets('settings sign out', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await SCommSettings.translationServer.setItem('$server');
    await tester.runAsync(signIn);
    final original = Translators.account;
    Translators.account = account;
    addTearDown(() => Translators.account = original);
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Scaffold(body: TranslationSettings()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out of example.org'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out of example.org'), findsNothing);
    expect(store.value, isNull);
    expect(fake.revoked, ['refresh1']);
  });
}
