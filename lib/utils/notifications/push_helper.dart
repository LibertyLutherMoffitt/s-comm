// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/branding.dart';
import 'package:fluffychat/s_comm/call_ring.dart';
import 'package:fluffychat/s_comm/events/reminders.dart';
import 'package:fluffychat/s_comm/late_decryption.dart';
import 'package:fluffychat/s_comm/live_messages/live_message.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/notification_hooks/notification_hook.dart';
import 'package:fluffychat/s_comm/plain_preview.dart';
import 'package:fluffychat/s_comm/push_awake.dart';
import 'package:fluffychat/s_comm/reply_thumbnail.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/system_l10n.dart';
import 'package:fluffychat/utils/client_manager.dart';
import 'package:fluffychat/utils/matrix_live_kit_calls/matrix_live_kit_call.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/notifications/call_kit_params.dart';
import 'package:fluffychat/utils/notifications/cancel_notifications_on_sync.dart';
import 'package:fluffychat/utils/notifications/notification_avatar_extension.dart';
import 'package:fluffychat/utils/notifications/notification_background_handler.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/utils/start_push_foreground_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_new_badger/flutter_new_badger.dart';
import 'package:flutter_shortcuts_new/flutter_shortcuts_new.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' hide Result;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';

final Map<String, DateTime> lastReceivedPushNotification = {};

final _pushLock = Lock();

Future<void> pushHelper(
  PushNotification notification, {
  List<Client>? clients,
  L10n? l10n,
  String? activeRoomId,
  required FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin,
  // s-comm: the message of an earlier push, decrypted since. See
  // SCommLateDecryption.
  Event? sCommDecrypted,
}) async {
  l10n ??= await sCommSystemL10n();

  // s-comm: or Android may freeze the app halfway through.
  await SCommPushAwake.hold();
  try {
    await _pushLock.synchronized(
      () => _tryPushHelper(
        notification,
        clients: clients,
        l10n: l10n,
        activeRoomId: activeRoomId,
        flutterLocalNotificationsPlugin: flutterLocalNotificationsPlugin,
        sCommDecrypted: sCommDecrypted,
      ).timeout(const Duration(seconds: 30)),
    );
  } catch (e, s) {
    if (e.toString() == 'Exception: Client is not logged in.') {
      Logs().w('Ignore push notification, when not logged in', e);
      return;
    }
    // Event was redacted or is not accessible anymore.
    if (e.toString() ==
        'Exception: Unable to find event for this push notification!') {
      Logs().w('Ignore push notification for unavailable event', e);
      return;
    }
    if (PlatformInfos.isAndroid &&
        e is! TimeoutException &&
        e is! IOException &&
        e is! http.ClientException &&
        e is! MatrixException) {
      Logs().e('Push Helper has crashed! Writing into temporary file...', e, s);
      final store = await SharedPreferences.getInstance();
      await store.setStringList(AppConfig.pushHelperCrashReportKey, [
        e.toString(),
        s.toString(),
      ]);
    }

    // s-comm: not over a notification that's fine as it is.
    if (notification.roomId != null && sCommDecrypted == null) {
      await flutterLocalNotificationsPlugin.show(
        id: notification.notificationId,
        title: brand(l10n.newMessageInFluffyChat),
        body: l10n.openAppToReadMessages,
        notificationDetails: NotificationDetails(
          iOS: DarwinNotificationDetails(
            sound: 'notification.caf',
            threadIdentifier:
                '${notification.clientName}_${notification.roomId}',
            categoryIdentifier: 'message',
          ),
          android: AndroidNotificationDetails(
            AppConfig.pushNotificationsChannelId,
            l10n.incomingMessages,
            number: notification.unreadCount,
            ticker: l10n.unreadChatsInApp(
              AppSettings.applicationName.value,
              (notification.unreadCount ?? 0).toString(),
            ),
            importance: Importance.high,
            priority: Priority.max,
            shortcutId: notification.roomId,
            category: AndroidNotificationCategory.message,
            groupKey: notification.clientName,
            visibility: _lockScreenVisibility,
            // s-comm: keep the messages shown for this chat so far.
            styleInformation: await sCommKeepConversation(
              notification.notificationId,
              brand(l10n.newMessageInFluffyChat),
              l10n.openAppToReadMessages,
            ),
          ),
        ),
      );
    }
    if (e is TimeoutException ||
        e is IOException ||
        e is http.ClientException) {
      return;
    }
    rethrow;
  } finally {
    if (!_pushLock.locked) ForegroundServices.stopService('background_push');
    await SCommPushAwake.release(); // s-comm
  }
}

