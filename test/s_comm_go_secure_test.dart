// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';
import 'dart:math';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/feed_share/feed_article.dart';
import 'package:fluffychat/s_comm/go_secure/chat_actions.dart';
import 'package:fluffychat/s_comm/go_secure/cipher.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:fluffychat/s_comm/scheduled_send.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';
// ignore: implementation_imports
import 'package:matrix/src/utils/markdown.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'utils/mini_homeserver.dart';
import 'utils/set_up_vodozemac.dart';

/// These run against [MiniHomeserver], or against a real one that lets
/// anybody register:
///
///     GO_SECURE_HOMESERVER=http://localhost:8008 \
///       flutter test test/s_comm_go_secure_test.dart
final _realServer = Platform.environment['GO_SECURE_HOMESERVER'];

class _Person {
  final Client client;
  _Person(this.client);

  GoSecure get goSecure => GoSecure.of(client);
  String get id => client.userID!;

  Future<void> sync([int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await client.oneShotSync(timeout: Duration.zero);
      // Go Secure handles what came in on its own time.
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  /// Says something in the thread that is open, as the chat would: "Go secure"
  /// opens the new one. The same for everybody in a test.
  static EventId? thread;
  Future<void> say(
    Room room,
    String text, {
    Event? inReplyTo,
    EventId? editEventId,
    Event? editedFrom,
    List<Map<String, Object?>> linkPreviews = const [],
  }) async {
    final sent = await goSecure.sendText(
      room,
      text,
      inReplyTo: inReplyTo,
      editEventId: editEventId,
      editedFrom: editedFrom,
      linkPreviews: linkPreviews,
      threadRootEventId: thread,
    );
    if (text.toLowerCase().startsWith('go secure')) thread = EventId(sent!);
  }

  Room room(String id) => client.getRoomById(RoomId(id))!;

  Future<Event> last(String roomId) async {
    final timeline = await room(roomId).getTimeline();
    final event = timeline.events.firstWhere(
      (e) => e.type == EventTypes.Message,
    );
    timeline.cancelSubscriptions();
    return event;
  }
}

Matcher _problem(GoSecureProblem problem) => throwsA(
  isA<GoSecureException>().having((e) => e.problem, 'problem', problem),
);

void main() {
  late MiniHomeserver server;
  final people = <_Person>[];

  setUpAll(() async {
    await setUpVodozemac();
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    if (_realServer != null) HttpOverrides.global = null;
  });

  setUp(() {
    server = MiniHomeserver();
    _Person.thread = null;
  });

  tearDown(() async {
    for (final person in people) {
      await person.client.dispose();
    }
    people.clear();
  });

  var count = 0;
  Future<_Person> join(String name) async {
    final n = count++;
    final client = Client(
      '$name$n',
      httpClient: _realServer == null ? server.client() : http.Client(),
      database: await MatrixSdkDatabase.init(
        '$name$n',
        database: await databaseFactoryFfi.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        ),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    client.backgroundSync = false;
    GoSecure.of(client);
    client.homeserver = Uri.parse(_realServer ?? 'https://localhost');
    await client.register(
      username: _realServer == null
          ? name
          : '$name${Random().nextInt(1 << 32)}',
      password: 'correct horse battery staple',
      auth: _realServer == null
          ? null
          : AuthenticationData(type: 'm.login.dummy'),
    );
    final person = _Person(client);
    people.add(person);
    await person.sync();
    return person;
  }

  Future<String> roomOf(List<_Person> members, {bool encrypted = true}) async {
    final id = await members.first.client.createRoom(
      invite: [for (final m in members.skip(1)) m.client.userID!],
      preset: CreateRoomPreset.privateChat,
      initialState: [
        if (encrypted)
          StateEvent(
            type: EventTypes.Encryption,
            content: {'algorithm': AlgorithmTypes.megolmV1AesSha2},
          ),
      ],
    );
    for (final m in members.skip(1)) {
      await m.sync();
      await m.client.joinRoomById(id);
    }
    for (var i = 0; i < 2; i++) {
      for (final m in members) {
        await m.sync();
      }
    }
    return id;
  }

  Future<void> syncAll() async {
    for (var i = 0; i < 2; i++) {
      for (final p in people) {
        await p.sync();
      }
    }
  }

  for (final encrypted in [true, false]) {
    test('only the people mentioned can read, until somebody goes insecure '
        '(${encrypted ? 'encrypted' : 'unencrypted'} room)', () async {
      final alice = await join('alice');
      final bob = await join('bob');
      final carol = await join('carol');
      final roomId = await roomOf([alice, bob, carol], encrypted: encrypted);

      await alice.say(alice.room(roomId), 'Go secure ${bob.id}');
      await syncAll();

      final session = alice.goSecure.activeIn(roomId, _Person.thread)!;
      expect(session.members, {alice.id, bob.id});
      expect(session.joined, {alice.id, bob.id}, reason: 'bob confirmed');
      expect(bob.goSecure.activeIn(roomId, _Person.thread)?.id, session.id);
      expect(carol.goSecure.activeIn(roomId, _Person.thread), isNull);
      expect(
        (await carol.last(roomId)).body,
        'Go secure ${bob.id}',
        reason: 'everybody sees the announcement',
      );

      // Both directions, and nobody else.
      for (final (from, to) in [(alice, bob), (bob, alice)]) {
        await from.say(from.room(roomId), 'Psst **now** 🍉');
        await syncAll();
        final received = await to.last(roomId);
        expect(received.senderId, from.id);
        expect(GoSecure.isSignal(received), isTrue);
        expect(to.goSecure.open(received)?.text, 'Psst **now** 🍉');

        final overheard = await carol.last(roomId);
        expect(carol.goSecure.canOpen(overheard), isFalse);
        expect(carol.goSecure.open(overheard), isNull);
        expect(overheard.content.toString(), isNot(contains('Psst')));
        expect(
          overheard.body,
          matches(RegExp(r'^\d+ = [A-Z]{3} [A-Z]{3} =\n([A-Z]{5} ?)+$')),
        );
      }
      final sealed = await bob.last(roomId);

      await bob.say(bob.room(roomId), 'Go insecure');
      await syncAll();
      for (final p in [alice, bob]) {
        expect(p.goSecure.activeIn(roomId, _Person.thread), isNull);
        expect(p.goSecure.open(sealed), isNull, reason: 'burned');
        expect(p.goSecure.keyLostIn(roomId, _Person.thread), isFalse);
      }
      expect(alice.goSecure.endedByOther(roomId, _Person.thread), isTrue);
      expect(bob.goSecure.endedByOther(roomId, _Person.thread), isFalse);

      // Until Alice knows, nothing goes out in the clear. Also not after a
      // restart, or from a notification or another chat.
      expect(
        AppSettings.store.getStringList(
          'top.ws42.scomm.go_secure.ended_threads.${alice.client.clientName}',
        ),
        ['$roomId ${_Person.thread}'],
      );
      final room = alice.room(roomId);
      final ended = _problem(GoSecureProblem.bubbleEnded);
      await expectLater(alice.say(room, 'Psst'), ended);
      await goSecureReply(room, 'Psst', eventId: sealed.eventId);
      final draft = 'draft_$roomId ${_Person.thread}';
      expect(AppSettings.store.getString(draft), 'Psst');
      expect(AppSettings.store.getString('draft_$roomId'), isNull);
      await AppSettings.store.remove(draft);
      await syncAll();
      expect((await carol.last(roomId)).body, 'Go insecure');

      await alice.goSecure.acknowledgeEnd(roomId, _Person.thread!);
      await alice.say(room, 'Out in the open');
      await syncAll();
      expect((await carol.last(roomId)).body, 'Out in the open');
    });
  }

  test('no way of sending text gets around the bubble', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    final room = alice.room(roomId);
    await alice.say(room, 'Before');
    await syncAll();
    final before = await bob.last(roomId);
    await alice.say(room, 'Go secure ${bob.id}');
    await syncAll();

    Future<Event> received(Future<void> sending) async {
      await sending;
      await syncAll();
      final event = await bob.last(roomId);
      expect(event.content.toString(), isNot(contains('secret')));
      return event;
    }

    for (final command in ['me', 'plain', 'html', 'send', 'ME']) {
      final event = await received(alice.say(room, '/$command a secret'));
      final text = bob.goSecure.open(event)!;
      expect(text.text, 'a secret');
      expect(text.emote, command.toLowerCase() == 'me');
    }
    // Not a command, so it's text.
    var event = await received(alice.say(room, '/usr is secret'));
    expect(bob.goSecure.open(event)?.text, '/usr is secret');

    event = await received(alice.say(room, 'secret reply', inReplyTo: before));
    expect(event.inReplyToEventId(), before.eventId);
    expect(bob.goSecure.open(event)?.text, 'secret reply');

    // An edit, as the timeline shows it.
    final original = event.eventId;
    await alice.say(
      room,
      'edited secret',
      editEventId: original,
      editedFrom: (await alice.last(roomId)),
    );
    await syncAll();
    final timeline = await bob.room(roomId).getTimeline();
    final edited = timeline.events
        .firstWhere((e) => e.eventId == original)
        .getDisplayEvent(timeline);
    expect(edited.content.toString(), isNot(contains('secret reply')));
    expect(GoSecure.isSignal(edited), isTrue);
    expect(bob.goSecure.open(edited)?.text, 'edited secret');
    timeline.cancelSubscriptions();

    expect(
      () => alice.say(room, 'secret' * 2000),
      throwsA(
        isA<GoSecureException>().having(
          (e) => e.problem,
          'problem',
          GoSecureProblem.tooLong,
        ),
      ),
    );
  });

  test('link previews only go along in the clear', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    final room = alice.room(roomId);
    const text = 'See https://secret.example';
    Future<Event> send() async {
      await alice.say(
        room,
        text,
        linkPreviews: [
          {'matched_url': 'https://secret.example', 'og:title': 'Secret'},
        ],
      );
      await syncAll();
      return bob.last(roomId);
    }

    final clear = await send();
    expect(clear.body, text);
    expect(SCommLinkPreviews.of(clear).single['og:title'], 'Secret');

    // Also if they were made before the bubble came on.
    await alice.say(room, 'Go secure ${bob.id}');
    await syncAll();
    final sealed = await send();
    expect(sealed.content.toString().toLowerCase(), isNot(contains('secret.')));
    expect(sealed.content.containsKey(SCommLinkPreviews.key), isFalse);
    expect(bob.goSecure.open(sealed)?.text, text);
  });

  test('a refused message is reported, and the next one still goes', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final room = alice.room(await roomOf([alice, bob]));
    // The first two wait for a preview, which nothing answers.
    final refused = SCommLinkPreviews.send(
      room,
      'http://127.0.0.1:1/one',
      withPreviews: true,
      deliver: (_) async =>
          throw const GoSecureException(GoSecureProblem.bubbleEnded),
    );
    final sent = <String>[];
    final second = SCommLinkPreviews.send(
      room,
      'http://127.0.0.1:1/two',
      withPreviews: true,
      deliver: (_) async => sent.add('two'),
    );
    final third = SCommLinkPreviews.send(
      room,
      'three',
      withPreviews: true,
      deliver: (_) async => sent.add('three'),
    );
    await expectLater(refused, _problem(GoSecureProblem.bubbleEnded));
    await Future.wait([second, third]);
    expect(sent, ['two', 'three']);
  });

