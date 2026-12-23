// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/translation/batch_translation.dart';
import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_service.dart';
import 'package:fluffychat/s_comm/translation/translators.dart';
import 'package:flutter_test/flutter_test.dart';

const en = TranslationLanguage.english;

/// Texts look like `nb:Hei`; the prefix is the detected language. German works,
/// Esperanto needs a download, Latin isn't supported.
class _Fake implements TranslationEngine, TranslationLanguageDetector {
  Future<void> Function(String text)? beforeTranslate;
  final translated = <String>[];

  @override
  String get id => 'fake';
  @override
  bool get keepsTextOnDevice => true;
  @override
  bool get isSupportedPlatform => true;

  @override
  Future<Map<TranslationPair, PairAvailability>> availability() async => {
    const TranslationPair(TranslationLanguage.norwegian, en):
        PairAvailability.ready,
    const TranslationPair(TranslationLanguage.german, en):
        PairAvailability.ready,
    const TranslationPair(TranslationLanguage.esperanto, en):
        PairAvailability.needsDownload,
  };

  @override
  Future<String> translate(String text, TranslationPair pair) async {
    translated.add(text);
    await beforeTranslate?.call(text);
    return 'EN $text';
  }

  @override
  Future<List<LanguageGuess>> detect(String text) async {
    if (text.startsWith('!')) throw StateError('detector broke');
    final language = TranslationLanguage.fromCode(text.split(':').first);
    return [if (language != null) LanguageGuess(language, 1)];
  }
}

void main() {
  final store = TranslationStore.instance;
  late _Fake fake;
  var ids = <String>[];

  setUp(() => fake = _Fake());
  tearDown(() => ids.forEach(store.remove));

  Future<BatchTranslationResult> run(Map<String, String> texts) {
    ids = texts.keys.toList();
    return translateBatch(
      texts: texts,
      target: en,
      service: TranslationService([fake]),
      detector: fake,
      store: store,
    );
  }

  test('translates each message from its own language', () async {
    final result = await run({'a': 'nb:Hei', 'b': 'de:Hallo'});
    expect(result.translated, 2);
    expect(result.errors, isEmpty);
    expect(store.translationOf('a')!.text, 'EN nb:Hei');
    expect(store.translationOf('b')!.pair.source, TranslationLanguage.german);
  });

  test('skips and reports the rest without stopping', () async {
    final result = await run({
      'same': 'en:Hello',
      'unknown': 'fr:Salut',
      'broken': '!',
      'eo1': 'eo:Saluton',
      'eo2': 'eo:Dankon',
      'la': 'la:Salve',
      'ok': 'nb:Hei',
    });
    expect(result.translated, 1);
    expect(result.alreadyInTarget, 1);
    expect(result.undetected, 2);
    // The two Esperanto messages share one reason.
    expect(result.errors, hasLength(2));
    expect(result.errors.first, isA<TranslationNeedsDownloadException>());
    expect(result.errors.last, isA<TranslationUnsupportedException>());
    expect(store.translationOf('ok'), isNotNull);
    expect(ids.where(store.isLoading), isEmpty);
  });

  test('closing messages while they load leaves them out', () async {
    final started = Completer<void>();
    final gate = Completer<void>();
    fake.beforeTranslate = (_) {
      if (!started.isCompleted) started.complete();
      return gate.future;
    };
    final running = run({'a': 'nb:A', 'b': 'nb:B', 'c': 'nb:C'});
    expect(ids.every(store.isLoading), isTrue);
    await started.future;
    store.remove('a'); // being translated
    store.remove('b'); // still waiting
    gate.complete();
    final result = await running;
    expect(result.translated, 1);
    expect(store.translationOf('a'), isNull);
    expect(store.translationOf('b'), isNull);
    expect(store.translationOf('c'), isNotNull);
    expect(fake.translated, ['nb:A', 'nb:C']);
  });

  test('a failed retry keeps the earlier translation', () async {
    await run({'a': 'nb:Hei'});
    fake.beforeTranslate = (_) => throw StateError('boom');
    final result = await run({'a': 'nb:Hei'});
    expect(result.errors.single, isA<TranslationFailedException>());
    expect(store.translationOf('a')!.text, 'EN nb:Hei');
    expect(store.isLoading('a'), isFalse);
  });
}
