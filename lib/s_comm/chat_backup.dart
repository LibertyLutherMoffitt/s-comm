// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';

/// Chat backup, near the end of Settings > Security. It is on for everyone
/// after signing in and should stay on, so it isn't a switch among the main
/// settings, which only mention it while it is off.
class SCommChatBackupTile extends StatelessWidget {
  const SCommChatBackupTile({super.key});

  Future<void> _open(BuildContext context) async {
    final l10n = L10n.of(context);
    final client = Matrix.of(context).client;
    final state = await showFutureLoadingDialog(
      context: context,
      future: client.getCryptoIdentityState,
    );
    final result = state.result;
    if (result == null || !context.mounted) return;
    if (!result.initialized || !result.connected) {
      context.push('/backup');
      return;
    }
    final action = await showOkCancelAlertDialog(
      context: context,
      title: l10n.chatBackup,
      message: l10n.onlineKeyBackupEnabled,
      okLabel: l10n.resetRecoveryKey,
      cancelLabel: l10n.close,
      isDestructive: true,
    );
    if (action != OkCancelResult.ok || !context.mounted) return;
    context.push('/backup?reset=true');
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.backup_outlined),
    trailing: const Icon(Icons.chevron_right_outlined),
    title: Text(L10n.of(context).chatBackup),
    onTap: () => _open(context),
  );
}