Future<void> _tryPushHelper(
  PushNotification notification, {
  List<Client>? clients,
  L10n? l10n,
  String? activeRoomId,
  required FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin,
  Event? sCommDecrypted,
}) async {
  final isBackgroundMessage = clients == null;
  Logs().v(
    'Push helper has been started (background=$isBackgroundMessage).',
    notification.toJson(),
  );

  final clientName = notification.clientName;
  final store = await AppSettings.init();
  // s-comm: this isolate can outlive changes made to the settings in the app.
  if (isBackgroundMessage) await store.reload();

  final client = clientName == null
      ? (clients?.first ??
            (await ClientManager.getClients(
              initialize: false,
              store: store,
            )).first)
      : (clients?.firstWhereOrNull(
              (client) => client.clientName == clientName,
            ) ??
            await ClientManager.createClient(clientName, store));

  // s-comm: not when only showing an earlier push again.
  if (sCommDecrypted == null) {
    lastReceivedPushNotification[client.clientName] = DateTime.now();
  }

  l10n ??= await sCommSystemL10n();

  Logs().v('Load event...');
  var event =
      sCommDecrypted ?? // s-comm
      await client.getEventByPushNotification(
        notification,
        storeInDatabase: false,
      );
  // s-comm: to decrypt again, should the key come late.
  final sCommEncrypted = event?.type == EventTypes.Encrypted ? event : null;
  if (event != null && event.type == EventTypes.Encrypted) {
    event = await _retryDecryption(client, event);
  }

  // s-comm: the push's count is old by now.
  if (sCommDecrypted == null) updateAppBadge(notification.unreadCount ?? 0);

  if (event == null) {
    Logs().v('Notification is a clearing indicator.');
    if (client.syncPending) return;
    if (clients?.length == 1 && (notification.unreadCount == 0)) {
      // s-comm: all but the reminders.
      await SCommReminders.cancelOtherNotifications(
        flutterLocalNotificationsPlugin,
      );
    } else {
      // Make sure client is fully loaded and synced before dismiss notifications:
      await client.roomsLoading;
      await client
          .oneShotSync()
          .timeout(const Duration(seconds: 8))
          .catchError((_) => null);
      await cancelNotificationsOnSync(
        client.onSync.value!,
        clientName!,
        client.userID!,
        l10n,
        flutterLocalNotificationsPlugin,
      );
    }
    return;
  }

  Logs().v('Push helper got notification event of type ${event.type}.');

  if (!client.pushruleEvaluator.match(event).notify) {
    Logs().i('Push helper: filtered by client-side push rules.');
    // s-comm: an edit or reaction, say: no placeholder for it then.
    if (sCommDecrypted != null) {
      await _sCommDropPlaceholder(
        notification,
        client.clientName,
        sCommDecrypted,
        l10n,
        flutterLocalNotificationsPlugin,
      );
    }
    return;
  }

  if (event.type == RtcNotificationContent.eventType &&
      event.tryParseRtcNotificationContent()?.notificationType == .ring &&
      PlatformInfos.isMobile &&
      // s-comm: not for a call from while the phone was out of reach.
      (sCommDecrypted != null || SCommCallRing.isRecent(event))) {
    // s-comm: no ringing for a call that may be long over.
    if (sCommDecrypted != null) {
      await _sCommDropPlaceholder(
        notification,
        client.clientName,
        sCommDecrypted,
        l10n,
        flutterLocalNotificationsPlugin,
      );
      return;
    }
    showIncomingCall(event, l10n);
    return;
  }

  if (notification.roomId != null &&
      activeRoomId == notification.roomId &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
    Logs().v('Room is in foreground. Stop push helper here.');
    return;
  }

  final matrixLocals = MatrixLocals(l10n);

  final roomName = event.room.sCommDisplayname(matrixLocals);

  // s-comm: the user's notification hooks can change or hide the text.
  final originalBody =
      // s-comm: "Picture" (or its caption), not "🖼️ … sent a picture".
      LiveMessages.previewOf(event) ??
      sCommPictureLabel(event) ??
      // Calculate the body
      (event.type == EventTypes.Encrypted
          ? brand(l10n.newMessageInFluffyChat)
          : event.sCommPlain.calcLocalizedBody(
              matrixLocals,
              plaintextBody: true,
              hideReply: true,
              hideEdit: true,
              // s-comm: sCommPlain does what removeMarkdown did.
            ));
  final hooked = applyNotificationHooks(event, (
    title: roomName,
    sender: event.senderFromMemoryOrFallback.sCommName,
    body: originalBody,
  ));
  if (hooked == null) {
    Logs().i('Push helper: hidden by a notification hook.');
    // s-comm: nor its placeholder.
    if (sCommDecrypted != null) {
      await _sCommDropPlaceholder(
        notification,
        client.clientName,
        sCommDecrypted,
        l10n,
        flutterLocalNotificationsPlugin,
      );
    }
    return;
  }
  final (:title, sender: hookedSender, :body) = hooked;
  final titleChanged = title != roomName;

  // The person object for the android message style notification
  final avatar = event.room.avatar;
  final senderAvatar = event.room.isDirectChat
      ? avatar
      : event.senderFromMemoryOrFallback.avatarUrl;

  final ownUser = event.room.unsafeGetUserFromMemoryOrFallback(client.userID!);

  final userAvatarFile = await client.tryDownloadNotificationAvatar(
    ownUser.avatarUrl,
  );
  final roomAvatarFile = await client.tryDownloadNotificationAvatar(avatar);
  final senderAvatarFile = await client.tryDownloadNotificationAvatar(
    senderAvatar,
  );

  final id = '${client.clientName}_${notification.roomId}'.hashCode;

  // s-comm: Android always shows a name with the message.
  final senderName = hookedSender.isEmpty ? title : hookedSender;
  // Show notification

  final newMessage = Message(
    body,
    event.originServerTs,
    Person(
      bot: event.messageType == MessageTypes.Notice,
      key: event.senderId,
      name: senderName,
      icon: senderAvatarFile == null
          ? null
          : ByteArrayAndroidIcon(senderAvatarFile),
    ),
  );

  final messagingStyleInformation = PlatformInfos.isAndroid
      ? await AndroidFlutterLocalNotificationsPlugin()
            .getActiveNotificationMessagingStyle(id: id)
      : null;
  // s-comm: a late decryption replaces its placeholder, if still shown.
  if (sCommDecrypted != null) {
    if (!sCommReplacePlaceholder(
      messagingStyleInformation?.messages,
      sCommDecrypted,
      newMessage,
    )) {
      return;
    }
  } else {
    messagingStyleInformation?.messages?.add(newMessage);
  }

  final androidPlatformChannelSpecifics = AndroidNotificationDetails(
    AppConfig.pushNotificationsChannelId,
    l10n.incomingMessages,
    number: notification.unreadCount,
    category: AndroidNotificationCategory.message,
    // s-comm: Android shows the shortcut's name instead of our title.
    shortcutId: titleChanged ? null : event.room.id,
    styleInformation:
        // s-comm: on Android, the picture itself, unless a hook changed the
        // text: it may be there to keep what was sent off the screen. Not
        // in place of a placeholder either: newer messages may follow it.
        (body != originalBody || sCommDecrypted != null
            ? null
            : await sCommNotificationPictureStyle(
                event,
                title: event.room.isDirectChat && !titleChanged
                    ? senderName
                    : title,
                summary: event.room.isDirectChat || hookedSender.isEmpty
                    ? body
                    : l10n.senderMessage(senderName, body),
                senderAvatar: senderAvatarFile,
              )) ??
        MessagingStyleInformation(
          Person(
            name: ownUser.sCommName,
            icon: userAvatarFile == null
                ? null
                : ByteArrayAndroidIcon(userAvatarFile),
            key: event.room.client.userID,
          ),
          conversationTitle: event.room.isDirectChat && !titleChanged
              ? null
              : title,
          groupConversation: !event.room.isDirectChat,
          messages: messagingStyleInformation?.messages ?? [newMessage],
        ),
    ticker: event.room.isDirectChat
        ? body
        : l10n.senderMessage(senderName, body),
    importance: Importance.high,
    priority: Priority.max,
    groupKey: client.clientName,
    visibility: _lockScreenVisibility,
    // s-comm: a placeholder turning into the message makes no sound.
    silent: sCommDecrypted != null,
    onlyAlertOnce: sCommDecrypted != null,
    actions: switch (event.type) {
      EventTypes.Message ||
      EventTypes.Encrypted ||
      EventTypes.Sticker => <AndroidNotificationAction>[
        AndroidNotificationAction(
          FluffyChatNotificationActions.reply.name,
          l10n.reply,
          inputs: [AndroidNotificationActionInput(label: l10n.writeAMessage)],
          allowGeneratedReplies: true,
          semanticAction: SemanticAction.reply,
        ),
        AndroidNotificationAction(
          FluffyChatNotificationActions.markAsRead.name,
          l10n.markAsRead,
          semanticAction: SemanticAction.markAsRead,
        ),
        AndroidNotificationAction(
          FluffyChatNotificationActions.mute.name,
          l10n.mute,
          semanticAction: SemanticAction.mute,
        ),
      ],
      RtcNotificationContent.eventType => [
        AndroidNotificationAction(
          FluffyChatNotificationActions.enterCall.name,
          l10n.enterCall,
          semanticAction: SemanticAction.call,
        ),
      ],
      _ => null,
    },
  );
  final iOSAttachmentPath = PlatformInfos.isIOS
      ? await client.getIosNotificationAvatar(event.room.avatar)
      : null;
  final iOSPlatformChannelSpecifics = DarwinNotificationDetails(
    sound: 'notification.caf',
    threadIdentifier: '${notification.clientName}_${notification.roomId}',
    categoryIdentifier: 'message',
    attachments: iOSAttachmentPath == null
        ? null
        : [
            DarwinNotificationAttachment(
              iOSAttachmentPath,
              identifier: 'image',
            ),
          ],
  );
  final platformChannelSpecifics = NotificationDetails(
    android: androidPlatformChannelSpecifics,
    iOS: iOSPlatformChannelSpecifics,
  );

  if (PlatformInfos.isAndroid &&
      messagingStyleInformation == null &&
      !titleChanged) {
    await _setShortcut(event, l10n, title, roomAvatarFile);
  }

  final needsTitleAndBody = !PlatformInfos.isAndroid;

  await flutterLocalNotificationsPlugin.show(
    id: notification.notificationId,
    title: needsTitleAndBody ? title : null,
    body: needsTitleAndBody ? body : null,
    notificationDetails: platformChannelSpecifics,
    payload: FluffyChatPushPayload(
      client.clientName,
      event.room.id,
      event.eventId,
    ).toString(),
  );

  // Send summary notification on Android
  if (PlatformInfos.isAndroid) {
    await updateSummaryNotification(
      clientName: client.clientName,
      l10n: l10n,
      flutterLocalNotificationsPlugin: flutterLocalNotificationsPlugin,
    );
  }

  // s-comm: the placeholder becomes the message once its key arrives.
  if (sCommEncrypted != null &&
      sCommDecrypted == null &&
      event.type == EventTypes.Encrypted) {
    SCommLateDecryption.watch(
      sCommEncrypted,
      plugin: flutterLocalNotificationsPlugin,
      notificationId: notification.notificationId,
      show: (decrypted) => pushHelper(
        notification,
        clients: [client],
        l10n: l10n,
        flutterLocalNotificationsPlugin: flutterLocalNotificationsPlugin,
        sCommDecrypted: decrypted,
      ),
    );
  }
  Logs().v('Push helper has been completed!');
}

