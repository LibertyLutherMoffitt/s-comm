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

  setUp(() => server = MiniHomeserver());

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

      await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
      await syncAll();

      final session = alice.goSecure.activeIn(roomId)!;
      expect(session.members, {alice.id, bob.id});
      expect(session.joined, {alice.id, bob.id}, reason: 'bob confirmed');
      expect(bob.goSecure.activeIn(roomId)?.id, session.id);
      expect(carol.goSecure.activeIn(roomId), isNull);
      expect(
        (await carol.last(roomId)).body,
        'Go secure ${bob.id}',
        reason: 'everybody sees the announcement',
      );

      // Both directions, and nobody else.
      for (final (from, to) in [(alice, bob), (bob, alice)]) {
        await from.goSecure.sendText(from.room(roomId), 'Psst **now** 🍉');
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

      await bob.goSecure.sendText(bob.room(roomId), 'Go insecure');
      await syncAll();
      for (final p in [alice, bob]) {
        expect(p.goSecure.activeIn(roomId), isNull);
        expect(p.goSecure.open(sealed), isNull, reason: 'burned');
        expect(p.goSecure.keyLostIn(roomId), isFalse);
      }
      expect(alice.goSecure.endedByOther(roomId), isTrue);
      expect(bob.goSecure.endedByOther(roomId), isFalse);

      // Until Alice knows, nothing goes out in the clear. Also not after a
      // restart, or from a notification or another chat.
      expect(
        AppSettings.store.getStringList(
          'top.ws42.scomm.go_secure.ended.${alice.client.clientName}',
        ),
        [roomId],
      );
      final room = alice.room(roomId);
      final ended = _problem(GoSecureProblem.bubbleEnded);
      await expectLater(alice.goSecure.sendText(room, 'Psst'), ended);
      await expectLater(
        alice.goSecure.sendForwarded(room, {
          'msgtype': MessageTypes.Text,
          'body': 'Psst',
        }),
        ended,
      );
      await goSecureReply(room, 'Psst');
      expect(AppSettings.store.getString('draft_$roomId'), 'Psst');
      await AppSettings.store.remove('draft_$roomId');
      await syncAll();
      expect((await carol.last(roomId)).body, 'Go insecure');

      await alice.goSecure.acknowledgeEnd(roomId);
      await alice.goSecure.sendText(room, 'Out in the open');
      await syncAll();
      expect((await carol.last(roomId)).body, 'Out in the open');
    });
  }

  test('no way of sending text gets around the bubble', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    final room = alice.room(roomId);
    await alice.goSecure.sendText(room, 'Before');
    await syncAll();
    final before = await bob.last(roomId);
    await alice.goSecure.sendText(room, 'Go secure ${bob.id}');
    await syncAll();

    Future<Event> received(Future<void> sending) async {
      await sending;
      await syncAll();
      final event = await bob.last(roomId);
      expect(event.content.toString(), isNot(contains('secret')));
      return event;
    }

    for (final command in ['me', 'plain', 'html', 'send', 'ME']) {
      final event = await received(
        alice.goSecure.sendText(room, '/$command a secret'),
      );
      final text = bob.goSecure.open(event)!;
      expect(text.text, 'a secret');
      expect(text.emote, command.toLowerCase() == 'me');
    }
    // Not a command, so it's text.
    var event = await received(alice.goSecure.sendText(room, '/usr is secret'));
    expect(bob.goSecure.open(event)?.text, '/usr is secret');

    event = await received(
      alice.goSecure.sendForwarded(room, {
        'msgtype': 'm.text',
        'body': 'forwarded secret',
        'format': 'org.matrix.custom.html',
        'formatted_body': '<b>forwarded secret</b>',
      }),
    );
    expect(bob.goSecure.open(event)?.text, 'forwarded secret');

    event = await received(
      alice.goSecure.sendText(room, 'secret reply', inReplyTo: before),
    );
    expect(event.inReplyToEventId(), before.eventId);
    expect(bob.goSecure.open(event)?.text, 'secret reply');

    // An edit, as the timeline shows it.
    final original = event.eventId;
    await alice.goSecure.sendText(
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
      () => alice.goSecure.sendText(room, 'secret' * 2000),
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
      await alice.goSecure.sendText(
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
    await alice.goSecure.sendText(room, 'Go secure ${bob.id}');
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
    expect(goSecureKeepsDraft(room), isFalse);

    await alice.goSecure.sendText(room, 'Go secure ${bob.id}');
    await syncAll();
    expect(goSecureKeepsDraft(room), isTrue);
    await alice.goSecure.sendText(room, 'Psst');
    await syncAll();
    final sealed = await alice.last(roomId);

    // Ended by somebody else: until Alice confirms it.
    await bob.goSecure.sendText(bob.room(roomId), 'Go insecure');
    await syncAll();
    expect(goSecureKeepsDraft(room), isTrue);
    await alice.goSecure.acknowledgeEnd(roomId);
    expect(goSecureKeepsDraft(room), isFalse);
    expect(
      goSecureKeepsDraft(room, editEvent: sealed),
      isTrue,
      reason: 'the text of a sealed message',
    );
  });

  test('mentions still notify, and nothing else is readable', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    final room = alice.room(roomId);
    await alice.goSecure.sendText(room, 'Go secure ${bob.id}');
    final content = alice.goSecure.sealContent(
      alice.goSecure.activeIn(roomId)!,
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
      await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
      await syncAll();
      await alice.goSecure.sendText(alice.room(roomId), 'Mine');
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

  test('new people never get to read along unasked', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final carol = await join('carol');
    final roomId = await roomOf([alice, bob, carol]);
    await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
    await syncAll();
    final first = alice.goSecure.activeIn(roomId)!;

    // Carol tries to pull Alice into a bubble of her own.
    await carol.goSecure.sendText(carol.room(roomId), 'Go secure ${alice.id}');
    await syncAll();
    expect(alice.goSecure.activeIn(roomId)?.id, first.id);
    final offered = alice.goSecure.offeredIn(roomId)!;
    expect(offered.members, {alice.id, carol.id});

    // Carol isn't in the first bubble, so she can't end it.
    await carol.goSecure.sendText(carol.room(roomId), 'Go insecure');
    await syncAll();
    expect(alice.goSecure.activeIn(roomId)?.id, first.id);
    expect(bob.goSecure.activeIn(roomId)?.id, first.id);
    expect(alice.goSecure.offeredIn(roomId), isNull);
  });

  test('accepting another bubble keeps the old messages readable', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final carol = await join('carol');
    final roomId = await roomOf([alice, bob, carol]);
    await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
    await syncAll();
    await bob.goSecure.sendText(bob.room(roomId), 'Just us two');
    await syncAll();
    final early = await alice.last(roomId);

    await carol.goSecure.sendText(
      carol.room(roomId),
      'Go secure ${alice.id} ${bob.id}',
    );
    await syncAll();
    await alice.goSecure.accept(alice.goSecure.offeredIn(roomId)!);
    expect(alice.goSecure.activeIn(roomId)!.members, contains(carol.id));
    expect(alice.goSecure.open(early)?.text, 'Just us two');

    // Ending the newer one also ends the older one, for its members.
    await alice.goSecure.sendText(alice.room(roomId), 'go insecure!');
    await syncAll();
    expect(alice.goSecure.open(early), isNull);
    expect(alice.goSecure.offeredIn(roomId), isNull);
  });

  test('a new bubble right after an old one survives', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
    await alice.goSecure.sendText(alice.room(roomId), 'Go insecure');
    await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
    // All of it arrives at once.
    await syncAll();
    final id = alice.goSecure.activeIn(roomId)?.id;
    expect(id, isNotNull);
    expect(bob.goSecure.activeIn(roomId)?.id, id);
  });

  test('a member can end it from another Matrix client', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
    await syncAll();
    await bob.room(roomId).sendTextEvent('Go insecure');
    await syncAll();
    expect(alice.goSecure.activeIn(roomId), isNull);
    expect(bob.goSecure.activeIn(roomId), isNull);
  });

  test("naming another room's bubble ends nothing here", () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final here = await roomOf([alice, bob]);
    final there = await roomOf([alice, bob]);
    for (final roomId in [here, there]) {
      await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
      await syncAll();
    }
    await bob.room(here).sendEvent({
      'msgtype': MessageTypes.Text,
      'body': 'Go insecure',
      goSecureContentKey: {'end': bob.goSecure.activeIn(there)!.id},
    });
    await syncAll();
    expect(alice.goSecure.activeIn(here), isNotNull);
    expect(alice.goSecure.activeIn(there), isNotNull);
  });

  test('an edit of a sealed message never leaves its bubble', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final carol = await join('carol');
    final roomId = await roomOf([alice, bob, carol]);
    final room = alice.room(roomId);
    await alice.goSecure.sendText(room, 'Go secure ${bob.id}');
    await syncAll();
    await alice.goSecure.sendText(room, 'secret');
    await syncAll();
    final secret = await alice.last(roomId);
    Future<void> edit() => alice.goSecure.sendText(
      room,
      'edited secret',
      editEventId: secret.eventId,
      editedFrom: secret,
    );

    // Not into a newer bubble with others in it either.
    await alice.goSecure.sendText(room, 'Go secure ${bob.id} ${carol.id}');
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

    // Alice ends it herself, so nothing else is waiting to be confirmed.
    await alice.goSecure.sendText(room, 'Go insecure');
    await syncAll();
    expect(alice.goSecure.endedByOther(roomId), isFalse);
    await expectLater(edit(), _problem(GoSecureProblem.editBurned));
    await syncAll();
    expect((await carol.last(roomId)).body, 'Go insecure');
  });

  test('ending it from another device also asks before sending', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
    await syncAll();
    // Sent around Go Secure, as Alice's other client would.
    await alice.room(roomId).sendTextEvent('Go insecure');
    await syncAll();
    expect(alice.goSecure.activeIn(roomId), isNull);
    expect(alice.goSecure.endedByOther(roomId), isTrue);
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
    await alice.goSecure.sendText(room, 'Go secure ${bob.id}');
    await syncAll();
    await article.send(room);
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

    await bob.goSecure.sendText(bob.room(roomId), 'Go insecure');
    await syncAll();
    await expectLater(
      article.send(room),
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
        bubble: await alice.goSecure.readersIn(roomId),
      ),
    );
    ScheduledMessage waiting() =>
        SCommScheduledSend.forRoom(alice.room(roomId)).single;
    Future<void> say(_Person person, String text) async {
      await person.goSecure.sendText(person.room(roomId), text);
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
        await alice.goSecure.acknowledgeEnd(roomId);
        await SCommScheduledSend.sendNow(waiting().withoutBubble());
        await syncAll();
        expect((await carol.last(roomId)).body, 'secret');
      });
    }

    test('never go to a bubble with more people in it', () async {
      await say(alice, 'Go secure ${bob.id}');
      await schedule('secret');
      await say(alice, 'Go secure ${bob.id} ${carol.id}');
      await SCommScheduledSend.sendNow(waiting());
      await syncAll();
      expect(waiting().bubbleGone, isTrue);
      expect(carol.goSecure.canOpen(await carol.last(roomId)), isFalse);

      // The same people again are fine.
      await say(alice, 'Go secure ${bob.id}');
      await SCommScheduledSend.sendNow(waiting());
      await syncAll();
      expect(bob.goSecure.open(await bob.last(roomId))?.text, 'secret');
    });
  });

  test('a lost key blocks sending instead of sending in the clear', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    final room = alice.room(roomId);
    await alice.goSecure.sendText(room, 'Go secure ${bob.id}');
    await alice.client.database.clearSSSSCache();

    await expectLater(
      alice.goSecure.sendText(room, 'secret'),
      throwsA(
        isA<GoSecureException>().having(
          (e) => e.problem,
          'problem',
          GoSecureProblem.keyLost,
        ),
      ),
    );
    expect(alice.goSecure.keyLostIn(roomId), isTrue);

    // Going insecure still works, for everybody.
    await syncAll();
    await alice.goSecure.sendText(room, 'Go insecure');
    await syncAll();
    expect(alice.goSecure.keyLostIn(roomId), isFalse);
    expect(bob.goSecure.activeIn(roomId), isNull);
  });

  test('says what is wrong with "Go secure"', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    Matcher problem(GoSecureProblem p) => throwsA(
      isA<GoSecureException>().having((e) => e.problem, 'problem', p),
    );
    Future<void> say(String text) =>
        alice.goSecure.sendText(alice.room(roomId), text);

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
    expect(alice.goSecure.activeIn(roomId), isNull);
    // By the first part of the ID, typed by hand.
    await say('go secure with @${bob.client.userID!.localpart}');
    expect(alice.goSecure.activeIn(roomId)?.members, contains(bob.id));
  });

  test('signing out forgets everything', () async {
    final alice = await join('alice');
    final bob = await join('bob');
    final roomId = await roomOf([alice, bob]);
    await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
    await alice.client.clear();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(alice.goSecure.activeIn(roomId), isNull);
    expect(alice.goSecure.keyLostIn(roomId), isFalse);
  });

  if (_realServer == null) {
    test('a homeserver can neither read nor make up keys', () async {
      final alice = await join('alice');
      final bob = await join('bob');
      final roomId = await roomOf([alice, bob]);
      await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
      expect(server.toDeviceLog, isNotEmpty);
      for (final message in server.toDeviceLog) {
        expect(message['type'], EventTypes.Encrypted);
      }
      await syncAll();
      final real = bob.goSecure.activeIn(roomId)!;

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
      expect(bob.goSecure.activeIn(roomId)?.id, real.id);
      expect(bob.goSecure.offeredIn(roomId), isNull);
    });

    for (final wrong in const [Duration(hours: 2), Duration(hours: -2)]) {
      test('ends in the right order when clocks differ by $wrong', () async {
        final alice = await join('alice');
        final bob = await join('bob');
        final roomId = await roomOf([alice, bob]);
        // To the clients, whose clocks are right, the server's is off.
        server.clockOffset = wrong;
        await bob.room(roomId).sendTextEvent('Go insecure');
        await alice.goSecure.sendText(
          alice.room(roomId),
          'Go secure ${bob.id}',
        );
        await syncAll();
        expect(alice.goSecure.activeIn(roomId), isNotNull);
        expect(bob.goSecure.activeIn(roomId), isNotNull);
        await bob.room(roomId).sendTextEvent('Go insecure');
        await syncAll();
        expect(alice.goSecure.activeIn(roomId), isNull);
        expect(bob.goSecure.activeIn(roomId), isNull);
      });
    }

    test('an end that is not sent leaves the bubble on', () async {
      final alice = await join('alice');
      final bob = await join('bob');
      final roomId = await roomOf([alice, bob]);
      await alice.goSecure.sendText(alice.room(roomId), 'Go secure ${bob.id}');
      server.offline = true;
      await expectLater(
        alice.goSecure.sendText(alice.room(roomId), 'Go insecure'),
        throwsA(
          isA<GoSecureException>().having(
            (e) => e.problem,
            'problem',
            GoSecureProblem.notEnded,
          ),
        ),
      );
      expect(alice.goSecure.activeIn(roomId), isNotNull);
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
