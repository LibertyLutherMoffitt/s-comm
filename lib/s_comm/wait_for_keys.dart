// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/utils/other_party_can_receive.dart';
import 'package:flutter/widgets.dart';
import 'package:matrix/matrix.dart';

/// Shown instead of the message field while nobody else in the room is known
/// to have a device. Their keys are fetched at the end of a sync, after the
/// events that redraw the chat, so [onKnown] has to do it once more. Without
/// that, a new direct chat could stay without a message field.
class WaitForKeys extends StatefulWidget {
  final Room room;
  final VoidCallback onKnown;
  final Widget child;

  const WaitForKeys({
    required this.room,
    required this.onKnown,
    required this.child,
    super.key,
  });

  @override
  State<WaitForKeys> createState() => _WaitForKeysState();
}

class _WaitForKeysState extends State<WaitForKeys> {
  late final StreamSubscription<SyncStatusUpdate> _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = widget.room.client.onSyncStatus.stream
        .where((update) => update.status == SyncStatus.finished)
        .listen((_) {
          if (widget.room.otherPartyCanReceiveMessages) widget.onKnown();
        });
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// For the message field: wraps without moving FluffyChat's code.
extension SCommWaitForKeys on Widget {
  Widget untilSCommKeysKnown(ChatController chat) =>
      WaitForKeys(room: chat.room, onKnown: chat.updateView, child: this);
}