/// s-comm: see [sCommDropLonePlaceholder]. Without the chat's
/// notification, the group summary may have nothing left to sum up.
Future<void> _sCommDropPlaceholder(
  PushNotification notification,
  String clientName,
  Event decrypted,
  L10n l10n,
  FlutterLocalNotificationsPlugin plugin,
) async {
  if (await sCommDropLonePlaceholder(
    plugin,
    notification.notificationId,
    decrypted,
  )) {
    await updateSummaryNotification(
      clientName: clientName,
      l10n: l10n,
      flutterLocalNotificationsPlugin: plugin,
    );
  }
}

/// Megolm room keys often reach the device moments after the push that
/// announces the message. Before giving up on the text, process newly
/// arrived keys with a short sync, then ask the server-side key backup for
/// this one session key.
Future<Event> _retryDecryption(Client client, Event event) async {
  final encryption = client.encryption;
  if (encryption == null) return event;

  if (client.prevBatch != null) {
    Logs().v('Push helper: event still encrypted, syncing for room keys...');
    await client
        .oneShotSync()
        .timeout(const Duration(seconds: 5))
        .catchError((_) => null);
    final decrypted = await encryption.decryptRoomEvent(event);
    if (decrypted.type != EventTypes.Encrypted) return decrypted;
  }

  Logs().v('Push helper: trying the online key backup...');
  return encryption
      .decryptRoomEvent(event, waitForKeyBackupAndRetry: true)
      .timeout(const Duration(seconds: 8), onTimeout: () => event);
}

