// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/search/search_query.dart';
import 'package:matrix/matrix.dart';

/// Which rooms a search looks in: those of its `in:` filters, else the room
/// it was opened from, else all of them.
class SearchScope {
  final List<Room> rooms;

  /// What's wrong with an `in:` filter, for the user.
  final String? problem;

  const SearchScope(this.rooms, {this.problem});

  static const everywhere = {'all', 'everywhere', '*'};

  factory SearchScope.of(
    Client client,
    SearchQuery query,
    Room? openedFrom,
    String Function(Room room) nameOf,
  ) {
    final joined = client.rooms
        .where((r) => r.membership == Membership.join)
        .toList();
    final chats = joined.where((r) => !r.isSpace).toList();

    final included = <Room>{};
    final excluded = <Room>{};
    var hasIncluded = false;
    for (final token in query.filters.where((t) => t.key == SearchKey.inRoom)) {
      final found = everywhere.contains(token.value.toLowerCase())
          ? chats
          : _withoutSpaces(_find(joined, token.value, nameOf), joined);
      if (found.isEmpty) {
        return SearchScope(
          const [],
          problem: 'No room or space of yours is called "${token.value}".',
        );
      }
      if (token.negated) {
        excluded.addAll(found);
      } else {
        hasIncluded = true;
        included.addAll(found);
      }
    }
    if (!hasIncluded) {
      // "everywhere but here" only makes sense from everywhere.
      if (openedFrom == null || excluded.isNotEmpty) {
        included.addAll(chats);
      } else {
        included.addAll(_withoutSpaces([openedFrom], joined));
      }
    }
    return SearchScope(included.difference(excluded).toList());
  }

  /// Rooms by address or whole name; failing that, by part of the name.
  static List<Room> _find(
    List<Room> rooms,
    String value,
    String Function(Room room) nameOf,
  ) {
    final wanted = value.toLowerCase();
    final bare = wanted.startsWith('#') ? wanted.substring(1) : wanted;
    final exact = rooms.where((room) {
      final alias = room.canonicalAlias.toLowerCase();
      return room.id == value ||
          (alias.isNotEmpty &&
              (alias == '#$bare' || alias.startsWith('#$bare:'))) ||
          nameOf(room).toLowerCase() == wanted;
    }).toList();
    if (exact.isNotEmpty) return exact;
    return rooms
        .where((room) => nameOf(room).toLowerCase().contains(wanted))
        .toList();
  }

  /// Puts the rooms inside a space, and inside spaces in it, in its place.
  static List<Room> _withoutSpaces(List<Room> found, List<Room> joined) {
    final byId = {for (final room in joined) room.id: room};
    final result = <Room>{};
    final visited = <Room>{};
    void add(Room room) {
      if (!visited.add(room)) return;
      if (!room.isSpace) {
        result.add(room);
        return;
      }
      for (final child in room.spaceChildren) {
        final childRoom = byId[child.roomId];
        if (childRoom != null) add(childRoom);
      }
    }

    found.forEach(add);
    return result.toList();
  }
}

/// Decides which messages a [SearchQuery] finds.
class MessageFilter {
  final SearchQuery query;
  final bool Function(Event event) _tab;

  /// Only messages from this time on. Searching can stop before it.
  final DateTime? after;

  /// Only messages before this time. Searching can start there.
  final DateTime? before;

  final List<bool Function(SearchedEvent event)> _tests;

  /// All results are pinned messages, so there's no need to look further.
  final bool onlyPinned;

  const MessageFilter._(
    this.query,
    this._tab,
    this._tests, {
    required this.after,
    required this.before,
    required this.onlyPinned,
  });

