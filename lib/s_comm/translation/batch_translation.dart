// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_service.dart';
import 'package:fluffychat/s_comm/translation/translators.dart';

/// What happened to the messages of one [translateBatch] call.
class BatchTranslationResult {
  int translated = 0;

  /// Skipped, because they already are in the target language.
  int alreadyInTarget = 0;

  /// Skipped, because none of our languages was recognised.
  int undetected = 0;

  /// Why messages failed, with one entry per distinct reason.
  final errors = <TranslationException>[];

  void _addError(TranslationException error) {
    if (!errors.any((e) => e.toString() == error.toString())) {
      errors.add(error);
    }
  }
}

/// Translates several messages ([texts], by event ID) into [target], detecting
/// each one's language, and puts the results in [store] as they arrive.
///
/// Works through them one at a time, as phones translate on one thread anyway.
/// A message hidden by the user while it waits is left out.
Future<BatchTranslationResult> translateBatch({
  required Map<String, String> texts,
  required TranslationLanguage target,
  required TranslationService service,
  required TranslationLanguageDetector detector,
  required TranslationStore store,
  bool onDeviceOnly = false,
}) async {
  final result = BatchTranslationResult();
  texts.keys.forEach(store.setLoading);
  for (final MapEntry(key: eventId, value: text) in texts.entries) {
    if (!store.isLoading(eventId)) continue;
    try {
      final guesses = await detector
          .detect(text)
          .catchError((_) => <LanguageGuess>[]);
      final source = guesses.firstOrNull?.language;
      if (source == null) {
        result.undetected++;
        continue;
      }
      if (source == target) {
        result.alreadyInTarget++;
        continue;
      }
      final translation = await service.translate(
        text,
        TranslationPair(source, target),
        onDeviceOnly: onDeviceOnly,
      );
      if (!store.isLoading(eventId)) continue;
      store.put(eventId, translation);
      result.translated++;
    } on TranslationException catch (e) {
      result._addError(e);
    } finally {
      store.stopLoading(eventId);
    }
  }
  return result;
}