/// Whether notifications show their text on a locked screen. A privacy
/// choice, separate from whether the text could be decrypted.
NotificationVisibility get _lockScreenVisibility =>
    SCommSettings.lockScreenContent.value
    ? NotificationVisibility.public
    : NotificationVisibility.private;

void updateAppBadge(int unreadCount) {
  if (PlatformInfos.isAndroid || PlatformInfos.isMacOS || PlatformInfos.isIOS) {
    if (unreadCount == 0) {
      FlutterNewBadger.removeBadge();
    } else {
      FlutterNewBadger.setBadge(unreadCount);
    }
    return;
  }
}

Future<void> updateSummaryNotification({
  required FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin,
  required String clientName,
  required L10n l10n,
}) async {
  final activeNotifications =
      (await flutterLocalNotificationsPlugin.getActiveNotifications())
          .where((n) => n.groupKey == clientName && n.id != clientName.hashCode)
          .toList();

  if (activeNotifications.isEmpty) {
    await flutterLocalNotificationsPlugin.cancel(id: clientName.hashCode);
    return;
  }

  if (activeNotifications.any(
    (notification) => notification.id == clientName.hashCode,
  )) {
    // Already have a visible summary notification!
    return;
  }

  await flutterLocalNotificationsPlugin.show(
    id: clientName.hashCode,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        AppConfig.pushNotificationsChannelId,
        l10n.incomingMessages,
        groupKey: clientName,
        setAsGroupSummary: true,
        styleInformation: InboxStyleInformation(
          activeNotifications.map((n) => n.body ?? '').toList(),
        ),
        autoCancel: false,
        silent: true,
        visibility: _lockScreenVisibility,
      ),
    ),
  );
}

