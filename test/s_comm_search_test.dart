// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: invalid_use_of_internal_member

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_search/chat_search_page.dart';
import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/search/search_field.dart';
import 'package:fluffychat/s_comm/search/search_filter.dart';
import 'package:fluffychat/s_comm/search/search_query.dart';
import 'package:fluffychat/s_comm/search/search_result_text.dart';
import 'package:fluffychat/s_comm/search/search_session.dart';
import 'package:fluffychat/s_comm/search/search_suggestions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' hide Client;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only has the messages in [stored], newest first.
class _Database extends Fake implements DatabaseApi {
  final Map<String, List<Event>> stored = {};

  @override
  Future<List<Event>> getEventList(
    Room room, {
    int start = 0,
    bool onlySending = false,
    int? limit,
  }) async =>
      (stored[room.id] ?? []).skip(start).take(limit ?? 1 << 30).toList();

  @override
  Future<List<User>> getUsers(Room room) async => [];

  @override
  Future<void> storeEventUpdate(
    RoomId roomId,
    StrippedStateEvent event,
    EventUpdateType type,
    Client client,
  ) async {}

  @override
  Future<Event?> getEventById(EventId eventId, Room room) async =>
      stored[room.id]?.where((e) => e.eventId == eventId).firstOrNull;
}

class _Client extends Client {
  _Client(super.clientName, {required super.database, super.httpClient});

  @override
  UserId? get userID => const UserId('@me:example.org');
}

final _now = DateTime(2026, 12, 23, 15, 30); // A Wednesday.

