// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_service.dart';
import 'package:flutter_test/flutter_test.dart';

const nb = TranslationLanguage.norwegian;
const la = TranslationLanguage.latin;
const eo = TranslationLanguage.esperanto;
const de = TranslationLanguage.german;
const en = TranslationLanguage.english;

/// Translates by tagging the text with the engine id and pair.
class FakeEngine implements TranslationEngine {
  FakeEngine(
    this.id,
    this.states, {
    this.keepsTextOnDevice = true,
    this.isSupportedPlatform = true,
    this.failWith,
    this.availabilityThrows = false,
  });

  @override
  final String id;
  final Map<TranslationPair, PairAvailability> states;
  @override
  final bool keepsTextOnDevice;
  @override
  final bool isSupportedPlatform;
  final Object? failWith;
  final bool availabilityThrows;
  final calls = <String>[];
  int checks = 0;

  @override
  Future<Map<TranslationPair, PairAvailability>> availability() async {
    checks++;
    if (availabilityThrows) throw StateError('no service');
    return states;
  }

  @override
  Future<String> translate(String text, TranslationPair pair) async {
    calls.add(text);
    if (failWith != null) throw failWith!;
    return '[$id $pair] $text';
  }
}

void main() {
  group('TranslationLanguage', () {
    test('parses codes and locale tags', () {
      expect(TranslationLanguage.fromCode('nb'), nb);
      expect(TranslationLanguage.fromCode('no-NO'), nb);
      expect(TranslationLanguage.fromCode('en_US'), en);
      expect(TranslationLanguage.fromCode(' DE '), de);
      expect(TranslationLanguage.fromCode('la'), la);
      expect(TranslationLanguage.fromCode('eo'), eo);
    });

    test('rejects other languages, including Nynorsk', () {
      expect(TranslationLanguage.fromCode('nn'), isNull);
      expect(TranslationLanguage.fromCode('fr'), isNull);
      expect(TranslationLanguage.fromCode(''), isNull);
    });
  });

  group('TranslationPair', () {
    test('all has every ordered pair of different languages', () {
      final all = TranslationPair.all;
      expect(all, hasLength(20));
      expect(all.toSet(), hasLength(20));
      expect(all.any((p) => p.source == p.target), isFalse);
    });

    test('equality and reversed', () {
      expect(const TranslationPair(nb, en), const TranslationPair(nb, en));
      expect(
        const TranslationPair(nb, en).reversed,
        const TranslationPair(en, nb),
      );
      expect(const TranslationPair(nb, en).toString(), 'nb->en');
    });
  });

  group('TranslationService', () {
    const nbEn = TranslationPair(nb, en);
    const laEn = TranslationPair(la, en);

    test('uses the first ready engine', () async {
      final a = FakeEngine('a', {nbEn: PairAvailability.ready});
      final b = FakeEngine('b', {nbEn: PairAvailability.ready});
      final result = await TranslationService([a, b]).translate('Hei', nbEn);
      expect(result.text, '[a nb->en] Hei');
      expect(result.engineId, 'a');
      expect(result.original, 'Hei');
      expect(b.calls, isEmpty);
    });

    test('prefers a later ready engine over an earlier one that needs a '
        'download', () async {
      final a = FakeEngine('a', {nbEn: PairAvailability.needsDownload});
      final b = FakeEngine('b', {nbEn: PairAvailability.ready});
      final service = TranslationService([a, b]);
      expect((await service.routes())[nbEn]!.engine.id, 'b');
      expect((await service.translate('Hei', nbEn)).engineId, 'b');
    });

    test('reports a needed download when nothing is ready', () async {
      final a = FakeEngine('a', {nbEn: PairAvailability.needsDownload});
      final service = TranslationService([a]);
      final route = (await service.routes())[nbEn];
      expect(route!.availability, PairAvailability.needsDownload);
      await expectLater(
        service.translate('Hei', nbEn),
        throwsA(
          isA<TranslationNeedsDownloadException>().having(
            (e) => e.engineId,
            'engineId',
            'a',
          ),
        ),
      );
    });

    test('throws unsupported when no engine has the pair', () async {
      final a = FakeEngine('a', {nbEn: PairAvailability.ready});
      final service = TranslationService([a]);
      expect((await service.routes())[laEn], isNull);
      await expectLater(
        service.translate('Salve', laEn),
        throwsA(isA<TranslationUnsupportedException>()),
      );
    });

    test('onDeviceOnly skips engines that send text away', () async {
      final server = FakeEngine('server', {
        laEn: PairAvailability.ready,
      }, keepsTextOnDevice: false);
      final service = TranslationService([server]);
      expect((await service.translate('Salve', laEn)).engineId, 'server');
      await expectLater(
        service.translate('Salve', laEn, onDeviceOnly: true),
        throwsA(isA<TranslationUnsupportedException>()),
      );
      expect(server.calls, ['Salve']);
    });

    test('skips engines for other platforms', () async {
      final a = FakeEngine('a', {
        nbEn: PairAvailability.ready,
      }, isSupportedPlatform: false);
      final b = FakeEngine('b', {nbEn: PairAvailability.ready});
      expect(
        (await TranslationService([a, b]).translate('Hei', nbEn)).engineId,
        'b',
      );
      expect(a.calls, isEmpty);
    });

    test('falls through to the next engine when one fails', () async {
      final a = FakeEngine('a', {
        nbEn: PairAvailability.ready,
      }, failWith: Exception('boom'));
      final b = FakeEngine('b', {nbEn: PairAvailability.ready});
      expect(
        (await TranslationService([a, b]).translate('Hei', nbEn)).engineId,
        'b',
      );
    });

    test('rethrows the last failure, wrapping foreign errors', () async {
      final a = FakeEngine('a', {
        nbEn: PairAvailability.ready,
      }, failWith: Exception('boom'));
      await expectLater(
        TranslationService([a]).translate('Hei', nbEn),
        throwsA(
          isA<TranslationFailedException>()
              .having((e) => e.engineId, 'engineId', 'a')
              .having((e) => e.reason, 'reason', contains('boom')),
        ),
      );
    });

    test('a download beats a failure in what gets reported', () async {
      final a = FakeEngine('a', {
        nbEn: PairAvailability.ready,
      }, failWith: Exception('boom'));
      final b = FakeEngine('b', {nbEn: PairAvailability.needsDownload});
      await expectLater(
        TranslationService([a, b]).translate('Hei', nbEn),
        throwsA(isA<TranslationNeedsDownloadException>()),
      );
    });

    test('an engine whose availability check throws is ignored', () async {
      final a = FakeEngine('a', {
        nbEn: PairAvailability.ready,
      }, availabilityThrows: true);
      final b = FakeEngine('b', {nbEn: PairAvailability.ready});
      expect(
        (await TranslationService([a, b]).translate('Hei', nbEn)).engineId,
        'b',
      );
    });

    test('blank text comes back unchanged without calling engines', () async {
      final a = FakeEngine('a', {nbEn: PairAvailability.ready});
      final result = await TranslationService([a]).translate('  ', nbEn);
      expect(result.text, '  ');
      expect(a.calls, isEmpty);
    });

    test('routes gives the best engine per pair', () async {
      final a = FakeEngine('a', {
        nbEn: PairAvailability.needsDownload,
        laEn: PairAvailability.downloading,
        const TranslationPair(eo, de): PairAvailability.unavailable,
      });
      final broken = FakeEngine('broken', {}, availabilityThrows: true);
      final b = FakeEngine('b', {
        nbEn: PairAvailability.ready,
        laEn: PairAvailability.needsDownload,
      });
      final routes = await TranslationService([a, broken, b]).routes();
      expect(routes.keys, unorderedEquals([nbEn, laEn]));
      expect(routes[nbEn]!.engine.id, 'b');
      expect(routes[nbEn]!.availability, PairAvailability.ready);
      expect(routes[laEn]!.engine.id, 'a');
      expect(routes[laEn]!.availability, PairAvailability.downloading);
    });

    test('reports an engine that could not be reached', () async {
      final a = FakeEngine('a', {nbEn: PairAvailability.ready});
      final b = FakeEngine('b', {}, availabilityThrows: true);
      await expectLater(
        TranslationService([a, b]).translate('Salve', laEn),
        throwsA(
          isA<TranslationFailedException>().having(
            (e) => e.engineId,
            'engineId',
            'b',
          ),
        ),
      );
    });

    test("doesn't ask later engines once one has translated", () async {
      final a = FakeEngine('a', {nbEn: PairAvailability.ready});
      final b = FakeEngine('b', {nbEn: PairAvailability.ready});
      await TranslationService([a, b]).translate('Hei', nbEn);
      expect(b.checks, 0);
    });
  });
}
