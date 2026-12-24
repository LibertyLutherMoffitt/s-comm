// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/translation/android_os_translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const nb = TranslationLanguage.norwegian;
const la = TranslationLanguage.latin;
const en = TranslationLanguage.english;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(AndroidOsTranslationEngine.channelName);
  final calls = <MethodCall>[];

  void answer(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) {
          calls.add(call);
          return handler(call);
        });
  }

  setUp(calls.clear);
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  final engine = AndroidOsTranslationEngine(isAndroid: true);

  test('availability merges nb and no, keeping the best state', () async {
    answer(
      (_) async => [
        {'source': 'no', 'target': 'en', 'state': 'needsDownload'},
        {'source': 'nb', 'target': 'en', 'state': 'ready'},
        {'source': 'en', 'target': 'nb', 'state': 'downloading'},
        {'source': 'nn', 'target': 'en', 'state': 'ready'},
        {'source': 'la', 'target': 'en', 'state': 'somethingNew'},
      ],
    );
    final states = await engine.availability();
    expect(states, {
      const TranslationPair(nb, en): PairAvailability.ready,
      const TranslationPair(en, nb): PairAvailability.downloading,
      const TranslationPair(la, en): PairAvailability.unavailable,
    });
    expect(calls.single.arguments['codes'], contains('no'));
    expect(calls.single.arguments['codes'], isNot(contains('nn')));
  });

  test('translate sends every code for each language', () async {
    answer((call) async => 'Hello');
    final text = await engine.translate('Hei', const TranslationPair(nb, en));
    expect(text, 'Hello');
    expect(calls.single.method, 'translate');
    expect(calls.single.arguments, {
      'text': 'Hei',
      'sourceCodes': ['nb', 'no'],
      'targetCodes': ['en'],
    });
  });

  test('translate maps platform errors to translation exceptions', () async {
    const pair = TranslationPair(la, en);
    for (final (code, matcher) in [
      ('needsDownload', isA<TranslationNeedsDownloadException>()),
      ('unsupported', isA<TranslationUnsupportedException>()),
      ('failed', isA<TranslationFailedException>()),
    ]) {
      answer((_) async => throw PlatformException(code: code, message: 'x'));
      await expectLater(engine.translate('Salve', pair), throwsA(matcher));
    }
  });

  test('a missing Kotlin side counts as unsupported', () async {
    await expectLater(
      engine.translate('Hei', const TranslationPair(nb, en)),
      throwsA(isA<TranslationUnsupportedException>()),
    );
  });

  test('detect keeps our languages, best first', () async {
    answer(
      (_) async => [
        {'code': 'da', 'confidence': 0.5},
        {'code': 'no', 'confidence': 0.2},
        {'code': 'nb', 'confidence': 0.3},
        {'code': 'en', 'confidence': 0.4},
      ],
    );
    final guesses = await engine.detect('Hei på deg');
    expect(guesses.map((g) => g.language), [en, nb]);
    expect(guesses.last.confidence, 0.3);
  });

  test('off Android it does nothing', () async {
    final offAndroid = AndroidOsTranslationEngine(isAndroid: false);
    answer((_) async => fail('should not call the channel'));
    expect(offAndroid.isSupportedPlatform, isFalse);
    expect(await offAndroid.availability(), isEmpty);
    expect(await offAndroid.hasService(), isFalse);
    expect(await offAndroid.detect('Hei'), isEmpty);
    await expectLater(
      offAndroid.translate('Hei', const TranslationPair(nb, en)),
      throwsA(isA<TranslationUnsupportedException>()),
    );
    expect(calls, isEmpty);
  });
}
