// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/push_awake.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

/// When a push's message can't be decrypted in time, because its key
/// hasn't reached the phone yet, the notification only says that there is
/// a new message. This keeps the encrypted message and tries again: right
/// away once the sync that may carry the key is done, after asking the key
/// backup for it once more, and after every later sync (the next push, or
/// opening the app). Once it decrypts, the notification shows the real
/// message in the placeholder's place, without a second sound.
///
/// Only while s-comm keeps running: after Android ends the app, the
/// placeholder stays until the chat is read.
abstract class SCommLateDecryption {
  static const _giveUpAfter = Duration(hours: 12);
  static const _syncWait = Duration(seconds: 20);

  static final _pending = <String, _Pending>{};
  static final _listening = <Client, StreamSubscription<SyncUpdate>>{};

  /// Starts watching [encrypted], whose notification shows a placeholder.
  /// [show] updates the notification with the decrypted message.
  static void watch(
    Event encrypted, {
    required FlutterLocalNotificationsPlugin plugin,
    required int notificationId,
    required Future<void> Function(Event decrypted) show,
  }) {
    if (!PlatformInfos.isAndroid) return;
    final client = encrypted.room.client;
    if (client.encryption == null) return;
    final pending = _Pending(encrypted, plugin, notificationId, show);
    _pending['${client.clientName}|${encrypted.eventId}'] = pending;
    _listening[client] ??= client.onSync.stream.listen(
      (_) => _retryAll(client),
    );
    unawaited(_tryNow(pending));
  }

  static Future<void> _tryNow(_Pending pending) =>
      SCommPushAwake.during(() => _tryNowAwake(pending));

  static Future<void> _tryNowAwake(_Pending pending) async {
    final encrypted = pending.encrypted;
    final client = encrypted.room.client;
    await _waitForSync(client);
    if (await _try(pending)) return;

    final sessionId = encrypted.content.tryGet<String>('session_id');
    final encryption = client.encryption;
    if (sessionId == null || encryption == null) return;
    try {
      // It may have reached the key backup since. Not a request to the
      // room's devices: in a big room that's a lot of messages, and the
      // sender's device sends the key by itself.
      await encryption.keyManager
          .request(
            encrypted.room,
            sessionId,
            encrypted.content.tryGet<String>('sender_key'),
            onlineKeyBackupOnly: true,
          )
          .timeout(_syncWait);
    } catch (e, s) {
      Logs().w('[SCommLateDecryption] Unable to ask the key backup', e, s);
    }
    if (await _try(pending)) return;
    await _waitForSync(client);
    await _try(pending);
  }

  static Future<void> _waitForSync(Client client) async {
    // Not a whole first sync, just for this.
    if (client.prevBatch == null) return;
    await client
        .oneShotSync()
        .timeout(_syncWait)
        .catchError((Object e) => Logs().v('[SCommLateDecryption] sync: $e'));
  }

  /// Whether the chat with [roomId] is open on screen: its notification is
  /// about to go, and needs no update.
  static bool _isOpen(String roomId) {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return false;
    }
    final path = FluffyChatApp.router.routeInformationProvider.value.uri.path;
    return path.startsWith('/rooms/') && path.split('/')[2] == roomId;
  }

  static void _retryAll(Client client) {
    for (final pending in _pending.values.toList()) {
      if (pending.encrypted.room.client == client) unawaited(_try(pending));
    }
  }

  /// Whether [pending] is finished with: shown, or no longer needed.
  static Future<bool> _try(_Pending pending) async {
    if (pending.busy) return false;
    pending.busy = true;
    try {
      if (!_pending.containsValue(pending)) return true;
      final expired = DateTime.now().difference(pending.since) > _giveUpAfter;
      if (expired ||
          _isOpen(pending.encrypted.room.id) ||
          !await pending.stillShown()) {
        _forget(pending);
        return true;
      }
      final encryption = pending.encrypted.room.client.encryption;
      if (encryption == null) return false;
      final decrypted = await encryption.decryptRoomEvent(pending.encrypted);
      if (decrypted.type == EventTypes.Encrypted) {
        // The key is known but this message can't be read with it: no point
        // in trying again.
        if (decrypted.content['can_request_session'] != true) {
          _forget(pending);
          return true;
        }
        return false;
      }
      _forget(pending);
      Logs().i('[SCommLateDecryption] Decrypted after the notification.');
      await pending.show(decrypted);
      return true;
    } catch (e, s) {
      Logs().w('[SCommLateDecryption] Unable to update the notification', e, s);
      _forget(pending);
      return true;
    } finally {
      pending.busy = false;
    }
  }

  static void _forget(_Pending pending) {
    _pending.removeWhere((_, value) => identical(value, pending));
    final client = pending.encrypted.room.client;
    if (_pending.values.every((p) => p.encrypted.room.client != client)) {
      _listening.remove(client)?.cancel();
    }
  }
}