class FluffyChatPushPayload {
  final String? clientName, roomId, eventId;

  FluffyChatPushPayload(this.clientName, this.roomId, this.eventId);

  factory FluffyChatPushPayload.fromString(String payload) {
    final parts = payload.split('|');
    if (parts.length != 3) {
      return FluffyChatPushPayload(null, null, null);
    }
    return FluffyChatPushPayload(parts.first, parts[1], parts[2]);
  }

  @override
  String toString() => '$clientName|$roomId|$eventId';
}

/// Creates a shortcut for Android platform but does not block displaying the
/// notification. This is optional but provides a nicer view of the
/// notification popup.
Future<void> _setShortcut(
  Event event,
  L10n l10n,
  String title,
  Uint8List? avatarFile,
) async {
  final flutterShortcuts = FlutterShortcuts();
  await flutterShortcuts.initialize(debug: !kReleaseMode);
  await flutterShortcuts.pushShortcutItem(
    shortcut: ShortcutItem(
      id: event.room.id,
      action: AppConfig.inviteLinkPrefix + event.room.id,
      shortLabel: title,
      conversationShortcut: true,
      icon: avatarFile == null ? null : base64Encode(avatarFile),
      shortcutIconAsset: avatarFile == null
          ? ShortcutIconAsset.androidAsset
          : ShortcutIconAsset.memoryAsset,
      isImportant: event.room.isFavourite,
    ),
  );
}

