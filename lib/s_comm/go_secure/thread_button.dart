// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Under the message that starts a secure thread: opens it. Nothing for other
/// messages.
class GoSecureThreadButton extends StatelessWidget {
  final Event event;
  final ValueChanged<EventId> onOpen;

  final double indent;

  const GoSecureThreadButton(
    this.event, {
    super.key,
    required this.onOpen,
    required this.indent,
  });

  @override
  Widget build(BuildContext context) {
    if (!GoSecure.startsThread(event) || !event.status.isSynced) {
      return const SizedBox.shrink();
    }
    final goSecure = GoSecure.of(event.room.client)..learn(event);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: goSecure.changes,
      builder: (context, _) {
        final open = !goSecure.noKeyFor(event.room.id, event.eventId);
        return Padding(
          padding: EdgeInsets.only(top: 2, bottom: 8, left: indent),
          child: TextButton.icon(
            style: TextButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
              foregroundColor: colors.onSecondaryContainer,
              backgroundColor: colors.secondaryContainer,
            ),
            onPressed: () => onOpen(event.eventId),
            icon: Icon(open ? Icons.lock_outlined : Icons.lock_open_outlined),
            label: Text(
              open ? 'Open the secure thread' : 'Thread, no key on this device',
            ),
          ),
        );
      },
    );
  }
}
