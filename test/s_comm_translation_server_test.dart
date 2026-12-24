// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/translation/android_os_translation_engine.dart';
import 'package:fluffychat/s_comm/translation/libre_translate_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_settings.dart';
import 'package:fluffychat/s_comm/translation/translators.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const nb = TranslationLanguage.norwegian;
const la = TranslationLanguage.latin;
const eo = TranslationLanguage.esperanto;
const en = TranslationLanguage.english;
const nbEo = TranslationPair(nb, eo);

/// Answers in the format of LibreTranslate 1.11.
const languages = [
  {
    'code': 'en',
    'name': 'English',
    'targets': ['en', 'eo', 'fr', 'nb'],
  },
  {
    'code': 'eo',
    'name': 'Esperanto',
    'targets': ['en', 'eo', 'nb'],
  },
  {
    'code': 'fr',
    'name': 'French',
    'targets': ['en', 'fr'],
  },
  {
    'code': 'nb',
    'name': 'Norwegian',
    'targets': ['en', 'eo', 'nb'],
  },
];

void main() {
  late HttpServer server;
  late Uri address;
  late List<(String, Object?)> requests;
  late (int, String) Function(String path, Object? body) answer;

  (int, String) goodAnswer(String path, Object? body) => switch (path) {
    '/lt/languages' => (200, jsonEncode(languages)),
    '/lt/translate' => (200, jsonEncode({'translatedText': 'Saluton ĉiuj'})),
    '/lt/detect' => (
      200,
      jsonEncode([
        {'confidence': 12.0, 'language': 'fr'},
        {'confidence': 30.0, 'language': 'en'},
        {'confidence': 90.0, 'language': 'nb'},
      ]),
    ),
    _ => (404, '{}'),
  };

  setUp(() async {
    // Widget tests block real requests; these go to a server on this machine.
    HttpOverrides.global = null;
    requests = [];
    answer = goodAnswer;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    address = Uri.parse('http://127.0.0.1:${server.port}/lt');
    server.listen((request) async {
      final text = await utf8.decodeStream(request);
      final body = text.isEmpty ? null : jsonDecode(text);
      requests.add((request.uri.path, body));
      final (status, response) = answer(request.uri.path, body);
      request.response.statusCode = status;
      request.response.add(utf8.encode(response));
      await request.response.close();
    });
  });
  tearDown(() => server.close(force: true));

  LibreTranslateEngine engine() => LibreTranslateEngine(
    server: () => address,
    createClient: http.Client.new,
  );

  test('parseTranslationServer', () {
    String? parse(String input) => parseTranslationServer(input)?.toString();
    expect(parse(' lt.example.org '), 'https://lt.example.org');
    expect(parse('https://example.org/lt/'), 'https://example.org/lt');
    expect(parse('http://localhost:5000'), 'http://localhost:5000');
    expect(parse('http://lt.example.org'), isNull);
    expect(parse('ftp://lt.example.org'), isNull);
    expect(parse('https://user:pw@lt.example.org'), isNull);
    expect(parse('https://lt.example.org/?a=b'), isNull);
    expect(parse(''), isNull);
  });

  test('offers only the pairs the server lists', () async {
    final states = await engine().availability();
    expect(states, hasLength(6));
    expect(states[nbEo], PairAvailability.ready);
    expect(states[const TranslationPair(la, en)], isNull);
  });

  test('translates, fetching the languages once', () async {
    final lt = engine();
    expect(await lt.translate('Hei alle', nbEo), 'Saluton ĉiuj');
    expect(await lt.translate('Hei', nbEo), 'Saluton ĉiuj');
    expect(requests.map((r) => r.$1), [
      '/lt/languages',
      '/lt/translate',
      '/lt/translate',
    ]);
    expect(requests[1].$2, {
      'q': 'Hei alle',
      'source': 'nb',
      'target': 'eo',
      'format': 'text',
    });
  });

  test('detects our languages, most likely first', () async {
    final guesses = await engine().detect('Hei');
    expect(guesses.map((g) => g.language), [nb, en]);
    expect(guesses.first.confidence, closeTo(0.9, 0.001));
  });

  test("doesn't take the server's 'no idea' answer for English", () async {
    answer = (_, _) => (200, '[{"confidence": 0.0, "language": "en"}]');
    expect(await engine().detect('???'), isEmpty);
  });

  Matcher failsWith(String reason) => throwsA(
    isA<TranslationFailedException>().having((e) => e.reason, 'reason', reason),
  );

  test('passes on the server error', () async {
    answer = (path, body) => path.endsWith('translate')
        ? (429, jsonEncode({'error': 'Slowdown: 5 per 1 minute'}))
        : goodAnswer(path, body);
    await expectLater(
      engine().translate('Hei', nbEo),
      failsWith('Slowdown: 5 per 1 minute'),
    );
  });

  test('explains a wrong or unreachable server', () async {
    answer = (_, _) => (200, '<html>hello</html>');
    await expectLater(
      engine().translate('Hei', nbEo),
      failsWith('not a LibreTranslate server'),
    );
    await server.close(force: true);
    await expectLater(
      engine().translate('Hei', nbEo),
      failsWith('could not reach the server'),
    );
  });

  group('settings', () {
    late LibreTranslateEngine original;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      await SCommSettings.translationServer.setItem('');
      await SCommSettings.translationServerInEncryptedRooms.setItem(false);
      await SCommSettings.translationServerFirst.setItem(false);
      original = Translators.libreTranslate;
      Translators.libreTranslate = LibreTranslateEngine(
        server: () =>
            parseTranslationServer(SCommSettings.translationServer.value),
        createClient: () => MockClient(
          (request) async => request.url.host == 'lt.example.org'
              ? http.Response(jsonEncode(languages), 200)
              : http.Response('nope', 404),
        ),
      );
    });
    tearDown(() => Translators.libreTranslate = original);

    test('encrypted rooms use the server only when allowed', () async {
      bool available() => Translators.isAvailable(
        onDeviceOnly: Translators.onDeviceOnly(
          encrypted: true,
          goSecure: false,
        ),
      );
      expect(Translators.isAvailable(onDeviceOnly: false), isFalse);
      await SCommSettings.translationServer.setItem('https://lt.example.org');
      expect(Translators.isAvailable(onDeviceOnly: false), isTrue);
      expect(
        Translators.onDeviceOnly(encrypted: false, goSecure: false),
        isFalse,
      );
      expect(available(), isFalse);
      await SCommSettings.translationServerInEncryptedRooms.setItem(true);
      expect(available(), isTrue);
    });

    test('Go Secure never uses the server, and never offers it', () async {
      await SCommSettings.translationServer.setItem('https://lt.example.org');
      for (final encrypted in [true, false]) {
        for (final allowed in [true, false]) {
          await SCommSettings.translationServerInEncryptedRooms.setItem(
            allowed,
          );
          final onDeviceOnly = Translators.onDeviceOnly(
            encrypted: encrypted,
            goSecure: true,
          );
          expect(onDeviceOnly, isTrue);
          expect(Translators.isAvailable(onDeviceOnly: onDeviceOnly), isFalse);
          expect(
            Translators.serverSkipped(encrypted: encrypted, goSecure: true),
            isFalse,
            reason: 'allowing it would change nothing',
          );
          expect(
            Translators.serverSkipped(encrypted: encrypted, goSecure: false),
            encrypted && !allowed,
          );
        }
      }
    });

    test('rhysfuller.com unless the user clears it', () async {
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      await AppSettings.store.remove(SCommSettings.translationServer.key);
      expect(
        parseTranslationServer(SCommSettings.translationServer.value),
        Uri.parse('https://rhysfuller.com/translate'),
      );
      await SCommSettings.translationServer.setItem('');
      expect(SCommSettings.translationServer.value, '');
    });

    test('detection never asks the server for on-device-only text', () async {
      var asked = 0;
      Translators.libreTranslate = LibreTranslateEngine(
        server: () => Uri.parse('https://lt.example.org'),
        createClient: () => MockClient((_) async {
          asked++;
          return http.Response('[{"language":"nb","confidence":90}]', 200);
        }),
      );
      expect(
        await Translators.detector(onDeviceOnly: true).detect('Hei'),
        isEmpty,
      );
      expect(asked, 0);
      expect(
        await Translators.detector(onDeviceOnly: false).detect('Hei'),
        hasLength(1),
      );
      expect(asked, 2); // the language list, then the text
    });

    testWidgets('the user picks what translates first', (tester) async {
      await SCommSettings.translationServer.setItem('https://lt.example.org');
      final phone = Translators.android;
      Translators.android = AndroidOsTranslationEngine(isAndroid: true);
      addTearDown(() => Translators.android = phone);
      await tester.pumpWidget(
        const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(body: TranslationSettings()),
        ),
      );
      await tester.pumpAndSettle();
      expect(Translators.service.engines.first, Translators.android);

      await tester.tap(find.text('Translate with'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('The server first, then this phone'));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(Translators.service.engines, [
        Translators.libreTranslate,
        Translators.android,
      ]);
      expect(find.text('The server first, then this phone'), findsOneWidget);
      expect(find.textContaining('Languages on this server'), findsOneWidget);
    });

    testWidgets('saves a working server and refuses others', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          locale: Locale('en'),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Scaffold(body: TranslationSettings()),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> enter(String text) async {
        await tester.tap(find.text('Translation server'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), text);
        await tester.tap(find.text('Ok'));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }

      expect(find.text('Not set'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);

      await enter('wrong.example.org');
      expect(find.textContaining("Can't use this server"), findsOneWidget);
      expect(SCommSettings.translationServer.value, '');
      await tester.pumpAndSettle(const Duration(seconds: 5));

      await enter('lt.example.org');
      expect(find.textContaining('Languages on this server'), findsOneWidget);
      expect(SCommSettings.translationServer.value, 'https://lt.example.org');
      expect(find.text('Use the server in encrypted rooms'), findsOneWidget);
      expect(SCommSettings.translationServerInEncryptedRooms.value, isFalse);
    });
  });
}
