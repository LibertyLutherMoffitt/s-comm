// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:flutter/widgets.dart';

/// Whether what's typed in the chat now goes to a Go Secure bubble.
bool goesSecure(ChatController chat) =>
    GoSecure.of(chat.room.client).activeIn(chat.room.id, chat.activeThreadId) !=
    null;

/// Builds the message field again when that changes, for its hint.
class GoSecureMessageField extends StatelessWidget {
  final ChatController chat;
  final WidgetBuilder builder;

  const GoSecureMessageField(this.chat, this.builder, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: GoSecure.of(chat.room.client).changes,
    builder: (context, _) => builder(context),
  );
}
