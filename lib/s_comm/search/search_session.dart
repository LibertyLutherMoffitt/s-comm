// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:fluffychat/s_comm/search/search_filter.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// One running search, through any number of rooms at once, newest messages
/// first.
///
/// Messages are read, decrypted and compared on this device: a homeserver
/// can't search encrypted rooms. So it goes back through each room's
/// history a page at a time, first what is stored here, then from the server.
class SearchSession extends ChangeNotifier {
  final List<RoomSearcher> _rooms;

  SearchSession({required List<Room> rooms, required MessageFilter filter})
    : _rooms = [for (final room in rooms) RoomSearcher(room, filter)];

  @visibleForTesting
  SearchSession.of(this._rooms);

  /// Found, in order, newest first.
  final List<Event> results = [];

  bool isLoading = false;
  bool _disposed = false;
  Object? error;

  /// Rooms that were left out because their server refused.
  int failedRooms = 0;

  bool get endReached => _rooms.every((r) => r.done) && error == null;

  /// How far back all rooms have been searched.
  DateTime? get searchedUntil => _started
      ? _rooms.where((r) => !r.done).map((r) => r.searchedUntil).maxOrNull
      : null;
  bool _started = false;

  /// Goes on until there are [enough] more results, but asks the servers for
  /// at most [maxRequests] pages. Then it's up to the user to go on.
  Future<void> more({int enough = 25, int maxRequests = 8}) async {
    if (isLoading || _disposed || endReached) return;
    isLoading = true;
    error = null;
    notifyListeners();
    final target = results.length + enough;
    var requests = 0;
    try {
      while (results.length < target && requests < maxRequests) {
        // Always the room that is the least far back, so that results come
        // out in order and quiet rooms aren't read before they matter.
        final next = maxBy(
          _rooms.where((r) => !r.done),
          (r) => r.searchedUntil,
        );
        if (next == null) break;
        try {
          if (await next.advance()) requests++;
        } on MatrixException catch (e, s) {
          // One room that can't be read shouldn't hide the others' messages.
          if (_rooms.length == 1) rethrow;
          Logs().w('Can not search ${next.room.id}', e, s);
          next.done = true;
          failedRooms++;
          requests++;
        }
        if (_disposed) return;
        _started = true;
        _collect();
        notifyListeners();
      }
    } catch (e, s) {
      Logs().w('Search failed', e, s);
      error = e;
    }
    if (_disposed) return;
    isLoading = false;
    notifyListeners();
  }

