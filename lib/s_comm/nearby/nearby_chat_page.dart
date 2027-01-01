// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/go_secure/phrases.dart';
import 'package:fluffychat/s_comm/message_bar.dart';
import 'package:fluffychat/s_comm/nearby/nearby.dart';
import 'package:fluffychat/s_comm/nearby/nearby_friends.dart';
import 'package:fluffychat/s_comm/nearby/nearby_page.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The chat with a friend over Bluetooth. It is only on the two phones, and
/// never becomes part of a Matrix chat.
class NearbyChatPage extends StatefulWidget {
  final String userId;

  const NearbyChatPage(this.userId, {super.key});

  @override
  State<NearbyChatPage> createState() => _NearbyChatPageState();
}

class _NearbyChatPageState extends State<NearbyChatPage> {
  static const _page = 100;

  final _input = TextEditingController();
  final _focus = FocusNode();
  late final AppLifecycleListener _lifecycle;
  List<NearbyMessage>? _messages;
  int _limit = _page;
  NearbyMessage? _replyTo;
  bool _sending = false;

  NearbyFriend? get _friend => SCommNearby.friends[widget.userId];

  @override
  void initState() {
    super.initState();
    SCommNearby.openChat = widget.userId;
    SCommNearby.changes.addListener(_load);
    _lifecycle = AppLifecycleListener(onResume: _load);
    _load();
  }

  @override
  void dispose() {
    if (SCommNearby.openChat == widget.userId) SCommNearby.openChat = null;
    SCommNearby.changes.removeListener(_load);
    _lifecycle.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final friend = _friend;
    if (friend == null) {
      if (mounted) setState(() {});
      return;
    }
    try {
      final messages = await SCommNearby.history(friend, limit: _limit);
      if (!mounted) return;
      setState(() => _messages = messages);
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
      if (messages.any((m) => !m.mine && !m.read)) {
        await SCommNearby.markRead(friend);
        await SCommNearby.refresh();
      }
    } catch (_) {
      if (mounted) sCommShowMessage('Unable to load this chat');
    }
  }

  Future<void> _send() async {
    final friend = _friend;
    final text = _input.text.trim();
    if (friend == null || text.isEmpty || _sending) return;
    if (GoSecurePhrases.parseStart(text) != null ||
        GoSecurePhrases.isEnd(text)) {
      sCommShowMessage("Go Secure doesn't work over Bluetooth");
      return;
    }
    setState(() => _sending = true);
    try {
      await SCommNearby.send(friend, text, replyTo: _replyTo?.id);
      _input.clear();
      _replyTo = null;
      await _load();
    } catch (_) {
      sCommShowMessage("That wasn't sent. It may be too long");
    } finally {
      if (mounted) setState(() => _sending = false);
      _focus.requestFocus();
    }
  }

  Future<void> _delete(NearbyFriend friend) async {
    final answer = await showOkCancelAlertDialog(
      context: context,
      title: 'Delete this chat?',
      message: 'Only from this phone. What still waits is never sent.',
      okLabel: 'Delete',
      isDestructive: true,
    );
    if (answer != OkCancelResult.ok) return;
    try {
      await SCommNearby.deleteChat(friend);
      await _load();
    } catch (_) {
      sCommShowMessage("That didn't work. Try again");
    }
  }

