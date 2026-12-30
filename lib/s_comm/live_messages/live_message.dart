// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/live_messages/live_sandbox.dart';
import 'package:fluffychat/s_comm/notification_hooks/lua_sandbox.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:matrix/matrix.dart';

/// What the code of a live message came to: its text, or what's wrong.
typedef LiveResult = ({String? text, String? error});

/// Messages whose text is worked out by Lua code in them, again whenever
/// their reactions, their replies, the message they reply to or the room
/// change. The message that is sent stays the code. Each s-comm runs it for itself.
abstract class LiveMessages {
  static const start = '<s-comm code>';
  static const end = '</s-comm code>';

  /// In the content of messages sent as live ones, which takes
  /// [SCommSettings.sendLiveMessages]. The same text without it is only text.
  static const key = 'top.ws42.scomm.live';

  static const label = '⚡ Live message';

  /// The code in a message's [text], or null if it isn't all code.
  static String? codeIn(String text) {
    final trimmed = text.trim();
    return trimmed.length >= start.length + end.length &&
            trimmed.startsWith(start) &&
            trimmed.endsWith(end)
        ? trimmed.substring(start.length, trimmed.length - end.length)
        : null;
  }

  /// The code of a live message, or null if [event] isn't one or its code
  /// isn't valid. An edit counts as what it changes the message to.
  static String? codeOf(Event event) {
    if (event.type != EventTypes.Message || event.redacted) return null;
    final edited = event.relationshipType == RelationshipTypes.edit
        ? event.content.tryGetMap<String, Object?>('m.new_content')
        : null;
    final content = edited ?? event.content;
    if (content[key] != true || content['msgtype'] != MessageTypes.Text) {
      return null;
    }
    final code = codeIn(
      event.calcUnlocalizedBody(hideReply: true, hideEdit: true),
    );
    return code == null || mistakeIn(code) != null ? null : code;
  }

  /// What stands for a live message where its reactions and replies aren't
  /// known, like in the chat list. Null for other messages.
  static String? labelOf(Event event) => codeOf(event) == null ? null : label;

  /// The content to send [text] with, or null if it's no live message.
  static Map<String, Object?>? contentFor(String text, {Event? inReplyTo}) {
    if (!SCommSettings.sendLiveMessages.value) return null;
    final code = codeIn(text);
    if (code == null || mistakeIn(code) != null) return null;
    return {
      'msgtype': MessageTypes.Text,
      'body': text.trim(),
      key: true,
      if (inReplyTo != null)
        'm.mentions': {
          'user_ids': [inReplyTo.senderId],
        },
    };
  }

  static final _mistakes = <String, String?>{};

  /// Why [code] can't be a live message, without running it.
  static String? mistakeIn(String code) {
    if (_mistakes.containsKey(code)) return _mistakes[code];
    String? mistake;
    try {
      LiveSandbox.check(code);
    } on LuaScriptException catch (e) {
      mistake = e.message;
    }
    _keepNewest(_mistakes);
    return _mistakes[code] = mistake;
  }

  static LiveResult run(
    String code,
    Map<String, Object?> message, {
    Map<String, Object?> room = const {},
    int seed = 1,
  }) {
    final mistake = mistakeIn(code);
    if (mistake != null) return (text: null, error: mistake);
    try {
      return (
        text: LiveSandbox(message, room: room, seed: seed).textOf(code),
        error: null,
      );
    } on LuaScriptException catch (e) {
      return (text: null, error: e.message);
    }
  }

  static final _results =
      <
        String,
        ({
          String code,
          Map<String, Object?> message,
          Map<String, Object?> room,
          LiveResult result,
        })
      >{};

  /// What [code] comes to for the message [event]. It only runs again when
  /// something it can see has changed.
  static LiveResult resultFor(
    Event event,
    String code,
    Timeline timeline, {
    Event? replyTo,
  }) {
    final message = contextOf(event, timeline, replyTo: replyTo);
    final room = roomContext(event.room);
    final last = _results[event.eventId];
    if (last != null &&
        last.code == code &&
        const DeepCollectionEquality().equals(last.message, message) &&
        const DeepCollectionEquality().equals(last.room, room)) {
      return last.result;
    }
    final result = run(code, message, room: room, seed: _seedOf(event.eventId));
    _results.remove(event.eventId);
    _keepNewest(_results);
    _results[event.eventId] = (
      code: code,
      message: message,
      room: room,
      result: result,
    );
    return result;
  }

  static void _keepNewest(Map<String, Object?> cache) {
    if (cache.length >= 200) cache.remove(cache.keys.first);
  }

  static int _seedOf(String eventId) => eventId.codeUnits.fold(
    7,
    (seed, unit) => (seed * 31 + unit) % 2147483647,
  );

  /// The message [event] replies to if it's at hand, with [fetched] for one
  /// from before what the [timeline] has loaded.
  static Event? replyToOf(Event event, Timeline timeline, {Event? fetched}) {
    final id = event.inReplyToEventId(includingFallback: false);
    if (id == null) return null;
    return timeline.events.firstWhereOrNull((e) => e.eventId == id) ??
        (fetched?.eventId == id ? fetched : null);
  }