  /// Takes over what the rooms found, as far back as all have been searched.
  void _collect() {
    final until = _rooms
        .where((r) => !r.done)
        .map((r) => r.searchedUntil)
        .maxOrNull;
    final found = <Event>[];
    for (final room in _rooms) {
      room.found.removeWhere((event) {
        if (until != null && event.originServerTs.isBefore(until)) return false;
        found.add(event);
        return true;
      });
    }
    results.addAll(
      found.sorted((a, b) => b.originServerTs.compareTo(a.originServerTs)),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Goes back through one room for a [SearchSession].
class RoomSearcher {
  final Room room;
  final MessageFilter filter;

  RoomSearcher(this.room, this.filter)
    : searchedUntil = room.latestEventReceivedTime {
    final after = filter.after;
    if (after != null && searchedUntil.isBefore(after)) done = true;
  }

  static const _pageSize = 500;

  /// Found but not yet taken by the session.
  final List<Event> found = [];

  /// Everything newer than this has been searched.
  DateTime searchedUntil;
  bool done = false;

  bool _storedSearched = false;
  String? _nextBatch;

  final Set<EventId> _seen = {};

  /// The last edit of each message by each person (only the author's counts).
  /// Going back, edits come up before their message.
  final Map<(EventId, String), Event> _edits = {};

  late final Set<UserId> _ignored = room.client.ignoredUsers.toSet();

  /// Searches the next stretch. Returns whether it had to ask the server.
  Future<bool> advance() async {
    if (!_membersLoaded && filter.needsMembers) await _loadMembers();
    if (filter.onlyPinned) {
      await _searchPinned();
      done = true;
      return true;
    }
    if (!_storedSearched) {
      await _searchStored();
      _storedSearched = true;
      return false;
    }
    await _searchServer();
    return true;
  }

  bool _membersLoaded = false;

  Future<void> _loadMembers() async {
    _membersLoaded = true;
    if (room.participantListComplete) return;
    try {
      await room.requestParticipants(
        const [Membership.join, Membership.invite, Membership.knock],
        true,
        // Otherwise only encrypted rooms remember them.
        true,
      );
    } on MatrixException catch (e) {
      Logs().d('Unable to load the members of ${room.id}', e);
    } catch (_) {
      // Offline: try again with the rest.
      _membersLoaded = false;
      rethrow;
    }
  }

  Future<void> _searchPinned() async {
    final events = await Future.wait(
      room.pinnedEventIds.map((id) async {
        try {
          return await room.getEventById(id);
        } on MatrixException catch (e) {
          // Gone, or from before we joined.
          Logs().d('No pinned message $id', e);
          return null;
        }
      }),
    );
    for (final event in events.nonNulls) {
      await _visit(event);
    }
  }

  Future<void> _searchStored() async {
    for (var start = 0; !done; start += _pageSize) {
      final events = await room.client.database.getEventList(
        room,
        start: start,
        limit: _pageSize,
      );
      if (events.isEmpty) break;
      for (final event in events) {
        await _visit(await _decrypted(event));
      }
      _wentBackTo(events.map((e) => e.originServerTs));
      if (events.last.type == EventTypes.RoomCreate) done = true;
    }
    if (done) return;
    _nextBatch = await _skipToBefore() ?? room.prev_batch;
  }

  Future<Event> _decrypted(Event event) async =>
      event.type == EventTypes.Encrypted
      ? await room.client.encryption?.decryptRoomEvent(event) ?? event
      : event;

  Future<void> _searchServer() async {
    final page = await room.searchEvents(
      searchFunc: (_) => true,
      nextBatch: _nextBatch,
      limit: _pageSize,
      includeEventTypes: {...SearchedEvent.types, EventTypes.Encrypted},
    );
    for (final event in page.events) {
      await _visit(event);
    }
    // The page's own end also counts if nothing in it could be decrypted.
    _wentBackTo(
      page.events.isEmpty
          ? [?page.searchedUntil]
          : page.events.map((e) => e.originServerTs),
    );
    if (page.nextBatch == null || page.nextBatch == _nextBatch) done = true;
    _nextBatch = page.nextBatch;
  }

  void _wentBackTo(Iterable<DateTime> times) {
    if (times.isEmpty) return;
    // The middle one of the last few: a single message with a wrong clock
    // shouldn't end the search.
    final last = times.toList().reversed.take(9).sorted();
    final until = last[(last.length - 1) ~/ 2];
    if (until.isBefore(searchedUntil)) searchedUntil = until;
    final after = filter.after;
    if (after != null && until.isBefore(after)) done = true;
  }

  /// With a `before:` further back than what is stored here, the place in the
  /// history to go on from, instead of reading everything in between.
  Future<String?> _skipToBefore() async {
    final before = filter.before;
    if (before == null || !before.isBefore(searchedUntil)) return null;
    try {
      final next = await room.client.getEventByTimestamp(
        room.id,
        before.millisecondsSinceEpoch,
        Direction.f,
      );
      final context = await room.client.getEventContext(
        room.id,
        next.eventId,
        limit: 0,
      );
      searchedUntil = before;
      return context.end;
    } catch (e) {
      // Not every server can do this. Then it just takes longer.
      Logs().d('Can not skip to $before in ${room.id}', e);
      return null;
    }
  }

  Future<void> _visit(Event event) async {
    if (!SearchedEvent.types.contains(event.type)) return;
    if (event.redacted || _ignored.contains(event.senderId)) return;
    if (!_seen.add(event.eventId)) return;
    if (event.relationshipType == RelationshipTypes.edit) {
      final target = event.relationshipEventId;
      if (target != null) {
        _edits.putIfAbsent((target, event.senderId), () => event);
      }
      return;
    }
    final searched = await _withEdit(event);
    if (!filter.matches(searched)) return;
    found.add(searched.event);
    if (room.getState(EventTypes.RoomMember, event.senderId) != null) return;
    try {
      // For the name and picture next to the result.
      await event.fetchSenderUser();
    } catch (e) {
      Logs().d('Unable to load ${event.senderId}', e);
    }
  }

  Future<SearchedEvent> _withEdit(Event event) async {
    final edit =
        _edits.remove((event.eventId, event.senderId)) ??
        await _bundledEdit(event);
    return edit != null && SearchedEvent.isEditOf(event, edit)
        ? SearchedEvent.edited(event, edit)
        : SearchedEvent(event);
  }

  /// The edit that the server sends along with a message.
  Future<Event?> _bundledEdit(Event event) async {
    final json = event.unsigned
        ?.tryGetMap<String, Object?>('m.relations')
        ?.tryGetMap<String, Object?>(RelationshipTypes.edit);
    if (json == null || json['content'] is! Map) return null;
    try {
      return await _decrypted(Event.fromJson(json, room));
    } catch (e) {
      Logs().d('Unreadable edit of ${event.eventId}', e);
      return null;
    }
  }
}
