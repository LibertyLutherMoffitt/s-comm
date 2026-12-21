// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/sign_in_flows/sso_login.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The homeserver's single sign-on buttons, shown under the password form
/// when the server offers both (ws42.top: rhysfuller.com and passwords).
class SsoBesidePasswordButtons extends StatefulWidget {
  final Client client;
  final bool enabled;

  const SsoBesidePasswordButtons({
    super.key,
    required this.client,
    required this.enabled,
  });

  @override
  State<SsoBesidePasswordButtons> createState() =>
      _SsoBesidePasswordButtonsState();
}

class _SsoBesidePasswordButtonsState extends State<SsoBesidePasswordButtons> {
  late final Future<List<LoginFlow>> _flows = widget.client
      .getLoginFlows()
      .then((flows) => flows ?? <LoginFlow>[])
      .catchError((_) => <LoginFlow>[]);
  bool _busy = false;

  Future<void> _ssoLogin(List<LoginFlow> flows, String? providerId) async {
    final l10n = L10n.of(context);
    final homeserver = widget.client.homeserver?.host ?? '';
    if (kIsWeb || PlatformInfos.isLinux) {
      final consent = await showOkCancelAlertDialog(
        context: context,
        title: l10n.appWantsToUseForLogin(homeserver),
        message: l10n.appWantsToUseForLoginDescription,
        okLabel: l10n.continueText,
      );
      if (consent != OkCancelResult.ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await ssoLoginFlow(
        widget.client,
        context,
        false,
        flows,
        providerId: providerId,
      );
      if (!widget.client.isLogged()) return;
      await AppSettings.defaultHomeserver.setItem(homeserver);
      if (mounted) context.go('/backup');
    } catch (e, s) {
      Logs().w('SSO login failed', e, s);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toLocalizedString(context, ExceptionContext.checkHomeserver),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<LoginFlow>>(
      future: _flows,
      builder: (context, snapshot) {
        final flows = snapshot.data ?? const <LoginFlow>[];
        final sso = flows.where((f) => f.type == 'm.login.sso').firstOrNull;
        if (sso == null) return const SizedBox.shrink();
        final providers =
            (sso.additionalProperties['identity_providers'] as List?)
                ?.cast<Map<String, Object?>>() ??
            const [];
        final enabled = widget.enabled && !_busy;
        final buttons = providers.isEmpty
            ? [
                OutlinedButton.icon(
                  onPressed: enabled ? () => _ssoLogin(flows, null) : null,
                  icon: const Icon(Icons.login_outlined),
                  label: const Text('Log in with single sign-on'),
                ),
              ]
            : [
                for (final provider in providers)
                  OutlinedButton.icon(
                    onPressed: enabled
                        ? () => _ssoLogin(flows, provider['id'] as String?)
                        : null,
                    icon: const Icon(Icons.login_outlined),
                    label: Text('Log in with ${provider['name']}'),
                  ),
              ];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Row(
                children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(L10n.of(context).or),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
              ...buttons,
            ],
          ),
        );
      },
    );
  }
}
