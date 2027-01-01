// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/events/chat_event.dart';
import 'package:fluffychat/s_comm/linux_notifications.dart';
import 'package:fluffychat/s_comm/nearby/nearby.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';
import 'package:timezone/timezone.dart' as tz;

/// A notification at a time you picked: about a message, an event, or just
/// something you wrote yourself.
class SCommReminder {
  final String id;

  /// Null for one you wrote yourself, which is in no chat.
  final String? clientName;
  final String? roomId;
  final String? eventId;

  final String title;
  final String text;
  final DateTime at;

  /// For an event: how long before it starts, so it can move along.
  final Duration? before;

  const SCommReminder({
    required this.id,
    this.clientName,
    this.roomId,
    this.eventId,
    required this.title,
    required this.text,
    required this.at,
    this.before,
  });

  factory SCommReminder.fromJson(Map<String, Object?> json) {
    final before = json['before'] as int?;
    return SCommReminder(
      id: json['id'] as String,
      clientName: json['client'] as String?,
      roomId: json['room'] as String?,
      eventId: json['event'] as String?,
      title: json['title'] as String,
      text: json['text'] as String,
      at: DateTime.fromMillisecondsSinceEpoch(json['at'] as int),
      before: before == null ? null : Duration(minutes: before),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'client': ?clientName,
    'room': ?roomId,
    'event': ?eventId,
    'title': title,
    'text': text,
    'at': at.millisecondsSinceEpoch,
    'before': ?before?.inMinutes,
  };

  SCommReminder changed({
    String? eventId,
    String? title,
    String? text,
    DateTime? at,
  }) => SCommReminder(
    id: id,
    clientName: clientName,
    roomId: roomId,
    eventId: eventId ?? this.eventId,
    title: title ?? this.title,
    text: text ?? this.text,
    at: at ?? this.at,
    before: before,
  );

  /// Never one of a chat's notifications, which come from hash codes: those
  /// go when the chat is read.
  int get notificationId => 0x40000000 | (id.hashCode & 0x3fffffff);
}

/// The reminders on this device. They stay out of account data, which the
/// homeserver's admins can read.
///
/// On Android the system's alarms show them, also while s-comm is closed and
/// after a restart. Elsewhere s-comm has to run, and shows what it missed when
/// it's opened.
abstract class SCommReminders {
  static const _prefix = 'top.ws42.scomm.reminder.';
  static const channelId = 'scomm_reminders';
  static const _system = MethodChannel('top.ws42.scomm/reminders');

  /// Goes up whenever a reminder is added, changed or gone.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  static final _notifications = FlutterLocalNotificationsPlugin();
  static Timer? _timer;
  static AppLifecycleListener? _lifecycle;
  static bool _wasOn = false;

  static List<SCommReminder> get all {
    final store = AppSettings.store;
    final reminders = <SCommReminder>[];
    for (final key in store.getKeys()) {
      if (!key.startsWith(_prefix)) continue;
      try {
        reminders.add(
          SCommReminder.fromJson(
            jsonDecode(store.getString(key)!) as Map<String, Object?>,
          ),
        );
      } catch (e, s) {
        Logs().w('Unreadable reminder', e, s);
      }
    }
    return reminders.sortedBy((reminder) => reminder.at);
  }

  static void start() {
    if (_lifecycle != null) return;
    _lifecycle = AppLifecycleListener(onResume: _look);
    _wasOn = sCommEventsOn;
    SCommSettings.changes.addListener(_settingsChanged);
    if (_wasOn) _setAll();
    _look();
  }

  static void _settingsChanged() {
    if (_wasOn == sCommEventsOn) return;
    _wasOn = sCommEventsOn;
    // Off means quiet. The reminders are kept, in case it's turned on again.
    _wasOn ? _setAll() : _cancelAll();
    _look();
  }

  static Future<void> _setAll() async {
    for (final reminder in all) {
      if (reminder.at.isAfter(DateTime.now())) await _set(reminder);
    }
  }

  static Future<void> _cancelAll() async {
    for (final reminder in all) {
      await _cancel(reminder);
    }
  }

  /// Adds [reminder], or replaces the one with its ID.
  static Future<void> save(SCommReminder reminder) async {
    await AppSettings.store.setString(
      '$_prefix${reminder.id}',
      jsonEncode(reminder.toJson()),
    );
    await _set(reminder);
    _changed();
  }