  factory MessageFilter({
    required SearchQuery query,
    required Client client,
    required List<Room> rooms,
    required DateTime now,
    bool Function(Event event) tab = _anything,
  }) {
    DateTime? after;
    DateTime? before;
    final tests = <bool Function(SearchedEvent event)>[];
    final filters = query.filters.toList();

    for (final word in query.words) {
      final wanted = word.value.toLowerCase();
      tests.add((e) => e.text.contains(wanted) != word.negated);
    }

    for (final token in filters.where((t) => t.key!.isDate)) {
      final range = SearchDates.parse(token.value, now);
      if (range == null) continue;
      final (from, until) = switch (token.key) {
        SearchKey.before => (null, range.start),
        SearchKey.after => (
          // After a day means once it's over; after "7d" means since then.
          SearchDates.isRelative(token.value) ? range.start : range.end,
          null,
        ),
        _ => (range.start, range.end),
      };
      if (token.negated) {
        tests.add((e) => !_within(e.event.originServerTs, from, until));
        continue;
      }
      if (from != null && (after == null || from.isAfter(after))) after = from;
      if (until != null && (before == null || until.isBefore(before))) {
        before = until;
      }
    }

    // Several people, names or types: any of them. Leaving out: none of them.
    void anyOf(SearchKey key, bool Function(SearchedEvent) Function(String) f) {
      final wanted = <bool Function(SearchedEvent)>[];
      for (final token in filters.where((t) => t.key == key)) {
        final test = f(token.value);
        if (token.negated) {
          tests.add((e) => !test(e));
        } else {
          wanted.add(test);
        }
      }
      if (wanted.isNotEmpty) tests.add((e) => wanted.any((test) => test(e)));
    }

    // Several things a message has or is: all of them.
    void allOf(SearchKey key, bool Function(SearchedEvent) Function(String) f) {
      for (final token in filters.where((t) => t.key == key)) {
        final test = f(token.value);
        tests.add((e) => test(e) != token.negated);
      }
    }

    anyOf(SearchKey.from, (value) {
      final person = SearchPerson.find(value, client, rooms);
      return (e) => person.matches(e.event.senderId, e.event.room);
    });
    allOf(SearchKey.mentions, (value) {
      final lower = value.toLowerCase();
      if (lower == 'room' || lower == '@room') return (e) => e.mentionsRoom;
      final person = SearchPerson.find(value, client, rooms);
      return (e) =>
          e.mentionedUsers.any((id) => person.matches(id, e.event.room));
    });
    anyOf(SearchKey.filename, (value) {
      final wanted = value.toLowerCase();
      return (e) => e.filename?.toLowerCase().contains(wanted) ?? false;
    });
    anyOf(SearchKey.ext, (value) {
      final wanted = value.toLowerCase().replaceFirst('.', '');
      return (e) => e.isType(wanted);
    });
    allOf(SearchKey.has, (value) {
      final wanted = SearchHas.parse(value);
      return (e) => wanted != null && e.has(wanted);
    });
    allOf(SearchKey.isKind, (value) {
      final wanted = SearchIs.parse(value);
      return (e) => wanted != null && e.isKind(wanted);
    });

    return MessageFilter._(
      query,
      tab,
      tests,
      after: after,
      before: before,
      onlyPinned: filters.any(
        (t) =>
            t.key == SearchKey.isKind &&
            !t.negated &&
            SearchIs.parse(t.value) == SearchIs.pinned,
      ),
    );
  }

  static bool _anything(Event event) => true;

  static bool _within(DateTime time, DateTime? from, DateTime? until) =>
      (from == null || !time.isBefore(from)) &&
      (until == null || time.isBefore(until));

  /// Whether people's names matter, so that a room's members have to be known.
  /// `me` and whole IDs don't need them.
  bool get needsMembers => query.filters.any(
    (t) => t.key!.isPerson && !SearchPerson.isExact(t.value),
  );

  bool matches(SearchedEvent event) =>
      _within(event.event.originServerTs, after, before) &&
      _tab(event.event) &&
      _tests.every((test) => test(event));
}

/// Who `from:` or `mentions:` means.
class SearchPerson {
  /// For `me` or a whole ID: exactly these, in every room.
  final Set<String>? _exact;

  /// Without anyone called exactly this in a room, everyone there with this
  /// in their name.
  final String partOfName;

  /// For each room, its members called exactly [partOfName]. Kept per room,
  /// so that someone called that in one room doesn't change who matches in
  /// the others.
  final Map<Room, Set<String>> _calledIn = {};

  SearchPerson._(this._exact, this.partOfName);

  /// Whether [value] names someone without looking at room members.
  static bool isExact(String value) {
    final lower = value.toLowerCase();
    return lower == 'me' ||
        lower == '@me' ||
        (value.startsWith('@') && value.contains(':'));
  }

  factory SearchPerson.find(String value, Client client, List<Room> rooms) {
    var name = value.toLowerCase();
    final own = client.userID;
    if (name.startsWith('@')) name = name.substring(1);
    if (name == 'me' && own != null) return SearchPerson._({own}, name);
    // A whole ID, also of someone who has left.
    if (value.startsWith('@') && value.contains(':')) {
      return SearchPerson._({value}, name);
    }
    return SearchPerson._(null, name);
  }

  Set<String> _namedIn(Room room) => _calledIn.putIfAbsent(room, () {
    // By now the search has loaded all of the room's members.
    return {
      for (final user in room.getParticipants(Membership.values))
        if (user.id.localpart.toLowerCase() == partOfName ||
            user.displayName?.toLowerCase() == partOfName ||
            user.sCommName.toLowerCase() == partOfName)
          user.id,
    };
  });

  /// Whether this is [id], as they are called in [room].
  bool matches(String id, Room room) {
    final exact = _exact;
    if (exact != null) return exact.contains(id);
    final named = _namedIn(room);
    return named.isNotEmpty
        ? named.contains(id)
        : isCalled(
            room.unsafeGetUserFromMemoryOrFallback(UserId(id)),
            partOfName,
          );
  }

  /// Whether [part], in lower case, is in someone's name. Their server only
  /// counts if it's written too.
  static bool isCalled(User user, String part) =>
      (part.contains(':') ? user.id : user.id.localpart).toLowerCase().contains(
        part,
      ) ||
      user.calcDisplayname().toLowerCase().contains(part) ||
      user.sCommName.toLowerCase().contains(part);
}

/// A message as the search sees it: with its last edit applied.
class SearchedEvent {
  /// The message, with the text of its last edit.
  final Event event;
  final bool isEdited;

  SearchedEvent(this.event, {this.isEdited = false});

