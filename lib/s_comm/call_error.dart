// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/message_bar.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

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

  /// Leaves the call page once the call is over, and says if it was declined.
  static void Function({required bool declined}) whenOver(
    BuildContext context,
    Room room,
  ) => ({required declined}) {
    if (!context.mounted) return;
    final activeCall = Matrix.of(context).activeCallRoomId;
    if (activeCall.value != room.id) return;
    final text = L10n.of(context).userDeclinedCall(room.sCommDisplayname());
    activeCall.value = null;
    if (declined) sCommShowMessage(text);
  };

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

/// For the call page: wraps without moving FluffyChat's code.
extension SCommCallErrorOver on Widget {
  /// Always in a Stack, so an error that comes or goes rebuilds nothing.
  Widget withSCommCallError(Object? error) =>
      Stack(children: [this, if (error != null) SCommCallError(error)]);
}
