// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_server_account.dart';

/// Whether an engine can translate a pair right now.
enum PairAvailability {
  /// Can translate straight away.
  ready,

  /// The engine supports the pair, but language data must be downloaded first
  /// (for example in Android's on-device translation settings).
  needsDownload,

  /// The language data is downloading.
  downloading,

  /// The engine can't translate this pair.
  unavailable;

  /// Whether the engine supports the pair at all, possibly after a download.
  bool get isSupported => this != unavailable;

  /// The most useful of [states]: ready, then downloading, then needs download.
  static PairAvailability best(Iterable<PairAvailability> states) {
    for (final state in const [ready, downloading, needsDownload]) {
      if (states.contains(state)) return state;
    }
    return unavailable;
  }
}

/// Something that turns text in one language into text in another and hands
/// the result back to s-comm.
///
/// Implementations: Android's on-device `TranslationManager` first; later a
/// self-hosted LibreTranslate or an LLM for desktop and web.
///
/// Fallbacks that send text to another app (Android's `ACTION_TRANSLATE`)
/// return nothing to s-comm, so they are not engines; the UI offers them
/// separately when no engine supports a pair.
abstract class TranslationEngine {
  /// Stable identifier, e.g. `android-os`.
  String get id;

  /// Whether text never leaves this device. Engines that send text to a server
  /// must return false, so encrypted rooms can avoid them.
  bool get keepsTextOnDevice;

  /// Whether the engine works on this platform and device at all. Cheap to
  /// call; checks like "does this phone have a translation service" belong in
  /// [availability].
  bool get isSupportedPlatform;

  /// The current state of each pair this engine knows about. Pairs missing from
  /// the map are [PairAvailability.unavailable].
  Future<Map<TranslationPair, PairAvailability>> availability();

  /// Translates plain [text] along [pair].
  ///
  /// Throws a [TranslationException] when it can't, for example
  /// [TranslationNeedsDownloadException] when language data is missing.
  Future<String> translate(String text, TranslationPair pair);
}

/// Guesses which language a text is in.
abstract class TranslationLanguageDetector {
  /// Likely languages for [text], most likely first, with confidence scores
  /// from 0 to 1. Only our [TranslationLanguage]s are included; the list is
  /// empty when none of them is a plausible guess.
  Future<List<LanguageGuess>> detect(String text);
}

class LanguageGuess {
  const LanguageGuess(this.language, this.confidence);

  final TranslationLanguage language;
  final double confidence;

  @override
  String toString() => '${language.code} $confidence';
}

/// Base class for errors from translation engines.
sealed class TranslationException implements Exception {
  const TranslationException(this.pair);

  final TranslationPair pair;
}

/// No usable engine supports the pair. The UI may offer the
/// send-to-another-app fallback instead.
class TranslationUnsupportedException extends TranslationException {
  const TranslationUnsupportedException(super.pair);

  @override
  String toString() => 'TranslationUnsupportedException: $pair';
}

/// The engine supports the pair, but its language data isn't on the device
/// yet. The UI can send the user to download it.
class TranslationNeedsDownloadException extends TranslationException {
  const TranslationNeedsDownloadException(
    super.pair,
    this.engineId, {
    this.otherFailure,
  });

  final String engineId;

  /// Why another engine, which had no need of a download, didn't work either.
  final TranslationFailedException? otherFailure;

  @override
  String toString() =>
      'TranslationNeedsDownloadException: $pair needs a download ($engineId)';
}

/// Thrown by an engine whose server wants the user to sign in (again).
class TranslationSignInRequired implements Exception {
  const TranslationSignInRequired(this.server, this.info);

  final Uri server;
  final TranslationSignInInfo info;

  @override
  String toString() => 'sign in to ${server.host}';
}

/// The engine's server wants the user to sign in first.
class TranslationNeedsSignInException extends TranslationException {
  const TranslationNeedsSignInException(super.pair, this.engineId, this.signIn);

  final String engineId;
  final TranslationSignInRequired signIn;

  @override
  String toString() =>
      'TranslationNeedsSignInException: $pair via $engineId: $signIn';
}

/// The engine tried and failed.
class TranslationFailedException extends TranslationException {
  const TranslationFailedException(super.pair, this.engineId, this.reason);

  final String engineId;
  final String reason;

  @override
  String toString() =>
      'TranslationFailedException: $pair via $engineId: $reason';
}
