// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/go_secure/phrases.dart';
import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/system_l10n.dart';
import 'package:fluffychat/s_comm/timed_mute.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/start_push_foreground_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

/// A message waiting on this device for its time to come.
class ScheduledMessage {
  /// Also the transaction ID of every attempt, so the server drops a repeat
  /// of a message it already has.
  final String id;
  final String clientName;
  final String roomId;

  /// To say where it was going once this account has left the room.
  final String? roomName;
  final String text;
  final DateTime sendAt;
  final String? replyTo;
  final String? threadRoot;
  final String? threadLast;

  /// The people in the Go Secure bubble it was written in: nobody else may
  /// read it. Null if there was none.
  final Set<String>? bubble;

  /// When to try again, once an attempt has failed.
  final DateTime? retryAt;
  final int attempts;

  /// The server refused it, or this account is no longer in the room, so it
  /// waits for the user instead.
  final bool refused;

  /// It was [refused] because that [bubble] is gone, or its key.
  final bool bubbleGone;

  const ScheduledMessage({
    required this.id,
    required this.clientName,
    required this.roomId,
    this.roomName,
    required this.text,
    required this.sendAt,
    this.replyTo,
    this.threadRoot,
    this.threadLast,
    this.bubble,
    this.retryAt,
    this.attempts = 0,
    this.refused = false,
    this.bubbleGone = false,
  });

  DateTime get due => retryAt ?? sendAt;

  /// The same message with another text or time, and a clean slate.
  ScheduledMessage changed({String? text, DateTime? sendAt}) =>
      ScheduledMessage(
        id: id,
        clientName: clientName,
        roomId: roomId,
        roomName: roomName,
        text: text ?? this.text,
        sendAt: sendAt ?? this.sendAt,
        replyTo: replyTo,
        threadRoot: threadRoot,
        threadLast: threadLast,
        bubble: bubble,
      );

  /// The same message, for whoever can read the chat by the time it's sent.
  ScheduledMessage withoutBubble() => ScheduledMessage(
    id: id,
    clientName: clientName,
    roomId: roomId,
    roomName: roomName,
    text: text,
    sendAt: sendAt,
    replyTo: replyTo,
    threadRoot: threadRoot,
    threadLast: threadLast,
    retryAt: retryAt,
    attempts: attempts,
    refused: refused,
    bubbleGone: bubbleGone,
  );

  ScheduledMessage failed({
    required bool refused,
    required DateTime now,
    bool bubbleGone = false,
  }) => ScheduledMessage(
    id: id,
    clientName: clientName,
    roomId: roomId,
    roomName: roomName,
    text: text,
    sendAt: sendAt,
    replyTo: replyTo,
    threadRoot: threadRoot,
    threadLast: threadLast,
    bubble: bubble,
    // 1, 2, 4, 8 and then every 15 minutes.
    retryAt: now.add(Duration(minutes: min(1 << min(attempts, 4), 15))),
    attempts: attempts + 1,
    refused: refused,
    bubbleGone: bubbleGone,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'client': clientName,
    'room': roomId,
    'room_name': ?roomName,
    'text': text,
    'send_at': sendAt.millisecondsSinceEpoch,
    'reply_to': ?replyTo,
    'thread_root': ?threadRoot,
    'thread_last': ?threadLast,
    'retry_at': ?retryAt?.millisecondsSinceEpoch,
    'attempts': attempts,
    'refused': refused,
    'bubble': ?bubble?.toList(),
    'bubble_gone': bubbleGone,
  };

  factory ScheduledMessage.fromJson(Map<String, Object?> json) {
    final retryAt = json['retry_at'] as int?;
    return ScheduledMessage(
      id: json['id'] as String,
      clientName: json['client'] as String,
      roomId: json['room'] as String,
      roomName: json['room_name'] as String?,
      text: json['text'] as String,
      sendAt: DateTime.fromMillisecondsSinceEpoch(json['send_at'] as int),
      replyTo: json['reply_to'] as String?,
      threadRoot: json['thread_root'] as String?,
      threadLast: json['thread_last'] as String?,
      retryAt: retryAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(retryAt),
      attempts: json['attempts'] as int? ?? 0,
      refused: json['refused'] as bool? ?? false,
      bubble: (json['bubble'] as List?)?.cast<String>().toSet(),
      bubbleGone: json['bubble_gone'] as bool? ?? false,
    );
  }
}

