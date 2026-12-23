// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/s_comm/notification_hooks/lua_sandbox.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:lua_dardo_plus/lua.dart';
import 'package:matrix/matrix.dart';

/// A user's script that rewrites or hides notifications.
class NotificationHook {
  final String name;
  final String script;
  final bool enabled;

  const NotificationHook({
    required this.name,
    required this.script,
    this.enabled = true,
  });

  /// Whether the user wrote or allowed exactly this script on this device.
  bool get isAllowed => SCommSettings.allowedHooks.value.contains(script);

  bool get isActive => enabled && isAllowed;

  /// Lets this script run on this device, and forgets scripts that no longer
  /// belong to any hook.
  Future<void> allow() {
    final stored = {for (final hook in load()) hook.script};
    return SCommSettings.allowedHooks.setItem([
      ...SCommSettings.allowedHooks.value.where(
        (s) => s != script && stored.contains(s),
      ),
      script,
    ]);
  }

  NotificationHook withEnabled(bool enabled) =>
      NotificationHook(name: name, script: script, enabled: enabled);

  /// Replaces this hook in the stored ones, or deletes it if [changed] is
  /// null. Found by its content and not its position, because a sync may have
  /// reordered or changed them since this one was read. If it's gone,
  /// [changed] is added, so nothing written is lost.
  Future<void> replaceWith(NotificationHook? changed) async {
    final hooks = load();
    final index = hooks.indexWhere(
      (hook) => hook.name == name && hook.script == script,
    );
    if (index < 0) {
      if (changed != null) hooks.add(changed);
    } else if (changed == null) {
      hooks.removeAt(index);
    } else {
      hooks[index] = changed.withEnabled(hooks[index].enabled);
    }
    await save(hooks);
  }

  /// Switches this hook on or off in the stored ones.
  Future<void> replaceEnabled(bool enabled) => save([
    for (final hook in load())
      hook.name == name && hook.script == script
          ? hook.withEnabled(enabled)
          : hook,
  ]);

  /// The only ones that may run on real notifications.
  static List<NotificationHook> loadActive() => [
    for (final hook in load())
      if (hook.isActive) hook,
  ];

  static List<NotificationHook> load() =>
      parse(SCommSettings.notificationHooks.value);

  static Future<void> save(List<NotificationHook> hooks) =>
      SCommSettings.notificationHooks.setItem(
        hooks.isEmpty
            ? ''
            : jsonEncode([
                for (final hook in hooks)
                  {
                    'name': hook.name,
                    'script': hook.script,
                    'enabled': hook.enabled,
                  },
              ]),
      );

  /// Reads stored hooks. They may come from another device through the
  /// account, so anything unreadable is skipped.
  static List<NotificationHook> parse(String stored) {
    if (stored.isEmpty) return [];
    try {
      return [
        for (final hook in jsonDecode(stored) as List)
          if (hook case {
            'name': final String name,
            'script': final String script,
          })
            NotificationHook(
              name: name,
              script: script,
              enabled: hook['enabled'] != false,
            ),
      ];
    } catch (e, s) {
      Logs().w('Unreadable notification hooks', e, s);
      return [];
    }
  }
}

/// The parts of a notification a hook can change. The sender is shown before
/// the body in group chats, unless it's empty.
typedef NotificationText = ({String title, String sender, String body});

/// What else a hook knows about the message.
typedef NotificationInfo = ({
  String senderId,
  String room,
  String roomId,
  bool direct,
  String type,
  DateTime time,
});

typedef HookResult = ({
  /// Null if the hook hides the notification.
  NotificationText? text,
  List<String> printed,
});

/// Runs the user's hooks on the notification for an [event], and returns the
/// text to show, or null to show nothing.
NotificationText? applyNotificationHooks(Event event, NotificationText text) =>
    runNotificationHooks(NotificationHook.loadActive(), text, (
      senderId: event.senderId,
      room: text.title,
      roomId: event.room.id,
      direct: event.room.isDirectChat,
      type: event.type == EventTypes.Message ? event.messageType : event.type,
      time: event.originServerTs,
    ));

/// Each hook gets what the one before it made. One that fails is skipped, so
/// a broken script never costs the user a notification.
NotificationText? runNotificationHooks(
  List<NotificationHook> hooks,
  NotificationText text,
  NotificationInfo info,
) {
  var current = text;
  for (final hook in hooks) {
    if (!hook.enabled) continue;
    try {
      final result = runNotificationHook(hook.script, current, info).text;
      if (result == null) return null;
      current = result;
    } catch (e, s) {
      Logs().w('Notification hook "${hook.name}" failed', e, s);
    }
  }
  return current;
}

/// Runs one script. It can change the fields of the global `notification`,
/// return a string to replace the whole text, or return false to hide the
/// notification. Throws a [LuaScriptException] if it fails.
HookResult runNotificationHook(
  String script,
  NotificationText text,
  NotificationInfo info,
) {
  final time = info.time.toLocal();
  final lua = LuaSandbox()
    ..setGlobalTable('notification', {
      'title': text.title,
      'sender': text.sender,
      'body': text.body,
      'sender_id': info.senderId,
      'room': info.room,
      'room_id': info.roomId,
      'direct': info.direct,
      'type': info.type,
      'hour': time.hour,
      'minute': time.minute,
      // Monday is 1.
      'weekday': time.weekday,
    })
    ..run(script);

  if (lua.type(1) == LuaType.luaBoolean && !lua.toBoolean(1)) {
    return (text: null, printed: lua.printed);
  }
  if (lua.type(1) == LuaType.luaString) {
    return (
      text: (title: text.title, sender: '', body: lua.toStr(1)!),
      printed: lua.printed,
    );
  }
  final title = lua.stringField('notification', 'title');
  return (
    text: (
      // Every platform needs a title.
      title: title.isEmpty ? text.title : title,
      sender: lua.stringField('notification', 'sender'),
      body: lua.stringField('notification', 'body'),
    ),
    printed: lua.printed,
  );
}
