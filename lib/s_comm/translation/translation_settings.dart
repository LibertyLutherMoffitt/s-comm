// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/translation/libre_translate_engine.dart';
import 'package:fluffychat/s_comm/translation/translate_dialog.dart';
import 'package:fluffychat/s_comm/translation/translation_engine.dart';
import 'package:fluffychat/s_comm/translation/translation_language.dart';
import 'package:fluffychat/s_comm/translation/translation_sign_in.dart';
import 'package:fluffychat/s_comm/translation/translators.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// s-comm's translator settings, shown in Settings > s-comm.
class TranslationSettings extends StatefulWidget {
  const TranslationSettings({super.key});

  @override
  State<TranslationSettings> createState() => _TranslationSettingsState();
}

class _TranslationSettingsState extends State<TranslationSettings> {
  Uri? _signedInServer;

  @override
  void initState() {
    super.initState();
    _loadSignIn();
  }

  Future<void> _loadSignIn() async {
    final server = await Translators.account.signedInServer();
    if (mounted) setState(() => _signedInServer = server);
  }

  Future<void> _signOut() async {
    await showFutureLoadingDialog(
      context: context,
      future: Translators.account.signOut,
    );
    await _loadSignIn();
  }

  Future<void> _pickTarget() async {
    final language = await showDialog<TranslationLanguage>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(L10n.of(context).translateMessagesInto),
        children: [
          for (final language in TranslationLanguage.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(language),
              child: Text(
                language.localizedName(L10n.of(context)),
                style: TextStyle(
                  fontWeight: language == Translators.defaultTarget
                      ? FontWeight.bold
                      : null,
                ),
              ),
            ),
        ],
      ),
    );
    if (language == null) return;
    await Translators.setDefaultTarget(language);
    if (mounted) setState(() {});
  }

  /// The languages at [server], or what's wrong with it, or that it wants the
  /// user to sign in.
  Future<(Set<TranslationLanguage>, String?, TranslationSignInRequired?)>
  _check(Uri server) async {
    var languages = <TranslationLanguage>{};
    String? problem;
    TranslationSignInRequired? signIn;
    await showFutureLoadingDialog(
      context: context,
      future: () async {
        try {
          languages = (await Translators.libreTranslate.fetchLanguages(
            server,
            fresh: true,
          )).codes.keys.toSet();
        } on TranslationSignInRequired catch (e) {
          signIn = e;
        } on LibreTranslateException catch (e) {
          problem = e.message;
        }
      },
    );
    return (languages, problem, signIn);
  }

  Future<void> _editServer() async {
    final l10n = L10n.of(context);
    final input = await showTextInputDialog(
      context: context,
      title: l10n.translationServer,
      message: l10n.translationServerHint,
      hintText: 'https://',
      initialText: SCommSettings.translationServer.value,
      keyboardType: TextInputType.url,
      maxLines: 1,
      minLines: 1,
      autocorrect: false,
      validator: (input) =>
          input.trim().isEmpty || parseTranslationServer(input) != null
          ? null
          : l10n.translationServerInvalid,
    );
    if (input == null || !mounted) return;

    final server = parseTranslationServer(input);
    if (server == null) {
      await SCommSettings.translationServer.setItem('');
      if (mounted) setState(() {});
      await Translators.account.signOut();
      await _loadSignIn();
      return;
    }

    // Only save an address that answers like a LibreTranslate server.
    await _connect(
      server,
      onSuccess: () =>
          SCommSettings.translationServer.setItem(server.toString()),
    );
  }

  Future<void> _pickMethod() async {
    final l10n = L10n.of(context);
    final serverFirst = await showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l10n.translationMethod),
        children: [
          for (final value in [false, true])
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(value),
              child: Text(
                _methodName(l10n, serverFirst: value),
                style: TextStyle(
                  fontWeight: value == Translators.serverFirst
                      ? FontWeight.bold
                      : null,
                ),
              ),
            ),
        ],
      ),
    );
    if (serverFirst == null) return;
    await SCommSettings.translationServerFirst.setItem(serverFirst);
    if (!mounted) return;
    setState(() {});
    final server = parseTranslationServer(
      SCommSettings.translationServer.value,
    );
    if (serverFirst && server != null) await _connect(server);
  }

  String _methodName(L10n l10n, {required bool serverFirst}) =>
      serverFirst ? l10n.translationMethodServer : l10n.translationMethodPhone;

  /// Checks [server], signing in if it wants that, and shows its languages or
  /// what's wrong.
  Future<void> _connect(
    Uri server, {
    Future<void> Function()? onSuccess,
  }) async {
    final l10n = L10n.of(context);
    var (languages, problem, signIn) = await _check(server);
    if (signIn != null) {
      if (!mounted ||
          !await showTranslationSignIn(context, server, signIn.info) ||
          !mounted) {
        return;
      }
      (languages, problem, signIn) = await _check(server);
      if (signIn != null) problem = signIn.toString();
    }
    if (problem == null) await onSuccess?.call();
    // Not awaited: the system's secure storage may take a while.
    _loadSignIn();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          problem == null
              ? l10n.translationServerLanguages(
                  languages.isEmpty
                      ? '–'
                      : languages.map((l) => l.localizedName(l10n)).join(', '),
                )
              : l10n.translationServerUnusable(problem),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final server = SCommSettings.translationServer.value;
    final signedInServer = _signedInServer;
    return Column(
      mainAxisSize: .min,
      children: [
        if (Translators.isAvailable(onDeviceOnly: false))
          ListTile(
            leading: const Icon(Icons.translate),
            title: Text(l10n.translateMessagesInto),
            subtitle: Text(Translators.defaultTarget.localizedName(l10n)),
            onTap: _pickTarget,
          ),
        ListTile(
          leading: const Icon(Icons.dns_outlined),
          title: Text(l10n.translationServer),
          subtitle: Text(
            server.isEmpty ? l10n.translationServerNotSet : server,
          ),
          onTap: _editServer,
        ),
        if (signedInServer != null)
          ListTile(
            leading: const Icon(Icons.logout_outlined),
            title: Text(l10n.translationSignOutOf(signedInServer.host)),
            onTap: _signOut,
          ),
        if (server.isNotEmpty && Translators.android.isSupportedPlatform)
          ListTile(
            leading: const Icon(Icons.swap_vert),
            title: Text(l10n.translationMethod),
            subtitle: Text(
              _methodName(l10n, serverFirst: Translators.serverFirst),
            ),
            onTap: _pickMethod,
          ),
        if (server.isNotEmpty)
          SCommSwitchListTile(
            title: l10n.translationServerInEncryptedRooms,
            subtitle: l10n.translationServerInEncryptedRoomsBody,
            setting: SCommSettings.translationServerInEncryptedRooms,
          ),
      ],
    );
  }
}