class _NotInRoom implements Exception {
  const _NotInRoom();

  @override
  String toString() => 'No longer in the room';
}

/// Sends messages later, from this device: the server never knows about them
/// before they are sent.
///
/// While s-comm runs, a timer sends them. On Android an alarm also starts it
/// in the background (SCommScheduledSend.kt). Elsewhere, a message whose time
/// passed while s-comm was closed goes out when it is next opened.
abstract class SCommScheduledSend {
  static const _prefix = 'top.ws42.scomm.scheduled.';
  static const _channel = MethodChannel('top.ws42.scomm/scheduled_send');

  /// Bumped whenever a message is added, changed or gone.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  static List<Client> _clients = const [];
  static AppLifecycleListener? _lifecycle;
  static Timer? _timer;
  static DateTime? _alarm;
  static Future<void>? _running;

  /// The message being sent right now, which can't be changed any more.
  static String? sendingId;

  /// Commands that only write a message. Others act on the room or account,
  /// which nobody should have happen hours later.
  static final _command = RegExp(r'^/(\w+)');
  static bool canSchedule(String text) => whyNot(text) == null;

  /// Why [text] can't be sent later, or null if it can.
  static String? whyNot(String text) {
    final command = _command.firstMatch(text)?[1]?.toLowerCase();
    if (command != null && command != 'me' && command != 'plain') {
      return 'Of the / commands, only /me and /plain can be sent later';
    }
    // These too would do something hours later.
    if (GoSecurePhrases.isEnd(text) ||
        GoSecurePhrases.parseStart(text) != null) {
      return 'Going secure or insecure only works right away';
    }
    return null;
  }

