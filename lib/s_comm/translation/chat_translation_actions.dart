// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:async/async.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/s_comm/go_secure/chat_actions.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/s_comm_settings_page.dart';
import 'package:fluffychat/s_comm/translation/batch_translation.dart';
import 'package:fluffychat/s_comm/translation/message_translation.dart';
import 'package:fluffychat/s_comm/translation/translate_dialog.dart';
import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_service.dart';
import 'package:fluffychat/s_comm/translation/translation_sign_in.dart';
import 'package:fluffychat/s_comm/translation/translators.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Result;

const _translatableTypes = {
  MessageTypes.Text,
  MessageTypes.Notice,
  MessageTypes.Emote,
};

/// s-comm's translate actions on the chat screen, kept out of chat.dart so
/// upstream merges stay easy.
extension ChatTranslationActions on ChatController {
  /// Whether the text may be meant for a Go Secure bubble only.
  bool get _goSecure => goSecureKeepsDraft(
    room,
    thread: activeThreadId,
    editEvent: editEvent,
    timeline: timeline,
  );

  bool get _onDeviceOnly =>
      Translators.onDeviceOnly(encrypted: room.encrypted, goSecure: _goSecure);

  /// The selected messages that have text to translate. Images, files and so
  /// on in the selection are ignored, and so are Go Secure messages: their
  /// text is only shown while it's revealed, and has to go when it burns.
  List<Event> get _translatableSelection => selectedEvents
      .where(
        (event) =>
            event.type == EventTypes.Message &&
            !event.redacted &&
            _translatableTypes.contains(event.messageType) &&
            !GoSecure.isSignal(event) &&
            !(timeline != null &&
                GoSecure.isSignal(event.getDisplayEvent(timeline!))),
      )
      .toList();

  /// Whether to show the Translate button for the selected messages. It
  /// shows also when nothing here can translate, and then says why, so
  /// that it can be found (on desktop and web there is no translator on the
  /// device, and encrypted chats don't use the server unless allowed).
  bool get canTranslateSelectedEvents => _translatableSelection.isNotEmpty;

  /// Whether the right-click menu offers Translate for [event].
  bool canTranslateEvent(Event event) =>
      event.type == EventTypes.Message &&
      !event.redacted &&
      _translatableTypes.contains(event.messageType) &&
      !GoSecure.isSignal(event) &&
      !(timeline != null &&
          GoSecure.isSignal(event.getDisplayEvent(timeline!)));

  /// Translate in the right-click menu.
  Future<void> translateEventAction(Event event) async {
    final text = translatableText(event.getDisplayEvent(timeline!));
    if (text == null || !await _readyOrExplain()) return;
    await _translateMessage(event.eventId, text);
  }

  /// Whether something can translate here. If not, says why and offers the
  /// way out: allowing the server in encrypted chats, or Settings.
  Future<bool> _readyOrExplain() async {
    if (Translators.isAvailable(onDeviceOnly: _onDeviceOnly)) return true;
    if (_serverSkipped) {
      return await _allowServer() &&
          Translators.isAvailable(onDeviceOnly: _onDeviceOnly);
    }
    final ok = await showOkCancelAlertDialog(
      context: context,
      title: 'Nothing here can translate',
      message: _goSecure
          ? 'Go Secure text is only translated on the device, and this one '
                'has no translator of its own.'
          : kIsWeb
          ? 's-comm on the web has no translator of its own, and no '
                'translation server is set. You can add one in Settings > '
                's-comm > Translation.'
          : 'This device has no translator of its own, and no translation '
                'server is set. You can add one in Settings > s-comm > '
                'Translation.',
      okLabel: 'Open settings',
      cancelLabel: L10n.of(context).cancel,
    );
    if (ok == OkCancelResult.ok && mounted && !_goSecure) {
      context.go(SCommSettingsPage.route);
    }
    return false;
  }

  /// Whether to show the translate button next to the draft.
  bool get canTranslateDraft =>
      Translators.isAvailable(onDeviceOnly: _onDeviceOnly) &&
      sendController.text.trim().isNotEmpty;