  Future<void> _actions(NearbyFriend friend, NearbyMessage message) =>
      showModalBottomSheet<void>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!friend.off)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final emoji in AppConfig.defaultReactions)
                      IconButton(
                        isSelected: message.reactions[emoji]?.mine ?? false,
                        icon: Text(emoji, style: const TextStyle(fontSize: 24)),
                        onPressed: () {
                          Navigator.of(context).pop();
                          _react(friend, message, emoji);
                        },
                      ),
                  ],
                ),
              if (!friend.off)
                ListTile(
                  leading: const Icon(Icons.reply_outlined),
                  title: Text(L10n.of(context).reply),
                  onTap: () {
                    Navigator.of(context).pop();
                    setState(() => _replyTo = message);
                    _focus.requestFocus();
                  },
                ),
              ListTile(
                leading: const Icon(Icons.copy_outlined),
                title: Text(L10n.of(context).copy),
                onTap: () {
                  Navigator.of(context).pop();
                  Clipboard.setData(ClipboardData(text: message.text));
                },
              ),
            ],
          ),
        ),
      );

  Future<void> _react(
    NearbyFriend friend,
    NearbyMessage message,
    String emoji,
  ) async {
    try {
      await SCommNearby.react(friend, message, emoji);
      await _load();
    } catch (_) {
      sCommShowMessage("That didn't work. Try again");
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final friend = _friend;
    final state = SCommNearby.state;
    final messages = _messages;
    final name = SCommNearby.nameOf(
      widget.userId,
      MatrixLocals(L10n.of(context)),
    );
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.go(NearbyPage.route)),
        title: ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: friend == null
              ? null
              : Text(
                  nearbyReachText(
                    friend,
                    state?.peers[friend.card.id],
                    radioOn: state?.until != null,
                  ),
                ),
        ),
        actions: [
          if (friend != null)
            IconButton(
              tooltip: 'Delete this chat',
              icon: const Icon(Icons.delete_outlined),
              onPressed: () => _delete(friend),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            ColoredBox(
              color: theme.colorScheme.surfaceContainerHigh,
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.bluetooth_outlined),
                title: const Text(
                  "Over Bluetooth and only on your two phones. It isn't part "
                  'of your Matrix chat.',
                ),
                subtitle: state != null && state.until == null
                    ? const Text(
                        'Messages wait until you turn it on on the Nearby page.',
                      )
                    : null,
              ),
            ),
            Expanded(
              child: friend == null
                  ? const Center(child: Text('Nearby is off for this chat.'))
                  : messages == null
                  ? const Center(child: CircularProgressIndicator.adaptive())
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.all(8),
                      itemCount:
                          messages.length + (messages.length < _limit ? 0 : 1),
                      itemBuilder: (context, i) {
                        if (i == messages.length) {
                          return TextButton(
                            onPressed: () {
                              _limit += _page;
                              _load();
                            },
                            child: const Text('Show older messages'),
                          );
                        }
                        final message = messages[messages.length - 1 - i];
                        return _Bubble(
                          message,
                          repliesTo: messages.firstWhereOrNull(
                            (m) => m.id == message.replyTo,
                          ),
                          onLongPress: message.system || message.deleted
                              ? null
                              : () => _actions(friend, message),
                        );
                      },
                    ),
            ),
            if (friend != null && !friend.off)
              _Composer(
                controller: _input,
                focusNode: _focus,
                replyTo: _replyTo,
                onCancelReply: () => setState(() => _replyTo = null),
                onSend: _sending ? null : _send,
              ),
          ],
        ),
      ),
    );
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final NearbyMessage? replyTo;
  final VoidCallback onCancelReply;
  final VoidCallback? onSend;

  const _Composer({
    required this.controller,
    required this.focusNode,
    required this.replyTo,
    required this.onCancelReply,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    final replyTo = this.replyTo;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (replyTo != null)
          ListTile(
            dense: true,
            leading: const Icon(Icons.reply_outlined),
            title: Text(
              replyTo.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: L10n.of(context).cancel,
              icon: const Icon(Icons.close),
              onPressed: onCancelReply,
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  focusNode: focusNode,
                  minLines: 1,
                  maxLines: 6,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Message over Bluetooth',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              IconButton.filled(
                tooltip: L10n.of(context).send,
                icon: const Icon(Icons.send_outlined),
                onPressed: onSend,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Bubble extends StatelessWidget {
  final NearbyMessage message;
  final NearbyMessage? repliesTo;
  final VoidCallback? onLongPress;

  const _Bubble(this.message, {this.repliesTo, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (message.system) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          message.text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      );
    }
    final color = message.mine
        ? theme.bubbleColor
        : theme.colorScheme.surfaceContainerHigh;
    final textColor = message.mine
        ? theme.onBubbleColor
        : theme.colorScheme.onSurface;
    final small = theme.textTheme.bodySmall?.copyWith(color: textColor);
    final repliesTo = this.repliesTo;
    return Align(
      alignment: message.mine
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Column(
        crossAxisAlignment: message.mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Material(
              color: color,
              borderRadius: BorderRadius.circular(AppConfig.borderRadius),
              clipBehavior: Clip.hardEdge,
              child: InkWell(
                onLongPress: onLongPress,
                onSecondaryTap: onLongPress,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 480),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (repliesTo != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 4,
                          children: [
                            Icon(Icons.reply, size: 14, color: textColor),
                            Flexible(
                              child: Text(
                                repliesTo.text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: small,
                              ),
                            ),
                          ],
                        ),
                      Text(
                        message.deleted ? 'Deleted' : message.text,
                        style: TextStyle(
                          color: textColor,
                          fontStyle: message.deleted ? FontStyle.italic : null,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 4,
                        children: [
                          Text(
                            [
                              message.time.localizedTimeShort(context),
                              if (message.edited) 'edited',
                            ].join(' · '),
                            style: small,
                          ),
                          if (message.mine) _Delivery(message.state, textColor),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (message.reactions.isNotEmpty)
            Wrap(
              spacing: 4,
              children: [
                for (final MapEntry(:key, :value) in message.reactions.entries)
                  Text(value.count > 1 ? '$key ${value.count}' : key),
              ],
            ),
        ],
      ),
    );
  }
}

class _Delivery extends StatelessWidget {
  final String? state;
  final Color color;

  const _Delivery(this.state, this.color);

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (state) {
      'read' => (Icons.done_all, 'Read'),
      'delivered' => (Icons.done, 'Delivered'),
      _ => (Icons.schedule, 'Waiting'),
    };
    return Icon(icon, size: 14, color: color, semanticLabel: label);
  }
}