  static void start(List<Client> clients) {
    _clients = clients;
    if (_lifecycle != null) return;
    _lifecycle = AppLifecycleListener(onResume: () => sendDue(retryNow: true));
    if (PlatformInfos.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'due') {
          await _onAlarm(startedApp: call.arguments == true);
        }
      });
    }
    sendDue(retryNow: true);
  }

  static List<ScheduledMessage> get _all {
    final store = AppSettings.store;
    final messages = <ScheduledMessage>[];
    for (final key in store.getKeys()) {
      if (!key.startsWith(_prefix)) continue;
      try {
        messages.add(
          ScheduledMessage.fromJson(jsonDecode(store.getString(key)!)),
        );
      } catch (e, s) {
        Logs().w('Unreadable scheduled message', e, s);
      }
    }
    return messages.sortedBy((m) => m.sendAt);
  }

  static List<ScheduledMessage> forRoom(Room room) => _all
      .where(
        (m) => m.clientName == room.client.clientName && m.roomId == room.id,
      )
      .toList();

  /// What couldn't be sent because [client] is no longer in the room, which
  /// leaves no chat to show it in.
  static List<ScheduledMessage> forLeftRooms(Client client) => _all
      .where(
        (m) =>
            m.refused &&
            m.clientName == client.clientName &&
            client.getRoomById(RoomId(m.roomId))?.membership != Membership.join,
      )
      .toList();

  static ScheduledMessage? _get(String id) =>
      _all.firstWhereOrNull((m) => m.id == id);

  /// Adds [message], or replaces the one with its ID.
  static Future<void> save(ScheduledMessage message) async {
    await AppSettings.store.setString(
      '$_prefix${message.id}',
      jsonEncode(message.toJson()),
    );
    _changed();
  }

  static Future<void> remove(String id) async {
    await AppSettings.store.remove('$_prefix$id');
    _changed();
  }

  /// Forgets the messages of an account that was signed out.
  static Future<void> removeForClient(String clientName) async {
    for (final message in _all.where((m) => m.clientName == clientName)) {
      await remove(message.id);
    }
  }

  static void _changed() {
    changes.value++;
    _arm();
  }

  static void _arm() {
    _timer?.cancel();
    _timer = null;
    // Not started, e.g. in tests. A run in progress arms when it is done.
    if (_lifecycle == null || _running != null) return;
    // Timed mutes need the same: something done here at a certain time.
    final next = [
      ..._all.where((m) => !m.refused).map((m) => m.due),
      ?SCommTimedMute.next(_clients),
    ].minOrNull;
    if (PlatformInfos.isAndroid && next != _alarm) {
      _alarm = next;
      _channel
          .invokeMethod<void>('setAlarm', next?.millisecondsSinceEpoch)
          .catchError(
            (Object e, StackTrace s) =>
                Logs().e('Unable to set the scheduled message alarm', e, s),
          );
    }
    if (next == null) return;
    // Look again at least every 30 seconds: a long timer runs late when the
    // computer slept or its clock was changed.
    final wait = next.difference(DateTime.now());
    _timer = Timer(
      wait.isNegative
          ? Duration.zero
          : wait < const Duration(seconds: 30)
          ? wait
          : const Duration(seconds: 30),
      sendDue,
    );
  }

  /// Sends everything whose time has come, and ends the timed mutes that are
  /// over. With [retryNow], also what waits
  /// for its next attempt.
  static Future<void> sendDue({bool retryNow = false}) => _running ??=
      Future.wait([
        _sendDue(retryNow),
        SCommTimedMute.endDue(_clients, retryNow: retryNow),
      ]).whenComplete(() {
        _running = null;
        _arm();
      });

  /// Sets the timer and alarm anew, after a change to a timed mute.
  static void rearm() => _arm();

  static Future<void> _sendDue(bool retryNow) async {
    // Always async, so that _running is set before it can complete.
    await Future<void>.value();
    if (_all.isEmpty) return;
    final tried = <String>{};
    while (true) {
      // Another tab may have sent or deleted some. Only in browsers: elsewhere
      // nothing else changes them, and reloading takes long enough to undo a
      // setting that is saved in the meantime.
      if (kIsWeb) await AppSettings.store.reload();
      final now = DateTime.now();
      final message = _all.firstWhereOrNull(
        (m) =>
            !m.refused &&
            !tried.contains(m.id) &&
            !(retryNow ? m.sendAt : m.due).isAfter(now),
      );
      if (message == null) return;
      tried.add(message.id);
      await _attempt(message);
    }
  }

  /// Sends one message now, whatever its time.
  static Future<void> sendNow(ScheduledMessage message) async {
    await save(message.changed(sendAt: DateTime.now()));
    await _running;
    await sendDue();
  }

  static Future<void> _attempt(ScheduledMessage message) async {
    sendingId = message.id;
    changes.value++;
    var sent = false;
    var refused = false;
    var bubbleGone = false;
    try {
      // The same transaction ID makes it safe to try again after a timeout,
      // even if this attempt still arrives.
      sent = await _send(message).timeout(const Duration(minutes: 2));
    } catch (e, s) {
      Logs().w('Unable to send a scheduled message', e, s);
      bubbleGone =
          e is GoSecureException &&
          (e.problem == GoSecureProblem.bubbleEnded ||
              e.problem == GoSecureProblem.keyLost);
      refused =
          e is GoSecureException ||
          e is _NotInRoom ||
          e is EventTooLarge ||
          (e is MatrixException && e.error == MatrixError.M_FORBIDDEN);
    } finally {
      sendingId = null;
    }
    if (sent) {
      await remove(message.id);
    } else if (_get(message.id) != null) {
      await save(
        message.failed(
          refused: refused,
          bubbleGone: bubbleGone,
          now: DateTime.now(),
        ),
      );
      if (refused) await _notifyRefused(message);
    }
  }

  /// Nobody may be looking at the chat when its message can't be sent.
  static Future<void> _notifyRefused(
    ScheduledMessage message, {
    int triesLeft = 5,
  }) async {
    if (kIsWeb &&
        WebFlutterLocalNotificationsPlugin().permissionStatus != .granted) {
      return;
    }
    try {
      final l10n = await sCommSystemL10n();
      final room = _clients
          .firstWhereOrNull((c) => c.clientName == message.clientName)
          ?.getRoomById(RoomId(message.roomId));
      await FlutterLocalNotificationsPlugin().show(
        id: message.id.hashCode & 0x7fffffff,
        title:
            room?.sCommDisplayname(MatrixLocals(l10n)) ??
            message.roomName ??
            AppSettings.applicationName.value,
        body: "A scheduled message couldn't be sent",
        payload: FluffyChatPushPayload(
          message.clientName,
          message.roomId,
          message.id,
        ).toString(),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            AppConfig.pushNotificationsChannelId,
            l10n.incomingMessages,
            importance: Importance.high,
            priority: Priority.high,
          ),
          linux: const LinuxNotificationDetails(),
          windows: const WindowsNotificationDetails(),
          web: const WebNotificationDetails(),
        ),
      );
    } catch (e, s) {
      if (triesLeft > 0) {
        // Right after the start, notifications aren't set up yet.
        Timer(
          const Duration(seconds: 2),
          () => _notifyRefused(message, triesLeft: triesLeft - 1),
        );
        return;
      }
      Logs().w('Unable to notify about a scheduled message', e, s);
    }
  }

  static Future<bool> _send(ScheduledMessage message) async {
    final client = _clients.firstWhereOrNull(
      (c) => c.clientName == message.clientName,
    );
    if (client == null || !client.isLogged()) return false;
    await client.roomsLoading;
    await client.accountDataLoading;
    await client.userDeviceKeysLoading;
    if (PlatformInfos.isMobile &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      // A phone in the background doesn't sync. Catch up first, so people
      // who joined meanwhile get the key to read the message.
      try {
        await client.oneShotSync().timeout(const Duration(seconds: 10));
      } catch (e, s) {
        Logs().w('Unable to sync before a scheduled message', e, s);
      }
    }
    final room = client.getRoomById(RoomId(message.roomId));
    if (room == null || room.membership != Membership.join) {
      // Joined on another device, but not synced here yet? Then try again.
      final joined = await client.getJoinedRooms();
      if (joined.any((id) => id == message.roomId)) return false;
      throw const _NotInRoom();
    }

    final replyTo = message.replyTo;
    final threadRoot = message.threadRoot;
    final threadLast = message.threadLast;
    final command = _command.firstMatch(message.text)?[1]?.toLowerCase();
    final text = command == null
        ? message.text
        : message.text.substring(command.length + 1).trimLeft();
    final inReplyTo = replyTo == null
        ? null
        : await room.getEventById(EventId(replyTo));

    // Sealed if a Go Secure bubble is on. If it was written in one, only for
    // the people who were in that.
    final sealed = await GoSecure.of(client).seal(
      room,
      text,
      emote: command == 'me',
      inReplyTo: inReplyTo,
      onlyFor: message.bubble,
      thread: threadRoot,
    );
    if (sealed != null) {
      final eventId = await room.sendEvent(
        sealed,
        txid: message.id,
        inReplyTo: inReplyTo,
        threadRootEventId: threadRoot == null ? null : EventId(threadRoot),
        threadLastEventId: threadLast == null ? null : EventId(threadLast),
        displayPendingEvent: false,
      );
      return eventId != null;
    }
    if (command != 'plain') {
      final eventId = await SCommLinkPreviews.sendText(
        room,
        text,
        txid: message.id,
        msgtype: command == 'me' ? MessageTypes.Emote : MessageTypes.Text,
        inReplyTo: inReplyTo,
        threadRootEventId: threadRoot == null ? null : EventId(threadRoot),
        threadLastEventId: threadLast == null ? null : EventId(threadLast),
        // See below.
        displayPendingEvent: false,
      );
      return eventId != null;
    }
    final eventId = await room.sendTextEvent(
      text,
      txid: message.id,
      inReplyTo: inReplyTo,
      parseMarkdown: false,
      parseCommands: false,
      threadRootEventId: threadRoot == null ? null : EventId(threadRoot),
      threadLastEventId: threadLast == null ? null : EventId(threadLast),
      // It stays in the list of scheduled messages until it is sent, so a
      // failed attempt shouldn't be in the chat as well.
      displayPendingEvent: false,
    );
    return eventId != null;
  }

  /// Android's alarm went off, and started the app if it wasn't running.
  static Future<void> _onAlarm({required bool startedApp}) async {
    // The receiver set another alarm in case this fails, so set it anew.
    _alarm = DateTime(0);
    await ForegroundServices.startService('scheduled_send');
    try {
      await sendDue();
    } finally {
      await ForegroundServices.stopService('scheduled_send');
      // main() starts this one for a push, which would also stop it.
      if (startedApp) await ForegroundServices.stopService('background_push');
    }
  }

  @visibleForTesting
  static void stop() {
    _timer?.cancel();
    _timer = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    _clients = const [];
  }
}