  static const types = {
    EventTypes.Message,
    EventTypes.Sticker,
    PollEventContent.startType,
  };

  static final _link = RegExp(
    r'https?://(?!matrix\.to/#/)|(^|\s)www\.\w',
    caseSensitive: false,
  );
  static final _htmlLink = RegExp(
    r'''<a\s[^>]*href=["']https?://(?!matrix\.to/#/)''',
    caseSensitive: false,
  );
  static final _userLink = RegExp(
    r'''https://matrix\.to/#/(@[^"'?/\s]+|%40[^"'?/\s]+)''',
  );

  /// The message's own text: without the message it replies to.
  late final String body = event.calcUnlocalizedBody(
    hideReply: true,
    hideEdit: true,
  );

  /// Everything that words are looked for in.
  late final String text = [
    body,
    ?filename,
    ...pollTexts,
  ].join('\n').toLowerCase();

  /// The question of a poll and its answers. Empty for other events.
  Iterable<String> get pollTexts sync* {
    if (event.type != PollEventContent.startType) return;
    final poll = event.content.tryGetMap<String, Object?>(
      PollEventContent.startType,
    );
    final question = poll?.tryGetMap<String, Object?>('question');
    final answers = poll?.tryGetList<Map<String, Object?>>('answers') ?? [];
    for (final part in [?question, ...answers]) {
      final text =
          part.tryGet<String>(PollEventContent.mTextJsonKey) ??
          part.tryGet<String>('body');
      if (text != null) yield text;
    }
  }

  /// The name of the attached file.
  late final String? filename = isAttachment
      ? event.content.tryGet<String>('filename') ??
            event.content.tryGet<String>('body')
      : null;

  bool get isAttachment =>
      event.type == EventTypes.Message &&
      const {
        MessageTypes.Image,
        MessageTypes.Video,
        MessageTypes.Audio,
        MessageTypes.File,
      }.contains(event.messageType);

  bool get _isVoice => event.content.containsKey('org.matrix.msc3245.voice');

  /// By file name, else by what the sender's app says it is.
  bool isType(String extension) {
    if (!isAttachment) return false;
    // Some apps send files without a name.
    final name = filename?.toLowerCase() ?? '';
    if (name.endsWith('.$extension')) return true;
    final mimetype = event.content
        .tryGetMap<String, Object?>('info')
        ?.tryGet<String>('mimetype')
        ?.toLowerCase();
    return mimetype != null &&
        mimetype.split('/').last == (extension == 'jpg' ? 'jpeg' : extension);
  }

  bool has(SearchHas what) => switch (what) {
    SearchHas.link =>
      !isAttachment &&
          (_link.hasMatch(body) || _htmlLink.hasMatch(event.formattedText)),
    SearchHas.image => event.messageType == MessageTypes.Image,
    SearchHas.gif => isType('gif'),
    SearchHas.video => event.messageType == MessageTypes.Video,
    SearchHas.file => isAttachment,
    SearchHas.audio => event.messageType == MessageTypes.Audio && !_isVoice,
    SearchHas.voice => event.messageType == MessageTypes.Audio && _isVoice,
    SearchHas.sticker => event.type == EventTypes.Sticker,
    SearchHas.poll => event.type == PollEventContent.startType,
    SearchHas.location => event.messageType == MessageTypes.Location,
  };

  bool isKind(SearchIs what) => switch (what) {
    SearchIs.pinned => event.room.pinnedEventIds.contains(event.eventId),
    SearchIs.reply => event.inReplyToEventId(includingFallback: false) != null,
    SearchIs.thread => event.relationshipType == RelationshipTypes.thread,
    SearchIs.edited => isEdited,
  };

  bool get mentionsRoom => event.mentions.room;

  /// From the list of mentions, or for older apps the links in the text.
  Iterable<String> get mentionedUsers => {
    ...event.mentions.userIds,
    if (!event.content.containsKey('m.mentions'))
      for (final match in _userLink.allMatches(event.formattedText))
        ?_decoded(match[1]!),
  };

  /// Null for a link that isn't encoded properly, which anyone can send.
  static String? _decoded(String part) {
    try {
      return Uri.decodeComponent(part);
    } on ArgumentError {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// [original] with the text of [edit], still at its own place and time.
  factory SearchedEvent.edited(Event original, Event edit) {
    final content = edit.content.tryGetMap<String, Object?>('m.new_content');
    if (content == null) return SearchedEvent(original);
    final relation = original.content['m.relates_to'];
    return SearchedEvent(
      Event(
        type: original.type,
        content: {...content, 'm.relates_to': ?relation},
        eventId: original.eventId,
        senderId: original.senderId,
        originServerTs: original.originServerTs,
        unsigned: original.unsigned,
        status: original.status,
        room: original.room,
      ),
      isEdited: true,
    );
  }

  /// Whether [edit] is an edit that counts: only the author can make one.
  static bool isEditOf(Event original, Event edit) =>
      edit.senderId == original.senderId &&
      edit.type == original.type &&
      edit.relationshipType == RelationshipTypes.edit &&
      edit.relationshipEventId == original.eventId;
}
