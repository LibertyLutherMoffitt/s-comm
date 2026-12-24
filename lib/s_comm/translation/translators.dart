// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/translation/android_os_translation_engine.dart';
import 'package:fluffychat/s_comm/translation/device_translation_session_store.dart';
import 'package:fluffychat/s_comm/translation/libre_translate_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_server_account.dart';
import 'package:fluffychat/s_comm/translation/translation_service.dart';
import 'package:fluffychat/utils/custom_http_client.dart';
import 'package:flutter/foundation.dart';

/// The app's translation engines and settings, in one place.
abstract class Translators {
  static AndroidOsTranslationEngine _android = AndroidOsTranslationEngine();
  static AndroidOsTranslationEngine get android => _android;

  /// Swaps in another Android engine, e.g. one that pretends to be on Android
  /// with a fake channel.
  @visibleForTesting
  static set android(AndroidOsTranslationEngine engine) => _android = engine;

  /// The user's sign-in at the translation server, if it wants one.
  static TranslationServerAccount get account => _account;
  static TranslationServerAccount _account = TranslationServerAccount(
    store: const DeviceTranslationSessionStore(),
    createClient: CustomHttpClient.createHTTPClient,
  );

  @visibleForTesting
  static set account(TranslationServerAccount account) => _account = account;

  static LibreTranslateEngine _libreTranslate = LibreTranslateEngine(
    server: () => parseTranslationServer(SCommSettings.translationServer.value),
    createClient: CustomHttpClient.createHTTPClient,
    account: _account,
  );
  static LibreTranslateEngine get libreTranslate => _libreTranslate;

  @visibleForTesting
  static set libreTranslate(LibreTranslateEngine engine) =>
      _libreTranslate = engine;

  /// Whether the user wants the server asked before the phone.
  static bool get serverFirst => SCommSettings.translationServerFirst.value;

  /// Engines in the order the user prefers; the other one is the fallback.
  static TranslationService get service => TranslationService(
    serverFirst ? [_libreTranslate, _android] : [_android, _libreTranslate],
  );

  /// Whether there is a server that text from a room isn't sent to, but would
  /// be if the user allowed it in encrypted rooms.
  static bool serverSkipped({
    required bool encrypted,
    required bool goSecure,
  }) =>
      !goSecure &&
      onDeviceOnly(encrypted: encrypted, goSecure: goSecure) &&
      _libreTranslate.isSupportedPlatform;

  /// Whether text from a room has to stay on this device. It always does while
  /// it may be meant for a Go Secure bubble ([goSecure]), and in encrypted
  /// rooms unless the user allowed the server there.
  static bool onDeviceOnly({required bool encrypted, required bool goSecure}) =>
      goSecure ||
      encrypted && !SCommSettings.translationServerInEncryptedRooms.value;

  /// Detects languages on the phone, and asks the server only when the phone
  /// has no answer and text may leave the device.
  static TranslationLanguageDetector detector({required bool onDeviceOnly}) =>
      _FirstAnswerDetector([
        _android,
        if (!onDeviceOnly && _libreTranslate.isSupportedPlatform)
          _libreTranslate,
      ]);

  /// Whether any engine can be used, i.e. whether to show the translate
  /// buttons at all.
  static bool isAvailable({required bool onDeviceOnly}) =>
      service.hasEngine(onDeviceOnly: onDeviceOnly);

  /// The language to translate into unless the user picks another.
  static TranslationLanguage get defaultTarget =>
      TranslationLanguage.fromCode(
        SCommSettings.translationTargetLanguage.value,
      ) ??
      TranslationLanguage.english;

  static Future<void> setDefaultTarget(TranslationLanguage language) =>
      SCommSettings.translationTargetLanguage.setItem(language.code);
}

class _FirstAnswerDetector implements TranslationLanguageDetector {
  const _FirstAnswerDetector(this.detectors);

  final List<TranslationLanguageDetector> detectors;

  @override
  Future<List<LanguageGuess>> detect(String text) async {
    for (final detector in detectors) {
      final guesses = await detector
          .detect(text)
          .catchError((_) => <LanguageGuess>[]);
      if (guesses.isNotEmpty) return guesses;
    }
    return const [];
  }
}

/// Translations of received messages, shown under the message until hidden.
/// Kept in memory only: nothing is stored or sent.
class TranslationStore extends ChangeNotifier {
  TranslationStore._();

  static final instance = TranslationStore._();

  final _translations = <String, Translation>{};
  final _loading = <String>{};

  Translation? translationOf(String eventId) => _translations[eventId];

  bool isLoading(String eventId) => _loading.contains(eventId);

  void setLoading(String eventId) {
    _loading.add(eventId);
    notifyListeners();
  }

  void put(String eventId, Translation translation) {
    _loading.remove(eventId);
    _translations[eventId] = translation;
    notifyListeners();
  }

  /// Stops showing the message as loading, keeping any earlier translation.
  void stopLoading(String eventId) {
    if (_loading.remove(eventId)) notifyListeners();
  }

  /// Hides the translation (or stops showing it as loading).
  void remove(String eventId) {
    final changed =
        _loading.remove(eventId) | (_translations.remove(eventId) != null);
    if (changed) notifyListeners();
  }
}
