// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

/// Says over a call why it doesn't work.
class SCommCallError extends StatelessWidget {
  const SCommCallError(this.error, {super.key});

  final Object error;

  /// Whether [error] is only about not reaching the call server.
  static bool isConnection(Object error) =>
      error is lk.ConnectException ||
      error is lk.MediaConnectException ||
      error is lk.TimeoutException;

  static String text(BuildContext context, Object error) => isConnection(error)
      ? L10n.of(context).noConnectionToTheServer
      : error.toLocalizedString(context);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: .topCenter,
      child: SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: colors.error.withAlpha(230),
            borderRadius: BorderRadius.circular(AppConfig.borderRadius),
          ),
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(16),
          child: Text(
            text(context, error),
            textAlign: .center,
            style: TextStyle(fontSize: 14, color: colors.onError),
          ),
        ),
      ),
    );
  }
}