extension on PushNotification {
  String? get clientName =>
      devices?.firstOrNull?.data?.tryGet<String>('client_name') ??
      // s-comm: Sygnal sends our default_payload at the top level.
      additionalProperties.tryGet<String>('client_name');

  /// Unread count: a `counts` object from FluffyChat's gateway, or the flat
  /// `unread` field Sygnal sends to FCM.
  int? get unreadCount =>
      counts?.unread ??
      int.tryParse(additionalProperties['unread']?.toString() ?? '');
  int get notificationId {
    final roomId = this.roomId;
    if (roomId == null) return 0;
    final clientName = this.clientName;
    if (PlatformInfos.isCupertinoStyle) {
      return '${clientName}_${roomId}_$eventId'.hashCode;
    }
    if (clientName == null) return roomId.hashCode;
    return '${clientName}_$roomId'.hashCode;
  }
}

@visibleForTesting
Future<void> showIncomingCall(Event event, L10n l10n) async {
  final activeCalls = await FlutterCallkitIncoming.activeCalls();
  // s-comm: the IDs are random, so this compared nothing and rang twice.
  if (activeCalls.any(
    (call) =>
        call.extra?['roomId'] == event.room.id &&
        call.extra?['clientName'] == event.room.client.clientName,
  )) {
    Logs().d('This call is already ringing. Ignoring this Push Notification.');
    return;
  }
  final intent = SCommCallRing.intentOf(event.content) ?? .video;
  final timeout =
      event.tryParseRtcNotificationContent()?.lifetime ??
      RtcNotificationContent.defaultLifetime;
  final params = await buildFluffyChatCallKitParams(
    event.room,
    l10n: l10n,
    intent: intent,
    timeout: timeout,
  );
  final timeoutDateTime = DateTime.now().add(timeout);
  // s-comm: tell the caller, and stop when declined on another device of ours.
  var declined = false;
  final onCallEvent = SCommCallRing.phoneEvents.listen((callEvent) {
    if (callEvent is! CallEventActionCallDecline ||
        callEvent.callKitParams.id != params.id ||
        declined) {
      return;
    }
    declined = true;
    SCommCallRing.decline(event).catchError((Object e, StackTrace s) {
      Logs().w('Unable to tell the caller about the decline', e, s);
    });
  });
  final onDecline = SCommCallRing.declines(event.room, () => event.eventId)
      .listen((decline) {
        if (decline.senderId != event.room.client.userID || declined) return;
        declined = true;
        FlutterCallkitIncoming.endCall(params.id);
      });
  // Ending it here is reported like a decline by the user.
  Future<void> stopRinging() async {
    await onCallEvent.cancel();
    await FlutterCallkitIncoming.endCall(params.id);
  }

  await FlutterCallkitIncoming.showCallkitIncoming(params);

  try {
    while (!declined && DateTime.now().isBefore(timeoutDateTime)) {
      await event.room.client.oneShotSync();
      if (!event.room.hasActiveMatrixRtcCall) {
        Logs().i('The other party has ended the call');
        await stopRinging();
        break;
      }
      if (event.room.ownMatrixRtcMembership != null) {
        Logs().d('User has joined the call.');
        break;
      }
      if (event.room.getActiveMatrixRtcMembers().any(
        (member) =>
            member.senderId == event.room.client.userID! &&
            member.deviceId != event.room.client.deviceID!,
      )) {
        Logs().i('User has accepted the call on a different device');
        await stopRinging();
        break;
      }
    }
  } finally {
    await onCallEvent.cancel();
    await onDecline.cancel();
  }
}
