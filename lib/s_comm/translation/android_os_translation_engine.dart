// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/services.dart';

/// Android's on-device translation (`TranslationManager`, Android 12+) and
/// language detection (`TextClassifier`, Android 10+).
///
/// The Kotlin side is `android/app/src/main/kotlin/top/ws42/scomm/
/// TranslatorChannel.kt`. Which pairs exist depends on the phone's translation
/// service; many phones have none, in which case [availability] is empty.
class AndroidOsTranslationEngine
    implements TranslationEngine, TranslationLanguageDetector {
  AndroidOsTranslationEngine({
    MethodChannel channel = const MethodChannel(channelName),
    bool? isAndroid,
  }) : _channel = channel,
       _isAndroid = isAndroid ?? PlatformInfos.isAndroid;

  static const channelName = 'top.ws42.scomm/translate';
  static const engineId = 'android-os';

  final MethodChannel _channel;
  final bool _isAndroid;

  @override
  String get id => engineId;

  @override
  bool get keepsTextOnDevice => true;

  @override
  bool get isSupportedPlatform => _isAndroid;

  static List<String> _codesFor(TranslationLanguage language) => [
    language.code,
    ...language.aliases,
  ];

  static final List<String> _allCodes = [
    for (final language in TranslationLanguage.values) ..._codesFor(language),
  ];

  /// Whether the phone has an on-device translation service at all.
  Future<bool> hasService() async {
    if (!_isAndroid) return false;
    return await _channel.invokeMethod<bool>('isAvailable') ?? false;
  }

  /// Opens the OS screen where translation languages are downloaded. Returns
  /// false when the phone has no such screen.
  Future<bool> openDownloadSettings() async {
    if (!_isAndroid) return false;
    return await _channel.invokeMethod<bool>('openSettings') ?? false;
  }

  /// Hands [text] to the phone's translator app (`ACTION_TRANSLATE`). The
  /// translation shows in that app, not in s-comm, and that app may send the
  /// text online. Returns false when no app can take it.
  Future<bool> openInTranslatorApp(String text) async {
    if (!_isAndroid) return false;
    return await _channel.invokeMethod<bool>('openInTranslatorApp', {
          'text': text,
        }) ??
        false;
  }

  @override
  Future<Map<TranslationPair, PairAvailability>> availability() async {
    if (!_isAndroid) return const {};
    final rows =
        await _channel.invokeListMethod<Map>('availability', {
          'codes': _allCodes,
        }) ??
        const [];
    // Several rows can map to one pair (`nb` and `no` both mean Bokmål), so
    // keep the best state.
    final states = <TranslationPair, List<PairAvailability>>{};
    for (final row in rows) {
      final source = TranslationLanguage.fromCode('${row['source']}');
      final target = TranslationLanguage.fromCode('${row['target']}');
      if (source == null || target == null || source == target) continue;
      states
          .putIfAbsent(TranslationPair(source, target), () => [])
          .add(_parseState(row['state']));
    }
    return {
      for (final entry in states.entries)
        entry.key: PairAvailability.best(entry.value),
    };
  }

  static PairAvailability _parseState(Object? state) =>
      PairAvailability.values.asNameMap()[state] ??
      PairAvailability.unavailable;

  @override
  Future<String> translate(String text, TranslationPair pair) async {
    if (!_isAndroid) throw TranslationUnsupportedException(pair);
    try {
      final result = await _channel.invokeMethod<String>('translate', {
        'text': text,
        'sourceCodes': _codesFor(pair.source),
        'targetCodes': _codesFor(pair.target),
      });
      if (result == null) {
        throw TranslationFailedException(pair, id, 'empty result');
      }
      return result;
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'needsDownload' => TranslationNeedsDownloadException(pair, id),
        'unsupported' => TranslationUnsupportedException(pair),
        _ => TranslationFailedException(pair, id, e.message ?? e.code),
      };
    } on MissingPluginException {
      throw TranslationUnsupportedException(pair);
    }
  }

  @override
  Future<List<LanguageGuess>> detect(String text) async {
    if (!_isAndroid || text.trim().isEmpty) return const [];
    final rows =
        await _channel.invokeListMethod<Map>('detectLanguage', {
          'text': text,
        }) ??
        const [];
    final best = <TranslationLanguage, double>{};
    for (final row in rows) {
      final language = TranslationLanguage.fromCode('${row['code']}');
      final confidence = (row['confidence'] as num?)?.toDouble() ?? 0;
      if (language == null) continue;
      if (confidence > (best[language] ?? -1)) best[language] = confidence;
    }
    return [
      for (final entry in best.entries) LanguageGuess(entry.key, entry.value),
    ]..sort((a, b) => b.confidence.compareTo(a.confidence));
  }
}
