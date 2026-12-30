// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/formatting/markdown.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:intl/intl.dart';
import 'package:matrix/matrix.dart';

/// Something people in a chat plan to do. It's an ordinary message that says
/// what, when and where, with the same in its content for s-comm to draw.
class ChatEvent {
  final String title;
  final DateTime start;
  final String? place;
  final String? notes;

  const ChatEvent({
    required this.title,
    required this.start,
    this.place,
    this.notes,
  });

  static const key = 'top.ws42.scomm.event';

  static const maxTitle = 120;
  static const maxPlace = 200;
  static const maxNotes = 2000;

  /// The event in a message, or null if there's none that makes sense.
  static ChatEvent? of(Event event) =>
      event.redacted || event.type != EventTypes.Message
      ? null
      : parse(event.content[key]);

  static ChatEvent? parse(Object? json) {
    if (json is! Map) return null;
    String? text(String name, int max) {
      final value = json[name];
      if (value is! String || value.trim().isEmpty) return null;
      final trimmed = value.trim();
      return trimmed.length > max ? trimmed.substring(0, max) : trimmed;
    }

    final title = text('title', maxTitle);
    final start = json['start'];
    // Others can write anything here, also what isn't a sensible date.
    if (title == null ||
        start is! int ||
        start < 0 ||
        start > DateTime.utc(2200).millisecondsSinceEpoch) {
      return null;
    }
    return ChatEvent(
      title: title,
      start: DateTime.fromMillisecondsSinceEpoch(start),
      place: text('place', maxPlace),
      notes: text('notes', maxNotes),
    );
  }

  Map<String, Object?> toJson() => {
    'title': title,
    'start': start.millisecondsSinceEpoch,
    'place': ?place,
    'notes': ?notes,
  };

  /// What other apps show. The time is the sender's, so it says which zone.
  String get text {
    final offset = start.timeZoneOffset;
    final minutes = offset.inMinutes.abs();
    String two(int number) => '$number'.padLeft(2, '0');
    final zone =
        'UTC${offset.isNegative ? '-' : '+'}'
        '${two(minutes ~/ 60)}:${two(minutes % 60)}';
    final place = this.place;
    final notes = this.notes;
    return [
      '📅 $title',
      '🕒 ${DateFormat('EEE d MMM y, HH:mm', 'en_US').format(start)} ($zone)',
      if (place != null) '📍 $place',
      if (notes != null) '\n$notes',
      '\n$_howToAnswer',
    ].join('\n');
  }

  static final _howToAnswer =
      'React with ${EventAnswer.yes.emoji}, ${EventAnswer.maybe.emoji} or '
      '${EventAnswer.no.emoji} to say if you can come.';

  Map<String, Object?> get content => {
    'msgtype': MessageTypes.Text,
    'body': text,
    'format': 'org.matrix.custom.html',
    'formatted_body': sCommPlainHtml(text),
    'm.mentions': <String, Object?>{},
    key: toJson(),
  };

  /// Sends it, or changes the one in [edited]. In a Go Secure bubble it's
  /// sealed text without the card.
  Future<void> send(Room room, {EventId? thread, Event? edited}) async {
    final sealed = edited != null
        ? null
        : await GoSecure.of(
            room.client,
          ).seal(room, text, mentions: false, thread: thread);
    await room.sendEvent(
      sealed ?? content,
      editEventId: edited?.eventId,
      threadRootEventId: thread,
      threadLastEventId: thread,
    );
  }
}

/// Whether somebody comes: a reaction, so people on other apps can answer too.
enum EventAnswer {
  yes('✅', 'Going'),
  maybe('❔', 'Maybe'),
  no('❌', "Can't");

  final String emoji;
  final String label;

  const EventAnswer(this.emoji, this.label);

  static EventAnswer? of(Event reaction) {
    final key = reaction.content
        .tryGetMap<String, Object?>('m.relates_to')
        ?.tryGet<String>('key');
    // Some apps ask for the coloured emoji.
    final emoji = key?.replaceAll('\uFE0F', '');
    return values.where((answer) => answer.emoji == emoji).firstOrNull;
  }

  /// Everyone's answers to [event]. The last one counts for each person.
  static Map<UserId, (EventAnswer, Event)> to(Event event, Timeline timeline) {
    final reactions =
        event
            .aggregatedEvents(timeline, RelationshipTypes.reaction)
            .where((reaction) => !reaction.redacted)
            .toList()
          ..sort((a, b) => a.originServerTs.compareTo(b.originServerTs));
    return {
      for (final reaction in reactions)
        if (of(reaction) case final answer?)
          reaction.senderId: (answer, reaction),
    };
  }

  /// Answers [event] with this. The same answer again takes it back.
  Future<void> give(Event event, Timeline timeline) async {
    final me = event.room.client.userID;
    final mine = event
        .aggregatedEvents(timeline, RelationshipTypes.reaction)
        .where((reaction) => reaction.senderId == me && of(reaction) != null)
        .toList();
    // It would be there twice, or never go.
    if (mine.any((reaction) => reaction.status.isSending)) return;
    final before = to(event, timeline)[me]?.$1;
    if (before != this) {
      await event.room.sendReaction(event.eventId, emoji);
    }
    for (final reaction in mine) {
      await reaction.redactEvent();
    }
  }
}

/// Whether events and reminders are on.
bool get sCommEventsOn => SCommSettings.events.value;
