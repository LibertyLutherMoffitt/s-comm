// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/cards/card.dart';
import 'package:fluffychat/s_comm/events/chat_event.dart';
import 'package:fluffychat/s_comm/events/reminders.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/plain_preview.dart';
import 'package:fluffychat/s_comm/scheduled_send_ui.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

String get _where => PlatformInfos.isAndroid
    ? 'A notification on this phone, even with s-comm closed.'
    : 'A notification on this device, while s-comm runs. If it '
          "doesn't, you see it when you next open it.";

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Whether "Remind me" is offered for [event].
bool sCommCanRemind(Event event) =>
    sCommEventsOn && event.status.isSent && !event.redacted;

/// Asks when to be reminded of [event], a message in [timeline].
Future<void> sCommRemindOfMessage(
  BuildContext context,
  Event event,
  Timeline timeline,
) async {
  final shown = event.getDisplayEvent(timeline);
  final locals = MatrixLocals(L10n.of(context));
  final at = await sCommPickTime(context, title: 'Remind me', subtitle: _where);
  if (at == null || !context.mounted) return;
  // What's sealed stays sealed.
  final text = GoSecure.isSignal(shown)
      ? 'A Go Secure message'
      : sCommCardPreview(shown) ??
            shown.sCommPlain.calcLocalizedBody(
              locals,
              hideReply: true,
              hideEdit: true,
              plaintextBody: true,
            );
  await _save(
    context,
    SCommReminder(
      id: event.room.client.generateUniqueTransactionId(),
      clientName: event.room.client.clientName,
      roomId: event.room.id,
      eventId: event.eventId,
      title: 'Reminder · ${event.room.sCommDisplayname(locals)}',
      text: text.characters.take(300).toString(),
      at: at,
    ),
  );
}

/// Asks what to be reminded of, and when. It isn't sent anywhere.
Future<void> sCommNewReminder(BuildContext context) async {
  final text = await showTextInputDialog(
    context: context,
    title: 'New reminder',
    hintText: 'What to remind you of',
    okLabel: 'Next',
    cancelLabel: 'Cancel',
    maxLength: 300,
  );
  if (text == null || text.trim().isEmpty || !context.mounted) return;
  final at = await sCommPickTime(context, title: 'Remind me', subtitle: _where);
  if (at == null || !context.mounted) return;
  await _save(
    context,
    SCommReminder(
      id: 'own.${DateTime.now().microsecondsSinceEpoch}',
      title: 'Reminder',
      text: text.trim(),
      at: at,
    ),
  );
}

Future<void> _save(BuildContext context, SCommReminder reminder) async {
  // Android and browsers ask the first time.
  var allowed = true;
  if (kIsWeb) {
    await WebFlutterLocalNotificationsPlugin().requestNotificationsPermission();
  } else if (PlatformInfos.isAndroid) {
    final answer = await FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
    allowed = answer ?? true;
  }
  allowed = allowed && SCommReminders.mayNotify;
  await SCommReminders.save(reminder);
  if (!context.mounted) return;
  final set = 'Reminder set for ${sCommWhen(context, reminder.at)}';
  _say(
    context,
    allowed
        ? set
        : PlatformInfos.isAndroid
        ? "$set. Notifications are off for s-comm in Android's settings, so "
              "you won't see it until you turn them on."
        : '$set. Your browser blocks notifications from s-comm, so it only '
              'shows here, while s-comm is open.',
  );
}

/// Asks when to be reminded of [about], the event in the message [event].
/// On Android also offers the clock app and the calendar.
Future<void> sCommRemindOfEvent(
  BuildContext context,
  Event event,
  ChatEvent about,
) async {
  final now = DateTime.now();
  final choices = [
    for (final (before, label) in const [
      (Duration.zero, 'When it starts'),
      (Duration(minutes: 10), '10 minutes before'),
      (Duration(hours: 1), '1 hour before'),
      (Duration(days: 1), '1 day before'),
    ])
      if (about.start.subtract(before).isAfter(now)) (before, label),
  ];
  final picked = await showAdaptiveBottomSheet<Future<void> Function()>(
    context: context,
    builder: (sheet) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: const Text('Remind me'), subtitle: Text(_where)),
          for (final (before, label) in choices)
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: Text(label),
              onTap: () => Navigator.of(sheet).pop(
                () => _save(
                  context,
                  SCommReminder(
                    // One for each choice, so tapping twice changes nothing.
                    id: '${event.eventId}.${before.inMinutes}',
                    clientName: event.room.client.clientName,
                    roomId: event.room.id,
                    eventId: event.eventId,
                    title: about.title,
                    text: SCommReminders.textFor(about),
                    at: about.start.subtract(before),
                    before: before,
                  ),
                ),
              ),
            ),
          if (SCommReminders.canSetAlarm(about.start))
            ListTile(
              leading: const Icon(Icons.alarm_outlined),
              title: const Text('Alarm when it starts'),
              subtitle: const Text(
                "In your clock app. It won't move if the event does.",
              ),
              onTap: () => Navigator.of(sheet).pop(
                () => _system(
                  context,
                  () => SCommReminders.setAlarm(about.start, about.title),
                  missing: "There's no clock app that takes alarms",
                ),
              ),
            ),
          if (PlatformInfos.isAndroid)
            ListTile(
              leading: const Icon(Icons.event_outlined),
              title: const Text('Add to your calendar'),
              onTap: () => Navigator.of(sheet).pop(
                () => _system(
                  context,
                  () => SCommReminders.addToCalendar(about),
                  missing: "There's no calendar app that takes events",
                ),
              ),
            ),
        ],
      ),
    ),
  );
  if (picked != null && context.mounted) await picked();
}

Future<void> _system(
  BuildContext context,
  Future<bool> Function() open, {
  required String missing,
}) async {
  var opened = false;
  try {
    opened = await open();
  } on PlatformException catch (e, s) {
    Logs().w("Android didn't take an alarm or event", e, s);
  }
  if (!opened && context.mounted) _say(context, missing);
}
