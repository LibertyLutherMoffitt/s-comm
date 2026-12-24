// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/translation/libre_translate_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_service.dart';
import 'package:fluffychat/s_comm/translation/translators.dart';
import 'package:material_ui/material_ui.dart';

extension TranslationLanguageName on TranslationLanguage {
  String localizedName(L10n l10n) => switch (this) {
    TranslationLanguage.norwegian => l10n.languageNorwegianBokmal,
    TranslationLanguage.latin => l10n.languageLatin,
    TranslationLanguage.esperanto => l10n.languageEsperanto,
    TranslationLanguage.german => l10n.languageGerman,
    TranslationLanguage.english => l10n.languageEnglish,
  };
}

/// The starting From/Into choice: the detected language (if any) into the
/// default target. When they clash, the other side gives way.
TranslationPair initialTranslationPair({
  required TranslationLanguage? detected,
  required TranslationLanguage target,
}) {
  TranslationLanguage otherThan(TranslationLanguage language) =>
      ([...TranslationLanguage.values]..remove(language)).first;

  final source = detected ?? otherThan(target);
  // If the text is already in the default target, translate it out of it.
  return TranslationPair(source, source != target ? target : otherThan(source));
}

/// Asks which pair to translate along. Returns null when cancelled.
///
/// For pairs that aren't ready, the dialog offers what would help: a download on
/// the phone, [onSignIn] at the server, or [onAllowServer] in this encrypted
/// room. The last two return whether it was done. [reload] checks again after
/// that, and when the user comes back to the app.
Future<TranslationPair?> showTranslateDialog(
  BuildContext context, {
  required TranslationPair initial,
  required TranslationSetup setup,
  Future<TranslationSetup> Function()? reload,
  Future<bool> Function(TranslationSignInRequired)? onSignIn,
  Future<bool> Function()? onAllowServer,
  String? title,
}) => showDialog<TranslationPair>(
  context: context,
  useRootNavigator: false,
  builder: (context) => _TranslateDialog(
    initial: initial,
    setup: setup,
    reload: reload,
    onSignIn: onSignIn,
    onAllowServer: onAllowServer,
    title: title,
  ),
);

/// What can be translated, what's wrong with the server, if anything, and
/// whether it was left out because the room is encrypted.
typedef TranslationSetup = ({
  Map<TranslationPair, TranslationRoute> routes,
  Object? serverError,
  bool serverSkipped,
});

class _TranslateDialog extends StatefulWidget {
  const _TranslateDialog({
    required this.initial,
    required this.setup,
    this.reload,
    this.onSignIn,
    this.onAllowServer,
    this.title,
  });

  final TranslationPair initial;
  final TranslationSetup setup;
  final Future<TranslationSetup> Function()? reload;
  final Future<bool> Function(TranslationSignInRequired)? onSignIn;
  final Future<bool> Function()? onAllowServer;
  final String? title;

  @override
  State<_TranslateDialog> createState() => _TranslateDialogState();
}

class _TranslateDialogState extends State<_TranslateDialog> {
  late TranslationLanguage _source = widget.initial.source;
  late TranslationLanguage _target = widget.initial.target;
  late TranslationSetup _setup = widget.setup;

