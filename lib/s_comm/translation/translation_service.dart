// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';

/// A finished translation.
class Translation {
  const Translation({
    required this.original,
    required this.text,
    required this.pair,
    required this.engineId,
  });

  final String original;
  final String text;
  final TranslationPair pair;
  final String engineId;
}

/// The engine chosen for a pair, and the state of the pair in that engine.
class TranslationRoute {
  const TranslationRoute(this.engine, this.availability);

  final TranslationEngine engine;
  final PairAvailability availability;
}

/// Chooses an engine for each translation from a list, in order of preference.
///
/// Pass `onDeviceOnly: true` for text from encrypted rooms: engines that send
/// text off the device are then skipped.
class TranslationService {
  TranslationService(List<TranslationEngine> engines)
    : engines = List.unmodifiable(engines);

  /// All engines, most preferred first, including ones this platform can't use.
  final List<TranslationEngine> engines;

  List<TranslationEngine> _usable({required bool onDeviceOnly}) => [
    for (final engine in engines)
      if (engine.isSupportedPlatform &&
          (!onDeviceOnly || engine.keepsTextOnDevice))
        engine,
  ];

  /// Whether there is any engine to ask, whatever pairs it turns out to have.
  bool hasEngine({bool onDeviceOnly = false}) =>
      _usable(onDeviceOnly: onDeviceOnly).isNotEmpty;

  /// The engine for every pair that can be translated: the first that is
  /// ready, otherwise the first that supports it after a download. An engine
  /// whose check fails counts as having nothing, and is told to [onError].
  Future<Map<TranslationPair, TranslationRoute>> routes({
    bool onDeviceOnly = false,
    void Function(Object error)? onError,
  }) async {
    final routes = <TranslationPair, TranslationRoute>{};
    for (final engine in _usable(onDeviceOnly: onDeviceOnly)) {
      final states = await engine.availability().catchError((Object error) {
        onError?.call(error);
        return <TranslationPair, PairAvailability>{};
      });
      for (final MapEntry(key: pair, value: state) in states.entries) {
        if (!state.isSupported) continue;
        final chosen = routes[pair]?.availability;
        if (chosen == null ||
            (state == PairAvailability.ready &&
                chosen != PairAvailability.ready)) {
          routes[pair] = TranslationRoute(engine, state);
        }
      }
    }
    return routes;
  }

  /// Translates [text] along [pair].
  ///
  /// Tries each ready engine in order of preference, moving on when one fails.
  /// When nothing succeeds it throws, in this order of preference:
  /// [TranslationNeedsSignInException] if a server wants a sign-in;
  /// [TranslationNeedsDownloadException] if any engine supports the pair once
  /// its language data is downloaded; otherwise the last engine's
  /// [TranslationFailedException]; otherwise
  /// [TranslationUnsupportedException].
  Future<Translation> translate(
    String text,
    TranslationPair pair, {
    bool onDeviceOnly = false,
  }) async {
    if (text.trim().isEmpty) {
      return Translation(original: text, text: text, pair: pair, engineId: '');
    }
    TranslationEngine? waiting;
    TranslationException? lastError;
    TranslationNeedsSignInException? signIn;
    // One engine at a time, so a slow server isn't asked when the phone can do
    // it.
    for (final engine in _usable(onDeviceOnly: onDeviceOnly)) {
      final Map<TranslationPair, PairAvailability> states;
      try {
        states = await engine.availability();
      } on TranslationSignInRequired catch (e) {
        signIn = TranslationNeedsSignInException(pair, engine.id, e);
        continue;
      } catch (e) {
        lastError = TranslationFailedException(pair, engine.id, e.toString());
        continue;
      }
      final state = states[pair] ?? PairAvailability.unavailable;
      if (!state.isSupported) continue;
      if (state != PairAvailability.ready) {
        waiting ??= engine;
        continue;
      }
      try {
        final translated = await engine.translate(text, pair);
        return Translation(
          original: text,
          text: translated,
          pair: pair,
          engineId: engine.id,
        );
      } on TranslationNeedsDownloadException catch (e) {
        waiting ??= engine;
        lastError = e;
      } on TranslationNeedsSignInException catch (e) {
        signIn = e;
      } on TranslationException catch (e) {
        lastError = e;
      } catch (e) {
        lastError = TranslationFailedException(pair, engine.id, e.toString());
      }
    }
    // First what the user can fix, the quickest first, then failures.
    if (signIn != null) throw signIn;
    if (waiting != null) {
      throw TranslationNeedsDownloadException(
        pair,
        waiting.id,
        otherFailure: lastError is TranslationFailedException
            ? lastError
            : null,
      );
    }
    throw lastError ?? TranslationUnsupportedException(pair);
  }
}