  Future<void> translateSelectedEventsAction() async {
    if (!await _readyOrExplain()) return;
    final texts = {
      for (final event in _translatableSelection)
        event.eventId: ?translatableText(event.getDisplayEvent(timeline!)),
    };
    clearSelectedEvents();
    if (texts.length == 1) {
      await _translateMessage(texts.keys.single, texts.values.single);
    } else if (texts.isNotEmpty) {
      await _translateMessages(texts);
    }
  }

  /// Several messages: asks only for the target, and detects each source.
  Future<void> _translateMessages(Map<String, String> texts) async {
    final target = await showTranslateIntoDialog(
      context,
      count: texts.length,
      initial: Translators.defaultTarget,
    );
    if (target == null || !mounted) return;

    final result = await translateBatch(
      texts: texts,
      target: target,
      service: Translators.service,
      detector: Translators.detector(onDeviceOnly: _onDeviceOnly),
      store: TranslationStore.instance,
      onDeviceOnly: _onDeviceOnly,
    );
    if (!mounted) return;

    final l10n = L10n.of(context);
    final problems = [
      for (final error in result.errors) _errorText(l10n, error),
      if (result.undetected > 0)
        l10n.translationLanguageNotRecognized(result.undetected),
      if (result.translated == 0 && result.alreadyInTarget > 0)
        l10n.translationAlreadyInLanguage(
          result.alreadyInTarget,
          target.localizedName(l10n),
        ),
    ];
    if (problems.isEmpty) return;
    _showTranslationMessage(problems.join('\n'), errors: result.errors);
  }

  Future<void> _translateMessage(String eventId, String text) async {
    final pair = await _askPair(text);
    if (pair == null || !mounted) return;

    final store = TranslationStore.instance;
    store.setLoading(eventId);
    try {
      final translation = await Translators.service.translate(
        text,
        pair,
        onDeviceOnly: _onDeviceOnly,
      );
      // Unless the user closed it while it was loading.
      if (store.isLoading(eventId)) store.put(eventId, translation);
    } on TranslationException catch (e) {
      store.stopLoading(eventId);
      if (!mounted) return;
      if (e is TranslationUnsupportedException &&
          Translators.android.isSupportedPlatform) {
        await _offerTranslatorApp(text, pair);
      } else {
        _showTranslationError(e);
      }
    }
  }