  /// Languages may have been downloaded in the phone's settings meanwhile.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _reload);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final setup = await widget.reload?.call();
    if (setup != null && mounted) setState(() => _setup = setup);
  }

  Future<void> _fix(Future<bool> Function() action) async {
    if (await action() && mounted) await _reload();
  }

  void _setSource(TranslationLanguage language) => setState(() {
    if (language == _target) _target = _source;
    _source = language;
  });

  void _setTarget(TranslationLanguage language) => setState(() {
    if (language == _source) _source = _target;
    _target = language;
  });

  void _swap() => setState(() {
    final source = _source;
    _source = _target;
    _target = source;
  });

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    final pair = TranslationPair(_source, _target);
    final route = _setup.routes[pair];
    final state = route?.availability ?? PairAvailability.unavailable;
    final serverError = _setup.serverError;
    final signIn =
        (state != PairAvailability.ready || Translators.serverFirst) &&
            widget.onSignIn != null &&
            serverError is TranslationSignInRequired
        ? serverError
        : null;
    final (icon, status, color) = switch (state) {
      PairAvailability.ready => (
        Icons.check_circle_outlined,
        route!.engine.keepsTextOnDevice
            ? l10n.translationPairReady
            : l10n.translationPairReadyOnServer,
        theme.colorScheme.primary,
      ),
      PairAvailability.needsDownload => (
        Icons.download_outlined,
        l10n.translationPairNeedsDownload,
        theme.colorScheme.onSurfaceVariant,
      ),
      PairAvailability.downloading => (
        Icons.downloading_outlined,
        l10n.translationPairDownloading,
        theme.colorScheme.onSurfaceVariant,
      ),
      PairAvailability.unavailable => (
        Icons.block_outlined,
        l10n.translationPairUnavailable,
        theme.colorScheme.error,
      ),
    };

    return AlertDialog(
      title: Text(widget.title ?? l10n.translate),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .stretch,
        children: [
          // Keyed so the dropdowns pick up swapped values.
          KeyedSubtree(
            key: ValueKey(pair),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                _LanguagePicker(
                  label: l10n.translateFrom,
                  value: _source,
                  onChanged: _setSource,
                ),
                Center(
                  child: IconButton(
                    icon: const Icon(Icons.swap_vert),
                    onPressed: _swap,
                  ),
                ),
                _LanguagePicker(
                  label: l10n.translateInto,
                  value: _target,
                  onChanged: _setTarget,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (signIn == null || state.isSupported)
            Row(
              children: [
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status,
                    style: theme.textTheme.bodySmall?.copyWith(color: color),
                  ),
                ),
              ],
            ),
          if (state != PairAvailability.ready &&
              serverError is LibreTranslateException)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l10n.translationServerUnusable(serverError.message),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          if (state == PairAvailability.needsDownload)
            TextButton.icon(
              icon: const Icon(Icons.settings_outlined),
              label: Text(l10n.openTranslationSettings),
              onPressed: Translators.android.openDownloadSettings,
            ),
          if (signIn != null)
            TextButton.icon(
              icon: const Icon(Icons.login),
              label: Text(l10n.translationSignInTo(signIn.server.host)),
              onPressed: () => _fix(() => widget.onSignIn!(signIn)),
            ),
          if (state != PairAvailability.ready &&
              _setup.serverSkipped &&
              widget.onAllowServer != null)
            TextButton.icon(
              icon: const Icon(Icons.dns_outlined),
              label: Text(l10n.translationServerInEncryptedRooms),
              onPressed: () => _fix(widget.onAllowServer!),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(pair),
          child: Text(l10n.translate),
        ),
      ],
    );
  }
}

class _LanguagePicker extends StatelessWidget {
  const _LanguagePicker({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final TranslationLanguage value;
  final void Function(TranslationLanguage) onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return DropdownButtonFormField<TranslationLanguage>(
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final language in TranslationLanguage.values)
          DropdownMenuItem(
            value: language,
            child: Text(language.localizedName(l10n)),
          ),
      ],
      onChanged: (language) {
        if (language != null) onChanged(language);
      },
    );
  }
}

/// Asks which language to translate [count] messages into. Returns null when
/// cancelled.
Future<TranslationLanguage?> showTranslateIntoDialog(
  BuildContext context, {
  required int count,
  required TranslationLanguage initial,
}) {
  var target = initial;
  return showDialog<TranslationLanguage>(
    context: context,
    useRootNavigator: false,
    builder: (context) {
      final l10n = L10n.of(context);
      return AlertDialog(
        title: Text(l10n.translateCountMessages(count)),
        content: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            _LanguagePicker(
              label: l10n.translateInto,
              value: initial,
              onChanged: (language) => target = language,
            ),
            const SizedBox(height: 16),
            Text(
              l10n.translateDetectsEachLanguage,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(target),
            child: Text(l10n.translate),
          ),
        ],
      );
    },
  );
}
