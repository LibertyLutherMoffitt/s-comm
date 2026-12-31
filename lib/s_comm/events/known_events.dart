// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/events/chat_event.dart';
import 'package:fluffychat/s_comm/events/reminders.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// An event this device has seen in a chat.
class KnownEvent {
  final String clientName;
  final String roomId;
  final String eventId;
  final String sender;
  final ChatEvent event;

  /// When this version of it was sent, so an older one can't replace it.
  final int version;

  const KnownEvent({
    required this.clientName,
    required this.roomId,
    required this.eventId,
    required this.sender,
    required this.event,
    required this.version,
  });

  static KnownEvent? fromJson(String eventId, Object? json) {
    if (json is! Map) return null;
    final event = ChatEvent.parse(json['about']);
    if (event == null) return null;
    return KnownEvent(
      clientName: json['client'] as String,
      roomId: json['room'] as String,
      eventId: eventId,
      sender: json['sender'] as String,
      event: event,
      version: json['version'] as int,
    );
  }

  Map<String, Object?> toJson() => {
    'client': clientName,
    'room': roomId,
    'sender': sender,
    'version': version,
    'about': event.toJson(),
  };
}

/// The events of all chats that are still to come, for the Events page, and so
/// reminders follow when one is moved or called off. The server can't look
/// for them in encrypted chats, so only those this device came across.
abstract class KnownEvents {
  static const _key = 'top.ws42.scomm.events.known';
  static const _keep = 200;

  /// An event stays this long after it starts.
  static const _over = Duration(hours: 12);

  static final ValueNotifier<int> changes = ValueNotifier(0);
  static final _listening = <Client, List<StreamSubscription<Event>>>{};

  static void start(List<Client> clients) {
    for (final client in clients) {
      listen(client);
    }
  }

  /// Looks at what comes in for [client] from now on.
  static void listen(Client client) => _listening[client] ??= [
    client.onTimelineEvent.stream.listen(look),
    client.onDecryptedTimelineEvent.stream.listen(look),
  ];

  static Map<String, KnownEvent> _load() {
    try {
      final stored = AppSettings.store.getString(_key);
      if (stored != null) {
        return {
          for (final MapEntry(:key, :value)
              in (jsonDecode(stored) as Map<String, Object?>).entries)
            key: ?KnownEvent.fromJson(key, value),
        };
      }
    } catch (e, s) {
      Logs().w('Unable to read the known events', e, s);
    }
    return {};
  }

  static Future<void> _save(Map<String, KnownEvent> events) async {
    final gone = DateTime.now().subtract(_over);
    events.removeWhere((_, known) => known.event.start.isBefore(gone));
    while (events.length > _keep) {
      events.remove(events.keys.first);
    }
    await AppSettings.store.setString(
      _key,
      jsonEncode({
        for (final MapEntry(:key, :value) in events.entries)
          key: value.toJson(),
      }),
    );
    changes.value++;
  }

  static List<KnownEvent> get upcoming {
    final gone = DateTime.now().subtract(_over);
    return _load().values
        .where((known) => known.event.start.isAfter(gone))
        .sortedBy((known) => known.event.start);
  }

  /// Remembers the event in [event], a new version of one, or that it's gone.
  static Future<void> look(Event event) async {
    if (!sCommEventsOn) return;
    if (event.type == EventTypes.Redaction) {
      final gone = event.content['redacts'] ?? event.redacts;
      if (gone is String) await _forget(gone);
      return;
    }
    if (event.type != EventTypes.Message) return;
    if (event.redacted) return _forget(event.eventId);
    final edited = event.relationshipType == RelationshipTypes.edit
        ? event.relationshipEventId
        : null;
    final about = edited == null
        ? ChatEvent.of(event)
        : ChatEvent.parse(
            event.content.tryGetMap<String, Object?>(
              'm.new_content',
            )?[ChatEvent.key],
          );
    if (about == null) return;
    await remember(event, about, eventId: edited ?? event.eventId);
  }

  /// Remembers that [eventId] is about [about], as [shown] says.
  static Future<void> remember(
    Event shown,
    ChatEvent about, {
    required String eventId,
  }) async {
    // It gets another ID once it's sent.
    if (!sCommEventsOn || !shown.status.isSent || !eventId.startsWith(r'$')) {
      return;
    }
    final events = _load();
    // Cards once took a change for an event of its own.
    if (shown.eventId != eventId && events.remove(shown.eventId) != null) {
      await _save(events);
      await SCommReminders.eventMoved(shown.eventId, eventId);
    }
    final before = events[eventId];
    final version = shown.originServerTs.millisecondsSinceEpoch;
    if (before != null) {
      // Only whoever sent it can change it.
      if (before.sender != shown.senderId || before.version >= version) return;
    }
    if (before == null &&
        about.start.isBefore(DateTime.now().subtract(_over))) {
      return;
    }
    events[eventId] = KnownEvent(
      clientName: shown.room.client.clientName,
      roomId: shown.room.id,
      eventId: eventId,
      sender: shown.senderId,
      event: about,
      version: version,
    );
    await _save(events);
    if (before != null) await SCommReminders.eventChanged(eventId, about);
  }

  static Future<void> _forget(String eventId) async {
    final events = _load();
    if (events.remove(eventId) != null) await _save(events);
    await SCommReminders.eventChanged(eventId, null);
  }

  /// Forgets the events of an account that was signed out.
  static Future<void> removeForClient(String clientName) async {
    _listening.removeWhere((client, _) => client.clientName == clientName);
    final events = _load()
      ..removeWhere((_, known) => known.clientName == clientName);
    await _save(events);
  }
}
