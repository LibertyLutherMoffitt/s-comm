// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// The SDK has no other way to add a message to a timeline.
// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';

import 'package:matrix/matrix.dart';

/// Loads a chat's messages with [load], and adds what came in meanwhile.
///
/// The SDK reads them from the database first and listens for new ones after
/// that, so it misses what comes in between. Mostly that's an overdue scheduled
/// message, sent while s-comm starts.
Future<Timeline> sCommLoadTimeline(
  Room room,
  Future<Timeline> Function() load,
) async {
  final came = <Event>[];
  final listening = room.client.onTimelineEvent.stream
      .where((event) => event.roomId == room.id)
      .listen(came.add);
  final Timeline timeline;
  try {
    timeline = await load();
  } finally {
    await listening.cancel();
  }
  // One from further back gets the new ones when it reaches them.
  if (!timeline.allowNewEvent) return timeline;
  final missed = [
    for (final event in came)
      if (_catchUp(timeline, event)) event,
  ];
  if (missed.isNotEmpty) unawaited(_store(room, missed));
  return timeline;
}

/// Adds [event] unless [timeline] has it. Returns whether it was missing.
bool _catchUp(Timeline timeline, Event event) {
  final events = timeline.events;
  final at = events.indexWhere(
    (other) =>
        other.eventId == event.eventId || other.eventId == event.transactionId,
  );
  if (at >= 0) {
    // It was still being sent.
    if (event.status.intValue > events[at].status.intValue) events[at] = event;
    return false;
  }
  final older = events.indexWhere(
    (other) =>
        other.status.isSent &&
        !other.originServerTs.isAfter(event.originServerTs),
  );
  events.insert(older < 0 ? events.length : older, event);
  timeline.addAggregatedEvent(event);
  if (event.type == EventTypes.Redaction) {
    final gone = events.indexWhere((other) => other.eventId == event.redacts);
    if (gone >= 0) {
      timeline.removeAggregatedEvent(events[gone]);
      events[gone].setRedactionEvent(event);
    }
  }
  return true;
}

/// Reading the list of messages while one is added to it can also leave the
/// SDK with the old list, which it then stores with the next message.
Future<void> _store(Room room, List<Event> missed) async {
  final database = room.client.database;
  try {
    await database.transaction(() async {
      final stored = {
        for (final event in await database.getEventList(room)) event.eventId,
      };
      for (final event in missed) {
        if (!event.status.isSent || stored.contains(event.eventId)) continue;
        await database.storeEventUpdate(
          room.id,
          event,
          EventUpdateType.timeline,
          room.client,
        );
      }
    });
  } catch (e, s) {
    Logs().w('Unable to store what came in while a chat was loading', e, s);
  }
}