void main() {
  late _Database database;
  late Client client;
  late Future<Response> Function(Request request) server;
  late List<Uri> requests;
  var nextId = 0;

  setUp(() {
    database = _Database();
    requests = [];
    server = (_) async => Response('{"errcode":"M_UNRECOGNIZED"}', 404);
    client =
        _Client(
            'test',
            database: database,
            httpClient: MockClient((request) {
              requests.add(request.url);
              return server(request);
            }),
          )
          ..homeserver = Uri.parse('https://example.org')
          ..bearerToken = 'token';
  });

  void state(
    Room room,
    String type,
    Map<String, Object?> content, [
    String key = '',
  ]) => room.setState(
    StrippedStateEvent(
      type: type,
      content: content,
      senderId: const UserId('@me:example.org'),
      stateKey: key,
    ),
  );

  Room addRoom(
    String name, {
    Map<String, String> members = const {
      '@me:example.org': 'Rhys',
      '@alice:example.org': 'Alice Liddell',
      '@bob:example.org': 'Bob',
    },
    String? alias,
    List<Room>? spaceOf,
    String? prevBatch,
  }) {
    final room = Room(
      id: RoomId('!${nextId++}:example.org'),
      client: client,
      prev_batch: prevBatch,
    );
    state(room, EventTypes.RoomName, {'name': name});
    if (alias != null) {
      state(room, EventTypes.RoomCanonicalAlias, {'alias': alias});
    }
    state(room, EventTypes.RoomCreate, {
      if (spaceOf != null) 'type': 'm.space',
    });
    for (final child in spaceOf ?? <Room>[]) {
      state(room, EventTypes.SpaceChild, {
        'via': ['example.org'],
      }, child.id);
    }
    for (final MapEntry(key: id, value: displayname) in members.entries) {
      state(room, EventTypes.RoomMember, {
        'membership': 'join',
        'displayname': displayname,
      }, id);
    }
    client.rooms.add(room);
    return room;
  }

  Event message(
    Room room,
    Object content, {
    String from = '@alice:example.org',
    DateTime? at,
    String type = EventTypes.Message,
    Map<String, Object?>? unsigned,
    String? id,
  }) => Event(
    type: type,
    content: content is String
        ? {'msgtype': 'm.text', 'body': content}
        : content as Map<String, Object?>,
    eventId: EventId(id ?? '\$${nextId++}'),
    senderId: UserId(from),
    originServerTs: at ?? _now,
    unsigned: unsigned,
    room: room,
  );

  Map<String, Object?> file(
    String name, {
    String msgtype = 'm.file',
    String? caption,
    String? mimetype,
  }) => {
    'msgtype': msgtype,
    'body': caption ?? name,
    if (caption != null) 'filename': name,
    'url': 'mxc://example.org/x',
    if (mimetype != null) 'info': {'mimetype': mimetype},
  };

  Map<String, Object?> edit(String id, String text) => {
    'msgtype': 'm.text',
    'body': '* $text',
    'm.new_content': {'msgtype': 'm.text', 'body': text},
    'm.relates_to': {'rel_type': 'm.replace', 'event_id': id},
  };

  MessageFilter filterFor(String text, List<Room> rooms) => MessageFilter(
    query: SearchQuery.parse(text),
    client: client,
    rooms: rooms,
    now: _now,
  );

  bool finds(String text, Event event) =>
      filterFor(text, [event.room]).matches(SearchedEvent(event));

  group('parsing', () {
    List<(String?, String, bool)> parse(String text) => [
      for (final t in SearchQuery.parse(text).tokens)
        (t.key?.label, t.value, t.negated),
    ];

    test('words, phrases and filters', () {
      expect(
        parse('hello "two words" from:alice -has:file in:"The Room" -no'),
        [
          (null, 'hello', false),
          (null, 'two words', false),
          ('from', 'alice', false),
          ('has', 'file', true),
          ('in', 'The Room', false),
          (null, 'no', true),
        ],
      );
    });

    test('a space after the colon, capitals, aliases and curly quotes', () {
      expect(parse('From: alice'), [('from', 'alice', false)]);
      expect(parse('ON:today file:x'), [
        ('during', 'today', false),
        ('filename', 'x', false),
      ]);
      expect(parse('from:“Alice Liddell”'), [('from', 'Alice Liddell', false)]);
      expect(parse('from: has:image'), [
        ('from', '', false),
        ('has', 'image', false),
      ]);
      expect(parse('from: -x'), [('from', '', false), (null, 'x', true)]);
    });

    test('pinned:true is is:pinned', () {
      expect(parse('pinned:true'), [('is', 'pinned', false)]);
      expect(parse('pinned:false'), [('is', 'pinned', true)]);
      expect(parse('from: pinned:true'), [
        ('from', '', false),
        ('is', 'pinned', false),
      ]);
    });

    test('text that only looks like a filter', () {
      for (final text in [
        'https://example.org',
        'file:///home/me',
        'note:this',
        '12:30',
        '--force',
        '-',
        ':D',
      ]) {
        expect(parse(text), [(null, text, false)], reason: text);
      }
      expect(parse('"from:alice"'), [(null, 'from:alice', false)]);
    });

    test('unfinished input', () {
      expect(SearchQuery.parse('  ').isEmpty, isTrue);
      expect(SearchQuery.parse('from:').isEmpty, isTrue);
      expect(SearchQuery.parse('"').isEmpty, isTrue);
      expect(parse('"half a phrase'), [(null, 'half a phrase', false)]);
      expect(parse('pinned:'), [('is', '', false)]);
    });

    test('says what is wrong', () {
      String? problem(String text) => SearchQuery.parse(text).problem(_now);
      expect(problem('from:nobody has:image is:reply on:2026'), isNull);
      expect(problem('has:'), isNull);
      expect(problem('has:cheese'), contains('has:cheese'));
      expect(problem('is:nice'), contains('is:nice'));
      expect(problem('before:banana'), contains('banana'));
      expect(problem('before:2026-02-30'), isNotNull);
    });
  });

  group('dates', () {
    void check(String text, DateTime start, DateTime end) => expect(
      SearchDates.parse(text, _now),
      (start: start, end: end),
      reason: text,
    );

    test('days, months and years', () {
      check('2026-12-24', DateTime(2026, 12, 24), DateTime(2026, 12, 25));
      check('2026/2/3', DateTime(2026, 2, 3), DateTime(2026, 2, 4));
      check('2025-12', DateTime(2025, 12), DateTime(2026));
      check('2025', DateTime(2025), DateTime(2026));
      check('today', DateTime(2026, 12, 23), DateTime(2026, 12, 24));
      check('Yesterday', DateTime(2026, 12, 22), DateTime(2026, 12, 23));
    });

    test('names mean the last one', () {
      check('monday', DateTime(2026, 12, 21), DateTime(2026, 12, 22));
      check('wed', DateTime(2026, 12, 16), DateTime(2026, 12, 17));
      check('sunday', DateTime(2026, 12, 20), DateTime(2026, 12, 21));
      check('december', DateTime(2026, 12), DateTime(2027));
      check('march 2024', DateTime(2024, 3), DateTime(2024, 4));
      expect(
        SearchDates.parse('march', DateTime(2026, 2))?.start,
        DateTime(2025, 3),
      );
    });

    test('ago', () {
      check('7d', DateTime(2026, 12, 16, 15, 30), _now);
      check('2w', DateTime(2026, 12, 9, 15, 30), _now);
      check('3m', DateTime(2026, 9, 23, 15, 30), _now);
      check('1y', DateTime(2025, 12, 23, 15, 30), _now);
      check('2h', DateTime(2026, 12, 23, 13, 30), _now);
    });

    test('not dates', () {
      for (final text in ['', 'x', '2026-13', '2026-00-01', '26-1-1', '7x']) {
        expect(SearchDates.parse(text, _now), isNull, reason: text);
      }
    });
  });

  group('matching', () {
    late Room room;
    setUp(() => room = addRoom('General'));

    test('all words, in any order and case', () {
      final event = message(room, 'The Quick brown fox');
      expect(finds('FOX quick', event), isTrue);
      expect(finds('fox slow', event), isFalse);
      expect(finds('"quick brown"', event), isTrue);
      expect(finds('"brown quick"', event), isFalse);
      expect(finds('fox -quick', event), isFalse);
      expect(finds('fox -slow', event), isTrue);
    });

    test('not in the message it replies to', () {
      final event = message(room, {
        'msgtype': 'm.text',
        'body': '> <@bob:example.org> the question\n\nthe answer',
        'm.relates_to': {
          'm.in_reply_to': {'event_id': r'$q'},
        },
      });
      expect(finds('answer is:reply', event), isTrue);
      expect(finds('question', event), isFalse);
    });

    test('from', () {
      final event = message(room, 'x');
      for (final name in [
        'alice',
        '@alice',
        '@alice:example.org',
        '"alice liddell"',
        'lidd',
      ]) {
        expect(finds('from:$name', event), isTrue, reason: name);
      }
      expect(finds('from:bob', event), isFalse);
      expect(finds('from:me', event), isFalse);
      expect(finds('-from:me', event), isTrue);
      expect(finds('from:bob from:alice', event), isTrue);
      expect(finds('-from:bob -from:alice', event), isFalse);
      expect(
        finds('from:me', message(room, 'x', from: '@me:example.org')),
        isTrue,
      );
    });

    test('a whole name leaves out longer ones', () {
      final other = addRoom(
        'Other',
        members: {'@bob:example.org': 'Bob', '@bobby:example.org': 'Bobby'},
      );
      final bobby = message(other, 'x', from: '@bobby:example.org');
      expect(finds('from:bob', bobby), isFalse);
      expect(finds('from:bobb', bobby), isTrue);
      // Not everyone on example.org.
      expect(finds('from:example', bobby), isFalse);
    });

    test('a name that several people have, in different rooms', () {
      final other = addRoom('Other', members: {});
      final filter = MessageFilter(
        query: SearchQuery.parse('from:alice'),
        client: client,
        rooms: [room, other],
        now: DateTime.now(),
      );
      // The other room's members are only loaded once it is searched.
      other.setState(
        StrippedStateEvent(
          type: EventTypes.RoomMember,
          senderId: UserId('@alice:example.com'),
          stateKey: '@alice:example.com',
          content: {'membership': 'join', 'displayname': 'Alice'},
        ),
      );
      for (final (where, id) in [
        (room, '@alice:example.org'),
        (other, '@alice:example.com'),
      ]) {
        final event = SearchedEvent(message(where, 'x', from: id));
        expect(filter.matches(event), isTrue, reason: id);
      }
    });

    test('someone called exactly that in one room changes no other', () {
      final a = addRoom('A', members: {'@alfred:example.org': 'Alfred'});
      final b = addRoom('B', members: {'@al:example.org': 'Al'});
      final filter = filterFor('from:al', [a, b]);
      bool from(Room where, String id) =>
          filter.matches(SearchedEvent(message(where, 'x', from: id)));
      expect(from(a, '@alfred:example.org'), isTrue);
      expect(from(b, '@al:example.org'), isTrue);
      expect(from(a, '@alfred:example.org'), isTrue);
    });

    test('me and whole IDs load no members', () {
      expect(filterFor('from:me', [room]).needsMembers, isFalse);
      expect(
        filterFor('mentions:@bob:example.org', [room]).needsMembers,
        isFalse,
      );
      expect(filterFor('from:bob', [room]).needsMembers, isTrue);
    });

    test('me is not someone called that', () {
      final other = addRoom(
        'Other',
        members: {'@bob:example.org': 'Me', '@me:example.com': 'Bob'},
      );
      for (final id in ['@bob:example.org', '@me:example.com']) {
        final event = message(other, 'x', from: id);
        expect(finds('from:me', event), isFalse, reason: id);
      }
    });

    test('mentions', () {
      final listed = message(room, {
        'msgtype': 'm.text',
        'body': 'hi Bob',
        'm.mentions': {
          'user_ids': ['@bob:example.org'],
        },
      });
      expect(finds('mentions:bob', listed), isTrue);
      expect(finds('mentions:me', listed), isFalse);
      expect(finds('mentions:room', listed), isFalse);
      final everyone = message(room, {
        'msgtype': 'm.text',
        'body': '@room hi',
        'm.mentions': {'room': true},
      });
      expect(finds('mentions:room', everyone), isTrue);
      final linked = message(room, {
        'msgtype': 'm.text',
        'body': 'Rhys: hi',
        'format': 'org.matrix.custom.html',
        'formatted_body':
            '<a href="https://matrix.to/#/@me:example.org">Rhys</a>: hi',
      });
      expect(finds('mentions:me', linked), isTrue);
      expect(finds('has:link', linked), isFalse);
      final broken = message(room, {
        'msgtype': 'm.text',
        'body': 'hi',
        'format': 'org.matrix.custom.html',
        'formatted_body': '<a href="https://matrix.to/#/@me%zz:example.org">hi',
      });
      expect(finds('mentions:me', broken), isFalse);
    });

    test('has, filename and ext', () {
      final pdf = message(room, file('Report.PDF', caption: 'as promised'));
      expect(finds('has:file filename:report ext:pdf', pdf), isTrue);
      expect(finds('ext:.pdf promised report', pdf), isTrue);
      expect(finds('ext:png ext:pdf', pdf), isTrue);
      expect(finds('ext:png', pdf), isFalse);
      expect(finds('has:image', pdf), isFalse);
      final picture = message(
        room,
        file('image', msgtype: 'm.image', mimetype: 'image/jpeg'),
      );
      expect(finds('has:image ext:jpg', picture), isTrue);
      expect(finds('has:file', picture), isTrue);
      expect(finds('has:video', picture), isFalse);
      final voice = message(room, {
        ...file('voice.ogg', msgtype: 'm.audio'),
        'org.matrix.msc3245.voice': <String, Object?>{},
      });
      expect(finds('has:voice -has:audio', voice), isTrue);
      final text = message(room, 'see https://example.org/a.pdf');
      expect(finds('has:link', text), isTrue);
      expect(finds('ext:pdf', text), isFalse);
      expect(finds('filename:a', text), isFalse);
      expect(finds('has:sticker', text), isFalse);
      // Some apps send files with no name at all.
      final nameless = message(room, {
        'msgtype': 'm.file',
        'url': 'mxc://example.org/x',
      });
      expect(finds('ext:pdf', nameless), isFalse);
      expect(finds('has:gif', nameless), isFalse);
      expect(finds('has:file', nameless), isTrue);
    });

    test('a broken mention link is skipped', () {
      final event = message(room, {
        'msgtype': 'm.text',
        'body': 'hi',
        'format': 'org.matrix.custom.html',
        'formatted_body':
            '<a href="https://matrix.to/#/%40bob%zz">x</a> '
            '<a href="https://matrix.to/#/%40bob%3Aexample.org">Bob</a>',
      });
      expect(finds('mentions:bob', event), isTrue);
      expect(finds('mentions:alice', event), isFalse);
    });

    test('polls', () {
      final poll = message(room, {
        PollEventContent.startType: {
          'max_selections': 1,
          'question': {'body': 'Lunch?'},
          'answers': [
            {'id': '1', PollEventContent.mTextJsonKey: 'Pizza'},
          ],
        },
      }, type: PollEventContent.startType);
      expect(finds('has:poll lunch pizza', poll), isTrue);
      expect(finds('has:poll sushi', poll), isFalse);
    });

    test('dates', () {
      bool on(String text, DateTime at) =>
          finds(text, message(room, 'x', at: at));
      final christmasEve = DateTime(2025, 12, 24, 18);
      expect(on('during:2025-12-24', christmasEve), isTrue);
      expect(on('during:2025', christmasEve), isTrue);
      expect(on('before:2025-12-24', christmasEve), isFalse);
      expect(on('before:2025-12-25', christmasEve), isTrue);
      expect(on('after:2025-12-24', christmasEve), isFalse);
      expect(on('after:2025-12-23', christmasEve), isTrue);
      expect(on('after:2025-12-01 before:2025-12-31', christmasEve), isTrue);
      expect(on('-during:2025-12', christmasEve), isFalse);
      expect(on('after:7d', DateTime(2026, 12, 17)), isTrue);
      expect(on('after:7d', DateTime(2026, 12, 15)), isFalse);
      expect(on('before:7d', DateTime(2026, 12, 15)), isTrue);
    });
  });

  group('scope', () {
    late Room general, random, other, space;
    setUp(() {
      general = addRoom('General', alias: '#general:example.org');
      random = addRoom('Random chat');
      other = addRoom('Generals of old');
      space = addRoom('Club', spaceOf: [random, general]);
    });

    SearchScope scope(String text, [Room? from]) => SearchScope.of(
      client,
      SearchQuery.parse(text),
      from,
      (room) => room.name,
    );

    test('the open room, unless in: says otherwise', () {
      expect(scope('x', general).rooms, [general]);
      expect(scope('x').rooms, [general, random, other]);
      expect(scope('in:random', general).rooms, [random]);
      expect(scope('in:all', general).rooms, [general, random, other]);
    });

    test('names, addresses and spaces', () {
      for (final name in ['general', '#general', '#general:example.org']) {
        expect(scope('in:$name').rooms, [general], reason: name);
      }
      expect(scope('in:"random chat"').rooms, [random]);
      expect(scope('in:${other.id}').rooms, [other]);
      expect(scope('in:gen').rooms, [general, other]);
      expect(scope('in:club').rooms.toSet(), {random, general});
      expect(scope('in:club -in:random').rooms, [general]);
      expect(scope('-in:club', general).rooms, [other]);
      expect(scope('x', space).rooms.toSet(), {random, general});
    });

    test('an unknown room', () {
      expect(scope('in:nowhere').problem, contains('nowhere'));
    });
  });

  group('session', () {
    SearchSession search(String text, List<Room> rooms) =>
        SearchSession(rooms: rooms, filter: filterFor(text, rooms));

    List<String> bodies(SearchSession session) => [
      for (final event in session.results) event.body,
    ];

    DateTime ago(int days) => _now.subtract(Duration(days: days));

    Response page(List<Event> events, String? end) => Response(
      jsonEncode({
        'chunk': [for (final event in events) event.toJson()],
        'start': 's',
        'end': ?end,
      }),
      200,
    );

    Event created(Room room, DateTime at) =>
        message(room, <String, Object?>{}, type: EventTypes.RoomCreate, at: at);

    /// `lastEvent`, from which a room's search starts.
    void newest(Room room) => room.lastEvent = database.stored[room.id]!.first;

    test('stored messages, then pages from the server', () async {
      final room = addRoom('General', prevBatch: 'p1');
      database.stored[room.id] = [
        message(room, 'cat 1', at: ago(1)),
        message(room, 'dog', at: ago(2)),
      ];
      newest(room);
      server = (request) async => switch (request.url.queryParameters['from']) {
        'p1' => page([message(room, 'cat 2', at: ago(3))], 'p2'),
        'p2' => page([message(room, 'cat 3', at: ago(4))], null),
        _ => Response('{}', 500),
      };
      final session = search('cat', [room]);
      await session.more(maxRequests: 1);
      expect(bodies(session), ['cat 1', 'cat 2']);
      expect(session.endReached, isFalse);
      expect(session.searchedUntil, ago(3));
      await session.more();
      expect(bodies(session), ['cat 1', 'cat 2', 'cat 3']);
      expect(session.endReached, isTrue);
      expect(session.isLoading, isFalse);
    });

    test('several rooms come out in order', () async {
      final a = addRoom('A', prevBatch: 'a1');
      final b = addRoom('B', prevBatch: 'b1');
      database.stored[a.id] = [message(a, 'x a1', at: ago(1))];
      database.stored[b.id] = [message(b, 'x b2', at: ago(2))];
      newest(a);
      newest(b);
      server = (request) async => switch (request.url.queryParameters['from']) {
        'a1' => page([
          message(a, 'x a3', at: ago(3)),
          message(a, 'x a9', at: ago(9)),
        ], null),
        'b1' => page([message(b, 'x b4', at: ago(4))], null),
        _ => Response('{}', 500),
      };
      final session = search('x', [a, b]);
      await session.more();
      expect(bodies(session), ['x a1', 'x b2', 'x a3', 'x b4', 'x a9']);
      expect(session.endReached, isTrue);
    });

    test('edits count, by their author only', () async {
      final room = addRoom('General');
      database.stored[room.id] = [
        message(
          room,
          edit(r'$one', 'hacked'),
          from: '@bob:example.org',
          at: ago(1),
        ),
        message(room, edit(r'$one', 'after'), at: ago(2)),
        message(room, edit(r'$one', 'between'), at: ago(3)),
        message(room, 'before', id: r'$one', at: ago(4)),
        created(room, ago(5)),
      ];
      newest(room);
      for (final (text, found) in [
        ('after', true),
        ('is:edited', true),
        ('before', false),
        ('between', false),
        ('hacked', false),
      ]) {
        final session = search(text, [room]);
        await session.more();
        expect(bodies(session), found ? ['after'] : isEmpty, reason: text);
        if (!found) continue;
        expect(session.results.single.eventId, r'$one');
        expect(session.results.single.originServerTs, ago(4));
      }
    });

    test('an edit sent along by the server counts', () async {
      final room = addRoom('General');
      final original = message(room, 'before', id: r'$one', at: ago(4));
      database.stored[room.id] = [
        message(
          room,
          'before',
          id: r'$one',
          at: ago(4),
          unsigned: {
            'm.relations': {
              'm.replace': message(
                room,
                edit(original.eventId, 'after'),
                at: ago(1),
              ).toJson(),
            },
          },
        ),
        created(room, ago(5)),
      ];
      newest(room);
      final session = search('after', [room]);
      await session.more();
      expect(bodies(session), ['after']);
    });

    test('deleted messages stay hidden', () async {
      final room = addRoom('General');
      database.stored[room.id] = [
        message(
          room,
          'secret',
          at: ago(1),
          unsigned: {'redacted_because': message(room, 'x').toJson()},
        ),
        created(room, ago(5)),
      ];
      newest(room);
      final session = search('-nothing', [room]);
      await session.more();
      expect(session.results, isEmpty);
    });

    test('stops at after:', () async {
      final room = addRoom('General', prevBatch: 'p1');
      database.stored[room.id] = [
        message(room, 'x new', at: ago(1)),
        message(room, 'x old', at: ago(30)),
      ];
      newest(room);
      final session = search('x after:7d', [room]);
      await session.more();
      expect(bodies(session), ['x new']);
      expect(session.endReached, isTrue);
      expect(requests, isEmpty);
    });

    test('skips to before:', () async {
      final room = addRoom('General', prevBatch: 'p1');
      database.stored[room.id] = [message(room, 'x new', at: ago(1))];
      newest(room);
      server = (request) async {
        final path = request.url.path;
        if (path.endsWith('/timestamp_to_event')) {
          return Response('{"event_id":"\$there","origin_server_ts":1}', 200);
        }
        if (path.contains('/context/')) return Response('{"end":"there"}', 200);
        return request.url.queryParameters['from'] == 'there'
            ? page([message(room, 'x old', at: ago(400))], null)
            : Response('{}', 500);
      };
      final session = search('x before:1y', [room]);
      await session.more();
      expect(bodies(session), ['x old']);
      expect(requests, hasLength(3));
    });

    test('goes the long way if it can not skip', () async {
      final room = addRoom('General', prevBatch: 'p1');
      database.stored[room.id] = [message(room, 'x new', at: ago(1))];
      newest(room);
      server = (request) async => request.url.path.endsWith('/messages')
          ? page([message(room, 'x old', at: ago(400))], null)
          : Response('{"errcode":"M_UNRECOGNIZED"}', 404);
      final session = search('x before:1y', [room]);
      await session.more();
      expect(bodies(session), ['x old']);
    });

    test('pinned messages are fetched directly', () async {
      final room = addRoom('General', prevBatch: 'p1');
      state(room, EventTypes.RoomPinnedEvents, {
        'pinned': [r'$old', r'$gone'],
      });
      database.stored[room.id] = [
        message(room, 'not pinned', at: ago(1)),
        message(room, 'pinned', id: r'$old', at: ago(2)),
      ];
      newest(room);
      final session = search('is:pinned', [room]);
      await session.more();
      expect(bodies(session), ['pinned']);
      expect(session.endReached, isTrue);
      expect(requests.where((r) => r.path.endsWith('/messages')), isEmpty);
    });

    test('a failed page can be tried again', () async {
      final room = addRoom('General', prevBatch: 'p1');
      database.stored[room.id] = [message(room, 'x new', at: ago(1))];
      newest(room);
      server = (_) async => throw ClientException('offline');
      final session = search('x', [room]);
      await session.more();
      expect(session.error, isNotNull);
      expect(session.endReached, isFalse);
      server = (_) async => page([message(room, 'x old', at: ago(2))], null);
      await session.more();
      expect(session.error, isNull);
      expect(bodies(session), ['x new', 'x old']);
    });

    test('a room that refuses does not hold up the others', () async {
      final a = addRoom('A', prevBatch: 'a1');
      final b = addRoom('B', prevBatch: 'b1');
      database.stored[a.id] = [message(a, 'x a', at: ago(1))];
      database.stored[b.id] = [message(b, 'x b', at: ago(2))];
      newest(a);
      newest(b);
      server = (request) async => request.url.queryParameters['from'] == 'a1'
          ? Response('{"errcode":"M_FORBIDDEN","error":"no"}', 403)
          : page([message(b, 'x b old', at: ago(3))], null);
      final session = search('x', [a, b]);
      await session.more();
      expect(bodies(session), ['x a', 'x b', 'x b old']);
      expect(session.failedRooms, 1);
      expect(session.endReached, isTrue);
    });

    test('members are loaded before names are compared', () async {
      final room = addRoom('General', members: {'@me:example.org': 'Rhys'});
      room.summary.mJoinedMemberCount = 2;
      database.stored[room.id] = [
        message(room, 'x', at: ago(1)),
        created(room, ago(2)),
      ];
      newest(room);
      server = (request) async => request.url.path.endsWith('/members')
          ? Response(
              jsonEncode({
                'chunk': [
                  {
                    'type': 'm.room.member',
                    'content': {
                      'membership': 'join',
                      'displayname': 'Queen of Hearts',
                    },
                    'event_id': r'$m',
                    'sender': '@alice:example.org',
                    'state_key': '@alice:example.org',
                    'origin_server_ts': 1,
                  },
                ],
              }),
              200,
            )
          : Response('{}', 500);
      final session = search('from:"queen of hearts"', [room]);
      await session.more();
      expect(session.error, isNull);
      expect(bodies(session), ['x']);
    });

    test('closing it while it runs', () async {
      final room = addRoom('General', prevBatch: 'p1');
      database.stored[room.id] = [message(room, 'x', at: ago(1))];
      newest(room);
      server = (_) async => page([message(room, 'x', at: ago(2))], 'p1');
      final session = search('x', [room]);
      final running = session.more();
      session.dispose();
      await running;
    });
  });

  group('suggestions', () {
    late Room room;
    setUp(() {
      room = addRoom('General');
      addRoom('Movie night');
    });

    TextEditingValue typed(String text) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );

    List<SearchSuggestion> suggest(TextEditingValue value) =>
        SearchSuggestion.forValue(
          value,
          client: client,
          rooms: [room],
          nameOf: (room) => room.name,
        );

    String accept(String text, int index) {
      final value = typed(text);
      return suggest(value)[index].applyTo(value).text;
    }

    test('filters', () {
      expect(accept('hi fr', 0), 'hi from:');
      expect(accept('-ha', 0), '-has:');
      expect(suggest(typed('hello')), isEmpty);
      expect(suggest(typed('')), isEmpty);
    });

    test('values', () {
      expect(accept('from:al', 0), 'from:alice ');
      expect(accept('from:lid', 0), 'from:alice ');
      expect(accept('from:', 0), 'from:me ');
      expect(accept('mentions:ro', 0), 'mentions:room ');
      expect(accept('in:movie', 0), 'in:"Movie night" ');
      expect(accept('in:"movie n', 0), 'in:"Movie night" ');
      expect(accept('has:im', 0), 'has:image ');
      expect(accept('is:p', 0), 'is:pinned ');
      expect(accept('during:y', 0), 'during:yesterday ');
      expect(suggest(typed('before:')).last.pickDate, isTrue);
      expect(suggest(typed('has:image')), isEmpty);
    });

    test('in the middle of the text', () {
      const value = TextEditingValue(
        text: 'from:al cats',
        selection: TextSelection.collapsed(offset: 7),
      );
      final result = suggest(value).first.applyTo(value);
      expect(result.text, 'from:alice cats');
      expect(result.selection.baseOffset, 11);
    });
  });

  testWidgets('typing, completing and searching', (tester) async {
    final room = addRoom('General');
    final controller = SearchTextController();
    final focusNode = FocusNode();
    var searches = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        home: Scaffold(
          body: SearchField(
            controller: controller,
            focusNode: focusNode,
            client: client,
            rooms: () => [room],
            problem: null,
            onSubmitted: () => searches++,
            child: const SizedBox(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(focusNode.hasFocus, isTrue);

    // Enter searches as long as no suggestion is picked.
    await tester.enterText(find.byType(TextField), 'ha');
    await tester.pump();
    expect(find.textContaining('has: '), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect((controller.text, searches), ('ha', 1));
    expect(find.textContaining('has: '), findsNothing);
    expect(focusNode.hasFocus, isTrue);

    // Tab takes the first one, and the arrows with Enter another.
    await tester.enterText(find.byType(TextField), 'h');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(controller.text, 'has:');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect((controller.text, searches), ('has:image ', 1));

    // The buttons add a filter to what's there.
    await tester.tap(find.widgetWithText(ActionChip, 'has:'));
    await tester.pump();
    expect(controller.text, 'has:image has:');
    await tester.tap(find.textContaining('Any attachment'));
    await tester.pump();
    expect(controller.text, 'has:image has:file ');
    expect(focusNode.hasFocus, isTrue);

    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    focusNode.dispose();
  });

  test('the address of a search', () {
    final uri = Uri.parse(ChatSearchPage.location(roomId: '!a:b.c'));
    expect(uri.path, startsWith('/rooms/'));
    expect(uri.pathSegments, ['rooms', '!a:b.c', 'search']);
    // The chat under it is the same as without the search.
    final chat = Uri.parse('/rooms/!a:b.c');
    expect(ChatSearchPage.chatUri(uri), chat);
    expect(ChatSearchPage.chatUri(chat), chat);
    expect(ChatSearchPage.location(), '/rooms/search');
  });

  test('joining a call is not part of the address of a chat', () {
    expect(
      ChatSearchPage.chatUri(Uri.parse('/rooms/!a:b.c?action=call')),
      Uri.parse('/rooms/!a:b.c'),
    );
    expect(
      ChatSearchPage.chatUri(Uri.parse('/rooms/!a:b.c?client=x&action=call')),
      Uri.parse('/rooms/!a:b.c?client=x'),
    );
  });

  testWidgets('a card shows its title, not its source', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    final event = message(
      addRoom('General'),
      '<card><title>Build 42</title><text>ok</text></card>',
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        home: SearchResultText(event: event, highlights: const []),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Build 42', findRichText: true), findsOneWidget);
    expect(find.textContaining('<card', findRichText: true), findsNothing);
  });

  testWidgets('links stay in Latin letters with the runic font', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await SCommSettings.font.setItem(SCommFont.runic.name);
    addTearDown(SCommSettings.font.reset);
    final event = message(addRoom('General'), 'see https://example.org/Abc');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        home: SearchResultText(event: event, highlights: const []),
      ),
    );
    await tester.pumpAndSettle();
    final fonts = <String?, String?>{};
    tester
        .widget<RichText>(
          find.descendant(
            of: find.byType(Expanded),
            matching: find.byType(RichText),
          ),
        )
        .text
        .visitChildren((span) {
          if (span is TextSpan && span.text != null) {
            fonts[span.text] = span.style?.fontFamily;
          }
          return true;
        });
    expect(fonts, {
      'see ': null,
      'https://example.org/Abc': SCommFonts.jetBrainsMono,
    });
  });

  test('marks the words that were found', () {
    expect(SearchResultText.split('A cat, a CAT (?)', ['cat', '(?)']), [
      ('A ', false),
      ('cat', true),
      (', a ', false),
      ('CAT', true),
      (' ', false),
      ('(?)', true),
    ]);
    expect(SearchResultText.split('plain', []), [('plain', false)]);
  });
}
