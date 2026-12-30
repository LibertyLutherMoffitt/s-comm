// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/events/swipe_to_reply.dart';
import 'package:fluffychat/s_comm/events/chat_event.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// FluffyChat's swipe to reply, plus Discord's swipe to edit on your own
/// messages: a half swipe edits the message, and a full swipe still replies.
/// Other people's messages swipe to reply as before.
class SCommSwipeToReply extends StatelessWidget {
  final Event event;
  final Widget child;
  final void Function() onReply;
  final bool rightToLeft;

  /// Where an edit starts, on your own messages.
  static const double editThreshold = 56;

  /// Where a reply starts on your own messages: further than FluffyChat's
  /// 64, so the edit has room before it.
  static const double ownReplyThreshold = 132;

  const SCommSwipeToReply({
    required this.event,
    required this.child,
    required this.onReply,
    this.rightToLeft = false,
    super.key,
  });

  /// Whether [event] is text. An edit is always sent as text, so it would
  /// replace a poll (with its votes), picture, file or planned event for
  /// everyone.
  static bool isText(Event event) =>
      event.type == EventTypes.Message &&
      !event.redacted &&
      ChatEvent.of(event) == null &&
      const {
        MessageTypes.Text,
        MessageTypes.Notice,
        MessageTypes.Emote,
      }.contains(event.messageType);

  /// Whether a half swipe edits [event]: your own sent text message, in
  /// a chat you can still write in.
  static bool canEdit(BuildContext context, Event event) {
    final chat = context.findAncestorStateOfType<ChatController>();
    if (chat == null || chat.isArchived) return false;
    return event.type == EventTypes.Message &&
        event.messageType == MessageTypes.Text &&
        event.status.isSent &&
        !event.redacted &&
        ChatEvent.of(event) == null &&
        chat.currentRoomBundle.any((c) => c?.userID == event.senderId);
  }

  @override
  Widget build(BuildContext context) => canEdit(context, event)
      ? _SwipeToEditOrReply(
          event: event,
          onReply: onReply,
          rightToLeft: rightToLeft,
          child: child,
        )
      // Others' messages: FluffyChat's own swipe to reply.
      : SwipeToReply(onReply: onReply, rightToLeft: rightToLeft, child: child);
}

class _SwipeToEditOrReply extends StatefulWidget {
  final Event event;
  final Widget child;
  final void Function() onReply;
  final bool rightToLeft;

  const _SwipeToEditOrReply({
    required this.event,
    required this.child,
    required this.onReply,
    required this.rightToLeft,
  });

  @override
  State<_SwipeToEditOrReply> createState() => _SwipeToEditOrReplyState();
}

enum _Reached { nothing, edit, reply }

class _SwipeToEditOrReplyState extends State<_SwipeToEditOrReply>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    upperBound: SCommSwipeToReply.ownReplyThreshold * 1.3,
  );

  _Reached _reached = _Reached.nothing;

  ChatController? get _chat =>
      context.findAncestorStateOfType<ChatController>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _direction {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    return ltr != widget.rightToLeft ? 1 : -1;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    _controller.value += details.primaryDelta! * _direction;
    final value = _controller.value;
    final reached = value >= SCommSwipeToReply.ownReplyThreshold
        ? _Reached.reply
        : value >= SCommSwipeToReply.editThreshold
        ? _Reached.edit
        : _Reached.nothing;
    if (reached != _reached && reached != _Reached.nothing) {
      HapticFeedback.lightImpact();
    }
    if (reached != _reached) setState(() => _reached = reached);
  }

  void _onDragEnd([_]) {
    switch (_reached) {
      case _Reached.reply:
        widget.onReply();
      case _Reached.edit:
        _chat?.sCommEdit(widget.event);
      case _Reached.nothing:
        break;
    }
    setState(() => _reached = _Reached.nothing);
    _controller.animateTo(0, curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      // Mouse drags are left to text selection.
      supportedDevices: const {PointerDeviceKind.touch},
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: _onDragEnd,
      onHorizontalDragCancel: _onDragEnd,
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final value = _controller.value;
          final progress = min(1.0, value / SCommSwipeToReply.editThreshold);
          final editing = value < SCommSwipeToReply.ownReplyThreshold;
          return Stack(
            alignment: _direction > 0 ? .centerLeft : .centerRight,
            children: [
              if (progress > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Opacity(
                    opacity: progress,
                    child: Transform.scale(
                      scale: 0.5 + progress / 2,
                      child: Material(
                        color: editing
                            ? theme.colorScheme.secondaryContainer
                            : theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(64),
                        child: Padding(
                          padding: const EdgeInsets.all(8.0),
                          child: Icon(
                            editing
                                ? Icons.edit_outlined
                                : Icons.reply_outlined,
                            color: editing
                                ? theme.colorScheme.onSecondaryContainer
                                : theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              Transform.translate(
                offset: Offset(value * _direction, 0),
                child: child,
              ),
            ],
          );
        },
      ),
    );
  }
}