  Future<void> translateDraftAction() async {
    final original = sendController.text;
    if (original.trim().isEmpty) return;
    final l10n = L10n.of(context);

    final pair = await _askPair(original, title: l10n.translateDraft);
    if (pair == null || !mounted) return;

    // Captured, so that the loading dialog doesn't show the raw error.
    final loading = await showFutureLoadingDialog(
      context: context,
      future: () => Result.capture(
        Translators.service.translate(
          original,
          pair,
          onDeviceOnly: _onDeviceOnly,
        ),
      ),
    );
    final result = loading.asValue?.value;
    if (!mounted || result == null) return;
    final error = result.asError?.error;
    if (error != null) {
      _showTranslationError(error);
      return;
    }
    final translated = result.asValue!.value.text;
    // Don't overwrite anything typed while translating.
    if (sendController.text != original) return;
    sendController.text = translated;
    onInputBarChanged(translated);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          l10n.draftTranslatedInto(pair.target.localizedName(l10n)),
        ),
        action: SnackBarAction(
          label: l10n.undo,
          onPressed: () {
            if (!mounted || sendController.text != translated) return;
            sendController.text = original;
            onInputBarChanged(original);
          },
        ),
      ),
    );
  }

  Future<TranslationSetup> _loadSetup() async {
    Object? serverError;
    final routes = await Translators.service.routes(
      onDeviceOnly: _onDeviceOnly,
      onError: (error) => serverError = error,
    );
    return (
      routes: routes,
      serverError: serverError,
      serverSkipped: _serverSkipped,
    );
  }

  bool get _serverSkipped =>
      Translators.serverSkipped(encrypted: room.encrypted, goSecure: _goSecure);

  /// Asks whether the server may be used in encrypted rooms from now on.
  Future<bool> _allowServer() async {
    final l10n = L10n.of(context);
    final ok = await showOkCancelAlertDialog(
      context: context,
      title: l10n.translationServerInEncryptedRooms,
      message: l10n.translationServerInEncryptedRoomsBody,
      okLabel: l10n.ok,
      cancelLabel: l10n.cancel,
    );
    if (ok != OkCancelResult.ok) return false;
    await SCommSettings.translationServerInEncryptedRooms.setItem(true);
    return true;
  }

  /// Detects the language, then asks for the pair.
  Future<TranslationPair?> _askPair(String text, {String? title}) async {
    final setup = await showFutureLoadingDialog(
      context: context,
      future: () async => (
        await Translators.detector(onDeviceOnly: _onDeviceOnly).detect(text),
        await _loadSetup(),
      ),
    );
    if (!mounted) return null;
    final (guesses, loaded) =
        setup.asValue?.value ??
        (
          const <LanguageGuess>[],
          (
            routes: const <TranslationPair, TranslationRoute>{},
            serverError: null,
            serverSkipped: _serverSkipped,
          ),
        );
    return showTranslateDialog(
      context,
      title: title,
      initial: initialTranslationPair(
        detected: guesses.firstOrNull?.language,
        target: Translators.defaultTarget,
      ),
      setup: loaded,
      reload: _loadSetup,
      onSignIn: (signIn) =>
          showTranslationSignIn(context, signIn.server, signIn.info),
      onAllowServer: _allowServer,
    );
  }

  /// No engine has the pair: offer the phone's translator app, warning first
  /// for encrypted rooms because that app may go online.
  Future<void> _offerTranslatorApp(String text, TranslationPair pair) async {
    final l10n = L10n.of(context);
    final ok = await showOkCancelAlertDialog(
      context: context,
      title: l10n.translationUnsupported(
        pair.source.localizedName(l10n),
        pair.target.localizedName(l10n),
      ),
      message: room.encrypted ? l10n.translationHandoffEncryptedWarning : null,
      okLabel: l10n.openInTranslatorApp,
      cancelLabel: l10n.cancel,
    );
    if (ok != OkCancelResult.ok || !mounted) return;
    final opened = await Translators.android.openInTranslatorApp(text);
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.noTranslatorApp)));
    }
  }

  String _errorText(L10n l10n, Object error) => switch (error) {
    TranslationNeedsDownloadException(:final pair, :final otherFailure) => [
      l10n.translationNeedsDownload(
        pair.source.localizedName(l10n),
        pair.target.localizedName(l10n),
      ),
      if (otherFailure != null)
        l10n.translationServerUnusable(otherFailure.reason),
    ].join('\n'),
    TranslationUnsupportedException(:final pair) => l10n.translationUnsupported(
      pair.source.localizedName(l10n),
      pair.target.localizedName(l10n),
    ),
    TranslationNeedsSignInException(:final signIn) => l10n.translationSignInTo(
      signIn.server.host,
    ),
    TranslationFailedException(:final reason) => l10n.translationFailed(reason),
    _ => l10n.translationFailed(error.toString()),
  };

  void _showTranslationError(Object error) => _showTranslationMessage(
    _errorText(L10n.of(context), error),
    errors: [error],
  );

  /// Shows [message], with a button for the first of [errors] that the user can
  /// do something about.
  void _showTranslationMessage(String message, {required List<Object> errors}) {
    final l10n = L10n.of(context);
    final signIn = errors
        .whereType<TranslationNeedsSignInException>()
        .firstOrNull
        ?.signIn;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: signIn != null
            ? SnackBarAction(
                label: l10n.signIn,
                onPressed: () {
                  if (!mounted) return;
                  showTranslationSignIn(context, signIn.server, signIn.info);
                },
              )
            : _serverSkipped &&
                  errors.any(
                    (e) =>
                        e is TranslationNeedsDownloadException ||
                        e is TranslationUnsupportedException,
                  )
            ? SnackBarAction(
                label: l10n.translationServerInEncryptedRooms,
                onPressed: () {
                  if (mounted) _allowServer();
                },
              )
            : errors.any((e) => e is TranslationNeedsDownloadException)
            ? SnackBarAction(
                label: l10n.openTranslationSettings,
                onPressed: Translators.android.openDownloadSettings,
              )
            : null,
      ),
    );
  }
}
