// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/scheduled_send.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The next time the clock shows [hour]:00, today or tomorrow.
@visibleForTesting
DateTime nextTimeAt(int hour, DateTime now) {
  final today = DateTime(now.year, now.month, now.day, hour);
  return today.isAfter(now)
      ? today
      : DateTime(now.year, now.month, now.day + 1, hour);
}

String _when(BuildContext context, DateTime time) {
  final now = DateTime.now();
  final clock = time.localizedTimeOfDay(context);
  if (time.sameDay(now)) return 'today, $clock';
  if (time.sameDay(DateTime(now.year, now.month, now.day + 1))) {
    return 'tomorrow, $clock';
  }
  final locale = Localizations.localeOf(context).languageCode;
  final date = time.year == now.year
      ? DateFormat.MMMEd(locale)
      : DateFormat.yMMMEd(locale);
  return '${date.format(time)}, $clock';
}

String _capitalized(String text) =>
    text.replaceRange(0, 1, text[0].toUpperCase());

/// Asks when to send [text] to [room] and schedules it. Returns whether it
/// was scheduled. If it was written in a Go Secure bubble, [bubble] is who may
/// read it.
Future<bool> scheduleMessage(
  BuildContext context,
  Room room, {
  required String text,
  required Set<String>? bubble,
  String? replyTo,
  String? threadRoot,
  String? threadLast,
}) async {
  final problem = SCommScheduledSend.whyNot(text);
  if (problem != null) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(problem)));
    return false;
  }
  final roomName = room.getLocalizedDisplayname(MatrixLocals(L10n.of(context)));
  final time = await _pickSendTime(context);
  if (time == null) return false;
  await SCommScheduledSend.save(
    ScheduledMessage(
      id: room.client.generateUniqueTransactionId(),
      clientName: room.client.clientName,
      roomId: room.id,
      roomName: roomName,
      text: text,
      sendAt: time,
      replyTo: replyTo,
      threadRoot: threadRoot,
      threadLast: threadLast,
      bubble: bubble,
    ),
  );
  return true;
}

Future<DateTime?> _pickSendTime(BuildContext context) async {
  final now = DateTime.now();
  final times = [nextTimeAt(8, now), nextTimeAt(18, now)]..sort();
  final picked = await showAdaptiveBottomSheet<(DateTime?,)>(
    context: context,
    builder: (context) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text('Send later'),
            subtitle: Text(
              PlatformInfos.isAndroid
                  ? 'This phone sends it, even with s-comm closed. It has to '
                        'be on and online.'
                  : 'This device sends it, so s-comm has to be open. If it '
                        "isn't, the message goes out when you next open it.",
            ),
          ),
          ListTile(
            leading: const Icon(Icons.hourglass_bottom_outlined),
            title: const Text('In 1 hour'),
            onTap: () => Navigator.of(
              context,
            ).pop((DateTime.now().add(const Duration(hours: 1)),)),
          ),
          for (final time in times)
            ListTile(
              leading: const Icon(Icons.schedule_outlined),
              title: Text(_capitalized(_when(context, time))),
              onTap: () => Navigator.of(context).pop((time,)),
            ),
          ListTile(
            leading: const Icon(Icons.edit_calendar_outlined),
            title: const Text('Pick a date and time'),
            onTap: () => Navigator.of(context).pop((null,)),
          ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return null;
  final time = picked.$1 ?? await _pickDateAndTime(context);
  if (time == null || !context.mounted) return null;
  if (!time.isAfter(DateTime.now())) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('That time has already passed')),
    );
    return null;
  }
  return time;
}

Future<DateTime?> _pickDateAndTime(BuildContext context) async {
  final now = DateTime.now();
  final date = await showDatePicker(
    context: context,
    initialDate: now,
    firstDate: now,
    lastDate: DateTime(now.year + 1, now.month, now.day),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(now.add(const Duration(hours: 1))),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

/// Above the message field: how many messages wait to be sent to this room.
class ScheduledMessagesBar extends StatelessWidget {
  final Room room;

  /// In a chat without a message field, so it needs its own round corners.
  final bool alone;
  const ScheduledMessagesBar(this.room, {super.key, this.alone = false});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SCommScheduledSend.changes,
    builder: (context, _, _) {
      final messages = SCommScheduledSend.forRoom(room);
      if (messages.isEmpty) return const SizedBox.shrink();
      final colors = Theme.of(context).colorScheme;
      final refused = messages.any((m) => m.refused);
      return Material(
        color: refused ? colors.errorContainer : colors.surfaceContainer,
        borderRadius: alone ? BorderRadius.circular(32) : null,
        clipBehavior: alone ? Clip.hardEdge : Clip.none,
        child: ListTile(
          dense: true,
          textColor: refused ? colors.onErrorContainer : null,
          iconColor: refused ? colors.onErrorContainer : colors.primary,
          leading: Icon(
            refused ? Icons.error_outline : Icons.schedule_send_outlined,
          ),
          title: Text(
            refused
                ? "A scheduled message couldn't be sent"
                : messages.length == 1
                ? 'Scheduled: ${_when(context, messages.first.sendAt)}'
                : '${messages.length} scheduled messages, the first '
                      '${_when(context, messages.first.sendAt)}',
          ),
          trailing: const Icon(Icons.chevron_right_outlined),
          onTap: () => showAdaptiveBottomSheet<void>(
            context: context,
            builder: (_) => _ScheduledMessagesSheet(room),
          ),
        ),
      );
    },
  );
}

/// Whether a message may be sent although the bubble it was written in is gone.
Future<bool> _confirmWithoutBubble(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.lock_open_outlined),
        title: const Text('No longer secure'),
        content: const Text(
          'The Go Secure bubble you wrote this in is gone. Whoever can read '
          'this chat when it is sent will be able to read it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(L10n.of(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Send it anyway'),
          ),
        ],
      ).withLatinLetters(),
    ) ??
    false;