  static Future<void> remove(SCommReminder reminder) async {
    await _forget(reminder);
    await _cancel(reminder);
    _changed();
  }

  static Future<void> _forget(SCommReminder reminder) =>
      AppSettings.store.remove('$_prefix${reminder.id}');

  /// Forgets the reminders of an account that was signed out.
  static Future<void> removeForClient(String clientName) async {
    for (final reminder in all) {
      if (reminder.clientName == clientName) await remove(reminder);
    }
  }

  /// The event in [eventId] is now [event], or gone.
  static Future<void> eventChanged(String eventId, ChatEvent? event) async {
    for (final reminder in all) {
      if (reminder.eventId != eventId) continue;
      final before = reminder.before;
      if (event == null) {
        await remove(reminder);
      } else if (before != null) {
        final at = event.start.subtract(before);
        // Moved so close that its time has passed: say so now.
        final now = DateTime.now();
        await save(
          reminder.changed(
            title: event.title,
            text: textFor(event),
            at: at.isAfter(now) || event.start.isBefore(now)
                ? at
                : now.add(const Duration(seconds: 5)),
          ),
        );
      }
    }
  }

  /// The reminders of the event in [from] belong to the one in [to].
  static Future<void> eventMoved(String from, String to) async {
    for (final reminder in all) {
      if (reminder.eventId != from) continue;
      await save(reminder.changed(eventId: to));
    }
  }

  static String textFor(ChatEvent event) {
    String two(int number) => '$number'.padLeft(2, '0');
    final start = event.start;
    return [
      'Starts at ${two(start.hour)}:${two(start.minute)}',
      ?event.place,
    ].join(' · ');
  }

  static void _changed() {
    changes.value++;
    _look();
  }

  /// Shows what is due, and waits for the next one.
  static Future<void> _look() async {
    _timer?.cancel();
    _timer = null;
    if (_lifecycle == null || !sCommEventsOn) return;
    final now = DateTime.now();
    final due = all.where((reminder) => !reminder.at.isAfter(now)).toList();
    final waiting = due.isEmpty ? const <int>{} : await _waiting();
    for (final reminder in due) {
      // On Android the system shows it, but not after a forced stop.
      final missing =
          !PlatformInfos.isAndroid || waiting.contains(reminder.notificationId);
      if (missing &&
          PlatformInfos.isAndroid &&
          now.difference(reminder.at) < const Duration(minutes: 2)) {
        continue;
      }
      if (missing && !mayNotify) {
        // Kept until there's a page to show it on.
        if (!_showInApp(reminder)) continue;
        await _forget(reminder);
        continue;
      }
      await _forget(reminder);
      if (missing) {
        await _cancel(reminder);
        await _show(reminder);
      }
    }
    if (due.isNotEmpty) changes.value++;
    final next = all.firstOrNull?.at;
    if (next == null || _lifecycle == null) return;
    // Look again at least every 30 seconds: a long timer runs late when the
    // computer slept or its clock was changed.
    final wait = next.difference(DateTime.now());
    _timer?.cancel();
    _timer = Timer(
      wait.isNegative
          ? const Duration(seconds: 5)
          : wait < const Duration(seconds: 30)
          ? wait
          : const Duration(seconds: 30),
      _look,
    );
  }

  /// The notifications that Android still has to show.
  static Future<Set<int>> _waiting() async {
    if (!PlatformInfos.isAndroid) return const {};
    try {
      final requests = await _notifications.pendingNotificationRequests();
      return {for (final request in requests) request.id};
    } catch (e, s) {
      Logs().w('Unable to look at the reminders in Android', e, s);
      return const {};
    }
  }