class _Pending {
  final Event encrypted;
  final FlutterLocalNotificationsPlugin plugin;
  final int notificationId;
  final Future<void> Function(Event decrypted) show;
  final since = DateTime.now();
  bool busy = false;

  _Pending(this.encrypted, this.plugin, this.notificationId, this.show);

  Future<bool> stillShown() async => (await plugin.getActiveNotifications())
      .any((n) => n.id == notificationId);
}

/// Puts [message] in the place of the placeholder for [encrypted] in
/// [messages], the messages a notification shows. Returns false, changing
/// nothing, if the placeholder isn't there (any more).
bool sCommReplacePlaceholder(
  List<Message>? messages,
  Event encrypted,
  Message? message,
) {
  if (messages == null) return false;
  final at = encrypted.originServerTs.millisecondsSinceEpoch;
  final index = messages.indexWhere(
    (m) =>
        m.timestamp.millisecondsSinceEpoch == at &&
        m.person?.key == encrypted.senderId,
  );
  if (index == -1) return false;
  if (message == null) {
    messages.removeAt(index);
  } else {
    messages[index] = message;
  }
  return true;
}

/// For a decrypted message that turns out to need no notification (an edit
/// or a reaction, say): takes its placeholder away when it is all the
/// notification shows. Next to other messages it stays until the chat is
/// read. Returns whether it took the notification away.
Future<bool> sCommDropLonePlaceholder(
  FlutterLocalNotificationsPlugin plugin,
  int notificationId,
  Event decrypted,
) async {
  if (!PlatformInfos.isAndroid) return false;
  final style = await AndroidFlutterLocalNotificationsPlugin()
      .getActiveNotificationMessagingStyle(id: notificationId);
  final messages = style?.messages?.toList();
  if (messages == null || messages.length != 1) return false;
  if (!sCommReplacePlaceholder(messages, decrypted, null)) return false;
  await plugin.cancel(id: notificationId);
  return true;
}

/// For a push that failed: the chat's notification so far, with [text] from
/// [sender] added, instead of only [text]. Null when there is none.
Future<MessagingStyleInformation?> sCommKeepConversation(
  int notificationId,
  String sender,
  String text,
) async {
  if (!PlatformInfos.isAndroid) return null;
  try {
    final style = await AndroidFlutterLocalNotificationsPlugin()
        .getActiveNotificationMessagingStyle(id: notificationId);
    final messages = style?.messages;
    if (style == null || messages == null || messages.isEmpty) return null;
    return MessagingStyleInformation(
      style.person,
      conversationTitle: style.conversationTitle,
      // Android doesn't say; only group chats have a title here.
      groupConversation:
          style.groupConversation ?? style.conversationTitle != null,
      messages: [
        ...messages,
        Message(text, DateTime.now(), Person(name: sender, key: 's-comm')),
      ],
    );
  } catch (e, s) {
    Logs().w('Unable to read the shown notification', e, s);
    return null;
  }
}