  test('knows when a draft may be meant for a bubble', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob], encrypted: false);
    final room = alice.room(roomId);
    expect(goSecureKeepsDraft(room, thread: _Person.thread), isFalse);

    await alice.say(room, 'Go secure ${bob.id}');
    await syncAll();
    expect(goSecureKeepsDraft(room, thread: _Person.thread), isTrue);
    await alice.say(room, 'Psst');
    await syncAll();
    final sealed = await alice.last(roomId);

    // Ended by somebody else: until Alice confirms it.
    await bob.say(bob.room(roomId), 'Go insecure');
    await syncAll();
    expect(goSecureKeepsDraft(room, thread: _Person.thread), isTrue);
    await alice.goSecure.acknowledgeEnd(roomId, _Person.thread!);
    expect(goSecureKeepsDraft(room, thread: _Person.thread), isFalse);
    expect(
      goSecureKeepsDraft(room, thread: _Person.thread, editEvent: sealed),
      isTrue,
      reason: 'the text of a sealed message',
    );
  });

  test('mentions still notify, and nothing else is readable', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    final room = alice.room(roomId);
    await alice.say(room, 'Go secure ${bob.id}');
    final content = alice.goSecure.sealContent(
      alice.goSecure.activeIn(roomId, _Person.thread)!,
      room,
      'Look here, ${bob.id}.',
    );
    expect(content['m.mentions'], {
      'user_ids': [bob.id],
    });
  });

  test(
    'a signal is worthless in another room or from another sender',
    () async {
      final alice = await join('alice');
      final bob = await join('bob');
      final roomId = await roomOf([alice, bob]);
      await alice.say(alice.room(roomId), 'Go secure ${bob.id}');
      await syncAll();
      await alice.say(alice.room(roomId), 'Mine');
      await syncAll();
      final signal = await bob.last(roomId);
      expect(bob.goSecure.open(signal)?.text, 'Mine');
      final stolen = Event(
        content: signal.content,
        type: signal.type,
        eventId: EventId('\$stolen'),
        senderId: bob.client.userID!,
        originServerTs: DateTime.now(),
        room: signal.room,
      );
      expect(bob.goSecure.open(stolen), isNull);
    },
  );

  test('the chat stays open, and each thread has its own people', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final carol = await join('carol');
    final roomId = await roomOf([alice, bob, carol]);
    Future<EventId> secure(_Person by, List<_Person> others) async {
      final root = await by.goSecure.sendText(
        by.room(roomId),
        'Go secure ${others.map((p) => p.id).join(' ')}',
      );
      await syncAll();
      return EventId(root!);
    }

    final withBob = await secure(alice, [bob]);
    final withAlice = await secure(carol, [alice]);
    expect(alice.goSecure.activeIn(roomId, null), isNull);
    expect(alice.goSecure.activeIn(roomId, withBob)!.members, {
      alice.id,
      bob.id,
    });
    expect(alice.goSecure.activeIn(roomId, withAlice)!.members, {
      alice.id,
      carol.id,
    });
    expect(bob.goSecure.activeIn(roomId, withAlice), isNull);
    expect(alice.goSecure.unopenedIn(roomId)?.thread, withAlice);

    await alice.goSecure.sendText(alice.room(roomId), 'Everybody');
    await syncAll();
    final open = await carol.last(roomId);
    expect(open.body, 'Everybody');
    expect(open.relationshipType, isNull);

    await alice.goSecure.sendText(
      alice.room(roomId),
      'Just Bob',
      threadRootEventId: withBob,
    );
    await syncAll();
    final sealed = await bob.last(roomId);
    expect(sealed.relationshipType, RelationshipTypes.thread);
    expect(sealed.relationshipEventId, withBob);
    expect(bob.goSecure.open(sealed)?.text, 'Just Bob');

    // Carol isn't in that one, so she can't end it.
    await carol.goSecure.sendText(
      carol.room(roomId),
      'Go insecure',
      threadRootEventId: withBob,
    );
    await syncAll();
    expect(alice.goSecure.activeIn(roomId, withBob), isNotNull);

    // Ending one leaves the other alone.
    await carol.goSecure.sendText(
      carol.room(roomId),
      'Go insecure',
      threadRootEventId: withAlice,
    );
    await syncAll();
    expect(alice.goSecure.activeIn(roomId, withAlice), isNull);
    expect(alice.goSecure.endedByOther(roomId, withAlice), isTrue);
    expect(alice.goSecure.activeIn(roomId, withBob), isNotNull);
    expect(alice.goSecure.endedByOther(roomId, withBob), isFalse);
  });

  test('a bubble inside a bubble gets a thread off its thread', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final carol = await join('carol');
    final roomId = await roomOf([alice, bob, carol]);
    final room = alice.room(roomId);
    Future<EventId> secure(_Person by, String text, EventId? thread) async {
      final root = await by.goSecure.sendText(
        by.room(roomId),
        text,
        threadRootEventId: thread,
      );
      await syncAll();
      return EventId(root!);
    }

    final outer = await secure(alice, 'Go secure ${bob.id} ${carol.id}', null);
    // Without names: the same people.
    final middle = await secure(bob, 'Go secure', outer);
    final inner = await secure(alice, 'Go secure ${bob.id}', middle);
    expect(alice.goSecure.activeIn(roomId, middle)!.members, {
      alice.id,
      bob.id,
      carol.id,
    });
    expect(alice.goSecure.activeIn(roomId, inner)!.members, {alice.id, bob.id});
    for (final p in [alice, bob, carol]) {
      expect(p.goSecure.parentOf(inner), middle);
      expect(p.goSecure.parentOf(middle), outer);
      expect(p.goSecure.parentOf(outer), isNull);
    }

    // Opening the innermost is enough, as closing it leads to the others.
    expect(bob.goSecure.unopenedIn(roomId)?.thread, inner);
    await bob.goSecure.markOpened(roomId, inner);
    expect(bob.goSecure.unopenedIn(roomId), isNull);

    // The server takes it, as it isn't a real thread in a thread, and s-comm
    // shows it in there.
    final timeline = await room.getTimeline();
    List<String> shown(String? thread) => [
      for (final e in timeline.events.filterByVisibleInGui(threadId: thread))
        if (e.type == EventTypes.Message) e.eventId,
    ];
    expect(shown(null), [outer]);
    expect(shown(outer), [middle, outer]);
    expect(shown(middle), [inner, middle]);
    expect(
      timeline.events.firstWhere((e) => e.eventId == inner).relationshipType,
      isNull,
    );
    timeline.cancelSubscriptions();

    await alice.goSecure.sendText(room, 'psst', threadRootEventId: inner);
    await syncAll();
    final secret = await bob.last(roomId);
    expect(bob.goSecure.open(secret)?.text, 'psst');
    expect(carol.goSecure.canOpen(await carol.last(roomId)), isFalse);

    // Ending the one in the middle ends what is in it, for its members.
    await bob.goSecure.sendText(
      bob.room(roomId),
      'Go insecure',
      threadRootEventId: middle,
    );
    await syncAll();
    for (final p in [alice, bob]) {
      expect(p.goSecure.activeIn(roomId, middle), isNull);
      expect(p.goSecure.activeIn(roomId, inner), isNull);
      expect(p.goSecure.activeIn(roomId, outer), isNotNull);
    }
    expect(alice.goSecure.endedByOther(roomId, inner), isTrue);
    expect(bob.goSecure.endedByOther(roomId, inner), isFalse);

    // In the chat itself, it ends all of them.
    await secure(alice, 'Go secure ${carol.id}', null);
    await alice.goSecure.sendText(room, 'Go insecure');
    await syncAll();
    for (final p in [alice, bob, carol]) {
      expect(p.goSecure.unopenedIn(roomId), isNull);
      expect(p.goSecure.activeIn(roomId, outer), isNull);
    }
  });

  test('a secret never goes to the chat the thread is in', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    final room = alice.room(roomId);
    await alice.say(room, 'Go secure ${bob.id}');
    await syncAll();
    final root = _Person.thread!;
    await bob.say(bob.room(roomId), 'Where?');
    await syncAll();
    final question = await alice.last(roomId);

    // The composer's text of one place never shows up in the other.
    expect(goSecureDraftKey(room, root), isNot(goSecureDraftKey(room, null)));
    expect(goSecureKeepsDraft(room), isFalse);

    // A reply from a notification goes where the message was.
    await goSecureReply(room, 'Here', eventId: question.eventId);
    await syncAll();
    final answer = await bob.last(roomId);
    expect(answer.relationshipEventId, root);
    expect(bob.goSecure.open(answer)?.text, 'Here');

    // Unless nobody knows where that was.
    await goSecureReply(room, 'secret');
    await syncAll();
    expect((await bob.last(roomId)).eventId, answer.eventId);
    await AppSettings.store.remove('draft_$roomId');

    // Alice ended it herself, and still has to confirm before writing there.
    await alice.say(room, 'Go insecure');
    await syncAll();
    expect(alice.goSecure.asksFirst(roomId, root), isTrue);
    await goSecureReply(room, 'secret', eventId: question.eventId);
    await syncAll();
    expect((await bob.last(roomId)).body, 'Go insecure');
    await alice.goSecure.acknowledgeEnd(roomId, root);
    expect(alice.goSecure.asksFirst(roomId, root), isFalse);
  });

  test('only who started a bubble says where its thread is', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final carol = await join('carol');
    final roomId = await roomOf([alice, bob, carol]);
    await alice.say(alice.room(roomId), 'Go secure ${bob.id}');
    await syncAll();
    final root = _Person.thread!;
    final session = bob.goSecure.activeIn(roomId, root)!;
    final fake = await carol.room(roomId).sendEvent({
      'msgtype': MessageTypes.Text,
      'body': 'Go secure',
      goSecureContentKey: {'start': session.id, 'thread': true},
    });
    await syncAll();
    expect(bob.goSecure.activeIn(roomId, root)?.id, session.id);
    expect(bob.goSecure.activeIn(roomId, fake), isNull);
    expect(bob.goSecure.noKeyFor(roomId, fake), isTrue);
  });

  test('a member can end it from another Matrix client', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    await alice.say(alice.room(roomId), 'Go secure ${bob.id}');
    await syncAll();
    await bob.room(roomId).sendTextEvent('Go insecure');
    await syncAll();
    expect(alice.goSecure.activeIn(roomId, _Person.thread), isNull);
    expect(bob.goSecure.activeIn(roomId, _Person.thread), isNull);
  });

  test("naming another room's bubble ends nothing here", () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final here = await roomOf([alice, bob]);
    final there = await roomOf([alice, bob]);
    final threads = <String, EventId>{};
    for (final roomId in [here, there]) {
      _Person.thread = null;
      await alice.say(alice.room(roomId), 'Go secure ${bob.id}');
      await syncAll();
      threads[roomId] = _Person.thread!;
    }
    await bob.room(here).sendEvent({
      'msgtype': MessageTypes.Text,
      'body': 'Go insecure',
      goSecureContentKey: {
        'end': bob.goSecure.activeIn(there, threads[there])!.id,
      },
    });
    await syncAll();
    expect(alice.goSecure.activeIn(here, threads[here]), isNotNull);
    expect(alice.goSecure.activeIn(there, threads[there]), isNotNull);
  });

  test('an edit of a sealed message never leaves its bubble', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final carol = await join('carol');
    final roomId = await roomOf([alice, bob, carol]);
    final room = alice.room(roomId);
    await alice.say(room, 'Go secure ${bob.id}');
    await syncAll();
    await alice.say(room, 'secret');
    await syncAll();
    final secret = await alice.last(roomId);
    Future<void> edit() => alice.say(
      room,
      'edited secret',
      editEventId: secret.eventId,
      editedFrom: secret,
    );

    // Not into a newer bubble with others in it either.
    final outer = _Person.thread!;
    await alice.say(room, 'Go secure ${bob.id} ${carol.id}');
    await syncAll();
    await edit();
    await syncAll();
    final edited = await carol.last(roomId);
    expect(edited.content.toString(), isNot(contains('secret')));
    expect(
      edited.content
          .tryGetMap<String, Object?>('m.new_content')
          ?.tryGetMap<String, Object?>(goSecureContentKey),
      secret.content[goSecureContentKey],
    );

    _Person.thread = outer;
    // Alice ends it herself, so nothing else is waiting to be confirmed.
    await alice.say(room, 'Go insecure');
    await syncAll();
    expect(alice.goSecure.endedByOther(roomId, _Person.thread), isFalse);
    await expectLater(edit(), _problem(GoSecureProblem.editBurned));
    await syncAll();
    expect((await carol.last(roomId)).body, 'Go insecure');
  });

  test('ending it from another device also asks before sending', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    await alice.say(alice.room(roomId), 'Go secure ${bob.id}');
    await syncAll();
    // Sent around Go Secure, as Alice's other client would.
    await alice.room(roomId).sendTextEvent('Go insecure');
    await syncAll();
    expect(alice.goSecure.activeIn(roomId, _Person.thread), isNull);
    expect(alice.goSecure.endedByOther(roomId, _Person.thread), isTrue);
  });

  test('an article is sealed, with its title taken literally', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final carol = await join('carol');
    final roomId = await roomOf([alice, bob, carol]);
    final room = alice.room(roomId);
    final article = FeedArticle(
      id: 'a1',
      title: '@room [Big] *news* <b> Q&A it\'s for ${carol.id}',
      source: 'S',
    );
    await alice.say(room, 'Go secure ${bob.id}');
    await syncAll();
    await article.send(room, threadRootEventId: _Person.thread);
    await syncAll();

    final overheard = await carol.last(roomId);
    expect(GoSecure.isSignal(overheard), isTrue);
    expect(overheard.content.toString(), isNot(contains('news')));
    expect(overheard.content['m.mentions'], isNull);
    final received = bob.goSecure.open(await bob.last(roomId))!.text;
    expect(
      markdown(received, getMention: bob.room(roomId).getMention),
      '<a href="${article.link}">'
      '@room [Big] *news* &lt;b&gt; Q&amp;A it\'s for ${carol.id}</a>',
    );

    await bob.say(bob.room(roomId), 'Go insecure');
    await syncAll();
    await expectLater(
      article.send(room, threadRootEventId: _Person.thread),
      _problem(GoSecureProblem.bubbleEnded),
    );
  });

  group('messages to send later', () {
    late _Person alice, bob, carol;
    late String roomId;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      if (_realServer != null) HttpOverrides.global = null;
      alice = await join('alice');
      bob = await join('bob');
      carol = await join('carol');
      roomId = await roomOf([alice, bob, carol]);
      SCommScheduledSend.start([alice.client]);
    });
    tearDown(() async {
      SCommScheduledSend.stop();
      await SCommScheduledSend.removeForClient(alice.client.clientName);
    });

    Future<void> schedule(String text) async => SCommScheduledSend.save(
      ScheduledMessage(
        id: alice.client.generateUniqueTransactionId(),
        clientName: alice.client.clientName,
        roomId: roomId,
        text: text,
        sendAt: DateTime.now().add(const Duration(hours: 1)),
        bubble: await alice.goSecure.readersIn(roomId, _Person.thread),
        threadRoot: _Person.thread,
      ),
    );
    ScheduledMessage waiting() =>
        SCommScheduledSend.forRoom(alice.room(roomId)).single;
    Future<void> say(_Person person, String text) async {
      await person.say(person.room(roomId), text);
      await syncAll();
    }

    test('are sealed while a bubble is on', () async {
      await say(alice, 'Go secure ${bob.id}');
      await schedule('/me waves *secretly*');
      await SCommScheduledSend.sendNow(waiting());
      await syncAll();
      expect(SCommScheduledSend.forRoom(alice.room(roomId)), isEmpty);
      final received = await bob.last(roomId);
      expect(bob.goSecure.open(received)?.text, 'waves *secretly*');
      expect(bob.goSecure.open(received)?.emote, isTrue);
      final overheard = await carol.last(roomId);
      expect(GoSecure.isSignal(overheard), isTrue);
      expect(overheard.content.toString(), isNot(contains('secretly')));
    });

    test('so is a message with an effect, without the effect', () async {
      await say(alice, 'Go secure ${bob.id}');
      await say(alice, '/confetti the *secret*');
      final received = await bob.last(roomId);
      expect(bob.goSecure.open(received)?.text, 'the *secret* 🎉');
      final overheard = await carol.last(roomId);
      expect(GoSecure.isSignal(overheard), isTrue);
      expect(overheard.content.toString(), isNot(contains('secret*')));
      expect(overheard.content.toString(), isNot(contains('confetti')));
    });

    for (final me in [true, false]) {
      test('are held back once the bubble was ended by '
          '${me ? 'the sender' : 'somebody else'}', () async {
        await say(alice, 'Go secure ${bob.id}');
        await schedule('secret');
        await say(me ? alice : bob, 'Go insecure');
        await SCommScheduledSend.sendNow(waiting());
        await syncAll();
        expect((await carol.last(roomId)).body, 'Go insecure');
        expect(waiting().refused, isTrue);
        expect(waiting().bubbleGone, isTrue);

        // "Send it anyway" from the list.
        await alice.goSecure.acknowledgeEnd(roomId, _Person.thread!);
        await SCommScheduledSend.sendNow(waiting().withoutBubble());
        await syncAll();
        expect((await carol.last(roomId)).body, 'secret');
      });
    }

    test('never go to anybody else', () async {
      await say(alice, 'Go secure ${bob.id}');
      await schedule('secret');
      final written = _Person.thread;
      await say(alice, 'Go secure ${bob.id} ${carol.id}');
      await SCommScheduledSend.save(
        ScheduledMessage(
          id: waiting().id,
          clientName: alice.client.clientName,
          roomId: roomId,
          text: 'secret',
          sendAt: DateTime.now(),
          bubble: waiting().bubble,
          threadRoot: _Person.thread,
        ),
      );
      await SCommScheduledSend.sendNow(waiting());
      await syncAll();
      expect(waiting().bubbleGone, isTrue);
      expect(carol.goSecure.canOpen(await carol.last(roomId)), isFalse);
      expect(written, isNot(_Person.thread));
    });
  });

  test('a lost key blocks sending instead of sending in the clear', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    final room = alice.room(roomId);
    await alice.say(room, 'Go secure ${bob.id}');
    await alice.client.database.clearSSSSCache();

    await expectLater(
      alice.say(room, 'secret'),
      throwsA(
        isA<GoSecureException>().having(
          (e) => e.problem,
          'problem',
          GoSecureProblem.keyLost,
        ),
      ),
    );
    expect(alice.goSecure.keyLostIn(roomId, _Person.thread), isTrue);

    // Going insecure still works, for everybody.
    await syncAll();
    await alice.say(room, 'Go insecure');
    await syncAll();
    expect(alice.goSecure.keyLostIn(roomId, _Person.thread), isFalse);
    expect(bob.goSecure.activeIn(roomId, _Person.thread), isNull);
  });

  test('says what is wrong with "Go secure"', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    Matcher problem(GoSecureProblem p) => throwsA(
      isA<GoSecureException>().having((e) => e.problem, 'problem', p),
    );
    Future<void> say(String text) => alice.say(alice.room(roomId), text);

    await expectLater(
      say('Go secure'),
      problem(GoSecureProblem.nobodyMentioned),
    );
    await expectLater(
      say('Go secure ${alice.id}'),
      problem(GoSecureProblem.nobodyMentioned),
    );
    await expectLater(
      say('Go secure @nobody'),
      problem(GoSecureProblem.unknownPerson),
    );
    expect(alice.goSecure.activeIn(roomId, _Person.thread), isNull);
    // By the first part of the ID, typed by hand.
    await say('go secure with @${bob.client.userID!.localpart}');
    expect(
      alice.goSecure.activeIn(roomId, _Person.thread)?.members,
      contains(bob.id),
    );
  });

  test('signing out forgets everything', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    await alice.say(alice.room(roomId), 'Go secure ${bob.id}');
    await alice.client.clear();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(alice.goSecure.activeIn(roomId, _Person.thread), isNull);
    expect(alice.goSecure.keyLostIn(roomId, _Person.thread), isFalse);
  });

  if (_realServer == null) {
    test('a homeserver can neither read nor make up keys', () async {
      final alice = await join('alice');
      final bob = await join('bob');
      final roomId = await roomOf([alice, bob]);
      await alice.say(alice.room(roomId), 'Go secure ${bob.id}');
      expect(server.toDeviceLog, isNotEmpty);
      for (final message in server.toDeviceLog) {
        expect(message['type'], EventTypes.Encrypted);
      }
      await syncAll();
      final real = bob.goSecure.activeIn(roomId, _Person.thread)!;

      server.forgeToDevice(
        bob.id,
        bob.client.deviceID!,
        alice.id,
        'top.ws42.scomm.go_secure.end',
        {'room_id': roomId, 'session_id': real.id},
      );
      final forged = {...real.toKeyContent(), 'session_id': 'forged'};
      server.forgeToDevice(
        bob.id,
        bob.client.deviceID!,
        alice.id,
        'top.ws42.scomm.go_secure.key',
        forged,
      );
      await syncAll();
      expect(bob.goSecure.activeIn(roomId, _Person.thread)?.id, real.id);
      expect(bob.goSecure.unopenedIn(roomId)?.id, real.id);
    });

    for (final wrong in const [Duration(hours: 2), Duration(hours: -2)]) {
      test('ends in the right order when clocks differ by $wrong', () async {
        final alice = await join('alice');
        final bob = await join('bob');
        final roomId = await roomOf([alice, bob]);
        // To the clients, whose clocks are right, the server's is off.
        server.clockOffset = wrong;
        await bob.room(roomId).sendTextEvent('Go insecure');
        await alice.say(alice.room(roomId), 'Go secure ${bob.id}');
        await syncAll();
        expect(alice.goSecure.activeIn(roomId, _Person.thread), isNotNull);
        expect(bob.goSecure.activeIn(roomId, _Person.thread), isNotNull);
        await bob.room(roomId).sendTextEvent('Go insecure');
        await syncAll();
        expect(alice.goSecure.activeIn(roomId, _Person.thread), isNull);
        expect(bob.goSecure.activeIn(roomId, _Person.thread), isNull);
      });
    }

    test('an end that is not sent leaves the bubble on', () async {
      final alice = await join('alice');
      final bob = await join('bob');
      final roomId = await roomOf([alice, bob]);
      await alice.say(alice.room(roomId), 'Go secure ${bob.id}');
      server.offline = true;
      await expectLater(
        alice.say(alice.room(roomId), 'Go insecure'),
        throwsA(
          isA<GoSecureException>().having(
            (e) => e.problem,
            'problem',
            GoSecureProblem.notEnded,
          ),
        ),
      );
      expect(alice.goSecure.activeIn(roomId, _Person.thread), isNotNull);
      server.offline = false;
    });
  }

  test('the longest message fits in an event, even as a reply', () {
    final signal = GoSecureCipher.seal(
      'x' * GoSecureCipher.maxTextBytes,
      key: GoSecureCipher.randomBytes(32),
      keyGroup: 'ABC',
      context: '',
    );
    // body and formatted_body, each with its own and the quoted letters;
    // base64 on top.
    expect(signal.length * 4 * 4 / 3, lessThan(60000));
  });
}