  static NotificationDetails get _details => NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      'Reminders',
      icon: 'notifications_icon',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.reminder,
      visibility: SCommSettings.lockScreenContent.value
          ? NotificationVisibility.public
          : NotificationVisibility.private,
    ),
    linux: const LinuxNotificationDetails(),
    windows: const WindowsNotificationDetails(),
    web: const WebNotificationDetails(),
  );

  /// Opens the chat when it's tapped, like a message's.
  /// One without a chat only opens s-comm.
  static String? _payload(SCommReminder reminder) => reminder.roomId == null
      ? null
      : FluffyChatPushPayload(
          reminder.clientName,
          reminder.roomId,
          reminder.eventId,
        ).toString();

  /// Has Android show it when it's time.
  static Future<void> _set(SCommReminder reminder) async {
    if (!PlatformInfos.isAndroid || !sCommEventsOn) return;
    // Android refuses these, which would leave the time it had before.
    if (!reminder.at.isAfter(DateTime.now())) return _cancel(reminder);
    Future<void> schedule(AndroidScheduleMode mode) =>
        _notifications.zonedSchedule(
          id: reminder.notificationId,
          title: reminder.title,
          body: reminder.text,
          scheduledDate: tz.TZDateTime.from(reminder.at, tz.UTC),
          notificationDetails: _details,
          androidScheduleMode: mode,
          payload: _payload(reminder),
        );
    try {
      try {
        await schedule(AndroidScheduleMode.exactAllowWhileIdle);
      } on PlatformException catch (e) {
        if (e.code != 'exact_alarms_not_permitted') rethrow;
        // Android 12 lets people take that away. It may be some minutes late.
        await schedule(AndroidScheduleMode.inexactAllowWhileIdle);
      }
    } catch (e, s) {
      Logs().e('Unable to set a reminder', e, s);
    }
  }

  static Future<void> _cancel(SCommReminder reminder) async {
    if (!PlatformInfos.isAndroid) return;
    try {
      await _notifications.cancel(id: reminder.notificationId);
    } catch (e, s) {
      Logs().w('Unable to cancel a reminder', e, s);
    }
  }

  /// Whether the browser lets s-comm show notifications. Elsewhere there's
  /// no asking right now, so it's true.
  static bool get mayNotify =>
      !kIsWeb ||
      WebFlutterLocalNotificationsPlugin().permissionStatus == .granted;

  /// Instead of a notification, where there can't be any. Returns whether
  /// there was a page for it.
  static bool _showInApp(SCommReminder reminder) {
    final context =
        FluffyChatApp.router.routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return false;
    unawaited(
      showOkAlertDialog(
        context: context,
        title: reminder.title,
        message: reminder.text,
      ),
    );
    return true;
  }

  static Future<void> _show(SCommReminder reminder) async {
    try {
      await _notifications.show(
        id: reminder.notificationId,
        title: reminder.title,
        body: await sCommNotificationBody(reminder.text),
        notificationDetails: _details,
        payload: _payload(reminder),
      );
    } catch (e, s) {
      Logs().w('Unable to show a reminder', e, s);
    }
  }

  /// Sets an alarm in Android's clock app, which only knows the time of day.
  /// Returns whether there was a clock app for it.
  static Future<bool> setAlarm(DateTime at, String title) async =>
      await _system.invokeMethod<bool>('setAlarm', {
        'hour': at.hour,
        'minute': at.minute,
        'title': title,
      }) ??
      false;

  /// Whether an alarm for [at] would ring on the right day.
  static bool canSetAlarm(DateTime at) {
    final wait = at.difference(DateTime.now());
    return PlatformInfos.isAndroid &&
        wait > const Duration(minutes: 1) &&
        wait < const Duration(hours: 23, minutes: 59);
  }

  /// Opens Android's calendar with [event] filled in, to save there. Returns
  /// whether there was a calendar app for it.
  static Future<bool> addToCalendar(ChatEvent event) async =>
      await _system.invokeMethod<bool>('addToCalendar', {
        'title': event.title,
        'start': event.start.millisecondsSinceEpoch,
        'place': event.place,
        'notes': event.notes,
      }) ??
      false;

  /// Removes every notification when all is read, but not the reminders, set
  /// or showing, nor those of chats over Bluetooth: FluffyChat's cancelAll
  /// would take those too.
  static Future<void> cancelOtherNotifications(
    FlutterLocalNotificationsPlugin plugin,
  ) async {
    if (!PlatformInfos.isAndroid ||
        !sCommEventsOn && !SCommSettings.nearby.value) {
      return plugin.cancelAll();
    }
    for (final notification in await plugin.getActiveNotifications()) {
      final id = notification.id;
      if (id == null ||
          notification.channelId == channelId ||
          notification.channelId == SCommNearby.channelId) {
        continue;
      }
      await plugin.cancel(id: id, tag: notification.tag);
    }
  }

  @visibleForTesting
  static void stop() {
    _timer?.cancel();
    _timer = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    SCommSettings.changes.removeListener(_settingsChanged);
  }
}