enum _Action { sendNow, time, text, delete }

class _ScheduledMessagesSheet extends StatelessWidget {
  final Room room;
  const _ScheduledMessagesSheet(this.room);

  Future<void> _run(
    BuildContext context,
    ScheduledMessage message,
    _Action action,
  ) async {
    final outside = message.bubbleGone && action != _Action.delete;
    if (outside) {
      if (!await _confirmWithoutBubble(context) || !context.mounted) return;
      message = message.withoutBubble();
    }
    Future<void> acknowledge() async {
      final thread = message.threadRoot;
      if (outside && thread != null) {
        await GoSecure.of(room.client).acknowledgeEnd(room.id, thread);
      }
    }

    ScheduledMessage? changed;
    switch (action) {
      case _Action.sendNow:
        await acknowledge();
        await SCommScheduledSend.sendNow(message);
      case _Action.delete:
        await SCommScheduledSend.remove(message.id);
      case _Action.time:
        final time = await _pickSendTime(context);
        if (time != null) changed = message.changed(sendAt: time);
      case _Action.text:
        final text = await showTextInputDialog(
          context: context,
          title: 'Edit scheduled message',
          initialText: message.text,
          okLabel: L10n.of(context).save,
          cancelLabel: L10n.of(context).cancel,
          minLines: 1,
          maxLines: 8,
          validator: (text) => text.trim().isEmpty
              ? 'Write something, or delete the message instead'
              : SCommScheduledSend.whyNot(text),
        );
        if (text != null) changed = message.changed(text: text);
    }
    if (changed == null) return;
    await acknowledge();
    // Its time may have come while the dialog was open.
    final waiting = SCommScheduledSend.forRoom(
      room,
    ).any((m) => m.id == message.id);
    if (waiting && SCommScheduledSend.sendingId != message.id) {
      await SCommScheduledSend.save(changed);
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That message was already sent')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SCommScheduledSend.changes,
    builder: (context, _, _) {
      final messages = SCommScheduledSend.forRoom(room);
      final error = Theme.of(context).colorScheme.error;
      return ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: const Text('Scheduled messages'),
            subtitle: Text(
              messages.isEmpty ? 'None left' : 'Only on this device',
            ),
            trailing: IconButton(
              tooltip: L10n.of(context).close,
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
          for (final message in messages)
            ListTile(
              key: ValueKey(message.id),
              title: Text(
                message.text,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: message.refused
                  ? Text(
                      message.bubbleGone
                          ? 'Held back: its Go Secure bubble is gone'
                          : 'The server refused it',
                      style: TextStyle(color: error),
                    )
                  : Text(
                      SCommScheduledSend.sendingId == message.id
                          ? 'Sending…'
                          : message.attempts > 0
                          ? 'Not sent yet, trying again '
                                '${_when(context, message.due)}'
                          : _capitalized(_when(context, message.sendAt)),
                    ),
              trailing: PopupMenuButton<_Action>(
                useRootNavigator: true,
                enabled: SCommScheduledSend.sendingId != message.id,
                onSelected: (action) => _run(context, message, action),
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: _Action.sendNow,
                    child: Text('Send now'),
                  ),
                  const PopupMenuItem(
                    value: _Action.time,
                    child: Text('Change time'),
                  ),
                  const PopupMenuItem(
                    value: _Action.text,
                    child: Text('Edit text'),
                  ),
                  PopupMenuItem(
                    value: _Action.delete,
                    child: Text(L10n.of(context).delete),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// Above the chat list: messages for chats this account is no longer in,
/// which have no chat left to show them.
class LeftChatScheduledMessages extends StatelessWidget {
  final Client client;
  const LeftChatScheduledMessages(this.client, {super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SCommScheduledSend.changes,
    builder: (context, _, _) {
      final colors = Theme.of(context).colorScheme;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final message in SCommScheduledSend.forLeftRooms(client))
            Padding(
              key: ValueKey(message.id),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Material(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.hardEdge,
                child: ListTile(
                  textColor: colors.onErrorContainer,
                  iconColor: colors.onErrorContainer,
                  title: Text(
                    "Not sent: you're no longer in "
                    '${message.roomName ?? 'that chat'}',
                  ),
                  subtitle: Text(
                    message.text,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: L10n.of(context).copy,
                        icon: const Icon(Icons.copy_outlined),
                        onPressed: () => Clipboard.setData(
                          ClipboardData(text: message.text),
                        ),
                      ),
                      IconButton(
                        tooltip: L10n.of(context).delete,
                        icon: const Icon(Icons.delete_outlined),
                        onPressed: () => SCommScheduledSend.remove(message.id),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