  /// Everything the code can see, as the global `message`. The original
  /// [event] is needed, not the one with its edits, which has another ID.
  static Map<String, Object?> contextOf(
    Event event,
    Timeline timeline, {
    Event? replyTo,
  }) => {
    ..._describe(event, timeline),
    // It has none before the code gives it one.
    'content': null,
    'replies': _describeAll(
      timeline.events.where(
        (e) => e.inReplyToEventId(includingFallback: false) == event.eventId,
      ),
      timeline,
    ),
    'thread': _describeAll(
      event.aggregatedEvents(timeline, RelationshipTypes.thread),
      timeline,
    ),
    'reply_to': replyTo == null
        ? null
        : _describe(
            replyTo,
            timeline,
            // One that isn't loaded stays as it was fetched.
            deletedSince: timeline.events.any(
              (e) =>
                  e.type == EventTypes.Redaction &&
                  e.redacts == replyTo.eventId,
            ),
          ),
  };

  /// The chat, as the global `room`. Only what's the same for everybody in
  /// it: not the name they see for an unnamed one, or whether they count it
  /// as a direct chat. Nor who is in it, as each app knows only some of them.
  static Map<String, Object?> roomContext(Room room) => {
    'id': room.id,
    'name': room.name,
    'topic': room.topic,
    'alias': room.canonicalAlias,
    'members':
        room.summary.mJoinedMemberCount ??
        room.getParticipants(const [Membership.join]).length,
    'encrypted': room.encrypted,
    'public': room.joinRules == JoinRules.public,
    'pinned': room.pinnedEventIds,
  };

  /// What the code sees while it's being written.
  static Map<String, Object?> draftContext(
    Room room, {
    Event? replyTo,
    Timeline? timeline,
  }) => {
    'id': '',
    'type': MessageTypes.Text,
    'sender': _person(
      room.unsafeGetUserFromMemoryOrFallback(room.client.userID!),
    ),
    'time': DateTime.now().millisecondsSinceEpoch ~/ 1000,
    'edited': false,
    'edits': 0,
    'deleted': false,
    'secure': false,
    'reactions': const <Object?>[],
    'replies': const <Object?>[],
    'thread': const <Object?>[],
    'reply_to': replyTo == null || timeline == null
        ? null
        : _describe(replyTo, timeline),
  };

  /// So a chat full of replies can't make the code slow.
  static const _maxItems = 500;

  static List<Object?> _describeAll(Iterable<Event> events, Timeline timeline) {
    const types = {
      EventTypes.Message,
      EventTypes.Sticker,
      EventTypes.Encrypted,
    };
    return [
      for (final event in _byTime(
        events.where((e) => types.contains(e.type) && !e.redacted),
      ))
        _describe(event, timeline),
    ];
  }

  static Iterable<Event> _byTime(Iterable<Event> events) => events
      .where((e) => !e.status.isError)
      .sorted((a, b) {
        final byTime = a.originServerTs.compareTo(b.originServerTs);
        return byTime != 0 ? byTime : a.eventId.compareTo(b.eventId);
      })
      .take(_maxItems);

  static Map<String, Object?> _describe(
    Event event,
    Timeline timeline, {
    bool deletedSince = false,
  }) {
    final deleted = event.redacted || deletedSince;
    final edits = event
        .aggregatedEvents(timeline, RelationshipTypes.edit)
        .where(
          (e) => e.senderId == event.senderId && e.type == EventTypes.Message,
        )
        .length;
    final shown = event.getDisplayEvent(timeline);
    final secure = GoSecure.isSignal(event) || GoSecure.isSignal(shown);
    return {
      'id': event.eventId,
      'type': event.type == EventTypes.Message ? shown.messageType : event.type,
      'sender': _person(event.senderFromMemoryOrFallback),
      'time': _seconds(event),
      'edited': edits > 0,
      'edits': edits,
      'deleted': deleted,
      // What's sealed is only for who it was sealed for.
      'secure': secure,
      'content': deleted || secure || event.type == EventTypes.Encrypted
          ? ''
          : shown.calcUnlocalizedBody(hideReply: true),
      'reactions': [
        for (final reaction in _byTime(
          event.aggregatedEvents(timeline, RelationshipTypes.reaction),
        ))
          ?_describeReaction(reaction),
      ],
    };
  }

  static Map<String, Object?>? _describeReaction(Event reaction) {
    final emoji = reaction.content
        .tryGetMap<String, Object?>('m.relates_to')
        ?.tryGet<String>('key');
    if (emoji == null) return null;
    final shortcode =
        reaction.content.tryGet<String>('shortcode', TryGet.silent) ??
        reaction.content.tryGet<String>(
          'com.beeper.reaction.shortcode',
          TryGet.silent,
        );
    return {
      'key': emoji,
      'shortcode': shortcode?.replaceAll(':', ''),
      'sender': _person(reaction.senderFromMemoryOrFallback),
      'time': _seconds(reaction),
    };
  }

  static Map<String, Object?> _person(User user) => {
    'id': '${user.id}',
    'name': user.calcDisplayname(),
  };

  static int _seconds(Event event) =>
      event.originServerTs.millisecondsSinceEpoch ~/ 1000;
}
