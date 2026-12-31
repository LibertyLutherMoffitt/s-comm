// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/utils/string_color.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The sender's name to the left of a message, in place of the profile
/// picture (SCommLook.namesBeside). Only the first message of a run from
/// one sender shows the name; the rest keep the column empty, so the
/// messages line up.
class SCommNameBeside extends StatelessWidget {
  final Event event;
  final bool showName;
  final VoidCallback? onTap;

  const SCommNameBeside({
    super.key,
    required this.event,
    required this.showName,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (!showName) {
      return const SizedBox(width: SCommLook.namesBesideWidth);
    }
    final theme = Theme.of(context);
    return SizedBox(
      width: SCommLook.namesBesideWidth,
      child: FutureBuilder<User?>(
        future: event.fetchSenderUser(),
        builder: (context, snapshot) {
          final name =
              (snapshot.data ?? event.senderFromMemoryOrFallback).sCommName;
          final color = SCommLook.whiteText(theme.brightness)
              ? theme.colorScheme.onSurface
              : theme.brightness == Brightness.light
              ? name.colorScheme.primary
              : name.colorScheme.primaryContainer;
          return Padding(
            padding: EdgeInsets.only(top: SCommLook.noBubbles ? 2 : 9),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(4),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: AppConfig.messageFontSize * 0.9,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
