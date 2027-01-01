// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

// ignore_for_file: depend_on_referenced_packages

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/nearby/nearby.dart';
import 'package:fluffychat/s_comm/nearby/nearby_chat_page.dart';
import 'package:fluffychat/s_comm/nearby/nearby_friends.dart';
import 'package:fluffychat/s_comm/nearby/nearby_page.dart';
import 'package:fluffychat/s_comm/notification_hooks/notification_hook.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/settings_sync.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'utils/mini_homeserver.dart';
import 'utils/set_up_vodozemac.dart';

const _type = 'top.ws42.scomm.nearby';
const _me = '02:00:00:00:00:01';
const _bob = '02:00:00:00:00:0B';
const _bob2 = '02:00:00:00:00:BB';

String _key(int fill) => base64Encode(List.filled(32, fill));

NearbyCard _card(String id, {int since = 1, int key = 7, String? addr}) =>
    NearbyCard(id: id, key: _key(key), since: since, addr: addr);

class _Notifications extends FlutterLocalNotificationsPlatform {}

/// SCommNearby.kt, without a phone.
class _Phone {
  static const channel = MethodChannel('top.ws42.scomm/nearby');

  final calls = <MethodCall>[];
  bool permitted = true;
  bool wiped = false;
  int? until;
  String? addr;
  String? problem;
  List<Map<Object?, Object?>> friends = const [];
  final messages = <Map<String, Object?>>[];
  String reach = 'direct';

  _Phone() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, _handle);
  }

  Iterable<MethodCall> named(String method) =>
      calls.where((call) => call.method == method);

  /// What the phone tells the app.
  Future<void> tell(String method, [Object? arguments]) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name,
            channel.codec.encodeMethodCall(MethodCall(method, arguments)),
            (_) {},
          );

  Map<String, Object?> message(
    String text, {
    bool mine = false,
    bool read = false,
    String state = 'sent',
  }) {
    final message = {
      'id': '${messages.length}'.padLeft(32, '0'),
      'mine': mine,
      'ts': 1798000000000 + messages.length * 1000,
      'system': false,
      'text': text,
      'reply_to': null,
      'edited': false,
      'deleted': false,
      'state': state,
      'read': read || mine,
      'reactions': <String, Object?>{},
    };
    messages.add(message);
    return message;
  }

  Future<Object?> _handle(MethodCall call) async {
    calls.add(call);
    final arguments = call.arguments;
    switch (call.method) {
      case 'supported':
        return true;
      case 'askPermission':
        return permitted;
      case 'start':
        if (problem case final code?) throw PlatformException(code: code);
        until = (arguments as Map)['until'] as int;
      case 'stop':
        until = null;
      case 'wipe':
        wiped = true;
      case 'setFriends':
        friends = ((arguments as Map)['friends'] as List).cast();
      case 'history':
        return messages;
      case 'send':
        message((arguments as Map)['text'] as String, mine: true);
      case 'markRead':
        for (final message in messages) {
          message['read'] = true;
        }
      case 'state':
        return {
          'permitted': permitted,
          'bluetooth': true,
          'until': until,
          'looking': 0,
          'low_battery': 15,
          'id': _me,
          'key': _key(1),
          'addr': addr,
          'peers': {
            for (final friend in friends)
              friend['id']: {
                'state': until == null ? 'offline' : reach,
                'unread': messages.where((m) => m['read'] == false).length,
                'waiting': 0,
                'last': messages.lastOrNull,
              },
          },
        };
    }
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('friends', () {
    test('a card needs an ID, a whole key and a time', () {
      final json = _card(_bob, addr: '00:11:22:33:44:55').toJson();
      expect(NearbyCard.tryParse(json)?.addr, '00:11:22:33:44:55');
      expect(NearbyCard.tryParse({...json, 'addr': 'x'})!.addr, isNull);
      for (final wrong in [
        {...json, 'id': 'bob'},
        {
          ...json,
          'key': base64Encode([1, 2]),
        },
        {...json, 'key': 'not base64!'},
        {...json}..remove('since'),
        <String, Object?>{},
      ]) {
        expect(NearbyCard.tryParse(wrong), isNull, reason: '$wrong');
      }
    });

    test('the phone that turned it on last is the one', () {
      final friends = NearbyFriends();
      bool accept(NearbyCard card, {String device = 'A'}) =>
          friends.accept('@bob:x', device, card, ownId: _me);

      expect(accept(_card(_bob, since: 10)), isTrue);
      expect(accept(_card(_bob, since: 10)), isFalse, reason: 'the same');
      expect(accept(_card(_bob2, since: 5), device: 'B'), isFalse);
      expect(friends['@bob:x']!.card.id, _bob);

      expect(accept(_card(_bob2, since: 20), device: 'B'), isTrue);
      expect(friends['@bob:x']!.card.id, _bob2);
      expect(friends['@bob:x']!.was, {_bob});

      // Back on the first phone, which then isn't one of the old ones.
      expect(accept(_card(_bob, since: 30)), isTrue);
      expect(friends['@bob:x']!.was, {_bob2});

      final stored = NearbyFriends.fromJson(friends.toJson());
      expect(stored.toJson(), friends.toJson());
      expect(stored.byId(_bob)!.userId, '@bob:x');
    });

    test('learns an address, and that somebody turned it off', () {
      final friends = NearbyFriends()
        ..accept('@bob:x', 'A', _card(_bob), ownId: _me);
      final withAddr = _card(_bob, addr: '00:11:22:33:44:55');
      expect(friends.accept('@bob:x', 'A', withAddr, ownId: _me), isTrue);
      expect(friends.turnedOff('@bob:x', _bob2), isFalse);
      expect(friends.turnedOff('@bob:x', _bob), isTrue);
      expect(friends['@bob:x']!.off, isTrue);
      expect(
        friends.accept('@bob:x', 'A', _card(_bob, since: 2), ownId: _me),
        isTrue,
      );
      expect(friends['@bob:x']!.off, isFalse);
    });

    test('nobody can give out a key for somebody else', () {
      final friends = NearbyFriends()
        ..accept('@bob:x', 'A', _card(_bob), ownId: _me)
        ..accept('@bob:x', 'A', _card(_bob2, since: 2), ownId: _me);
      for (final id in [_bob, _bob2, _me]) {
        expect(
          friends.accept(
            '@eve:x',
            'E',
            _card(id, since: 9, key: 9),
            ownId: _me,
          ),
          isFalse,
          reason: id,
        );
      }
      expect(friends['@eve:x'], isNull);
      expect(friends['@bob:x']!.card.key, _key(7));
    });
  });

  test('is off at first, and never follows to other devices', () {
    expect(SCommSettings.nearby.defaultValue, isFalse);
    expect(sCommSyncedSettings.keys, isNot(contains(SCommSettings.nearby.key)));
  });

  test('a tapped notification opens the chat over Bluetooth', () {
    expect(
      SCommNearby.routeOf(
        FluffyChatPushPayload.fromString('client|nearby/@bob:x|'),
      ),
      '/rooms/nearby/%40bob%3Ax',
    );
    expect(
      SCommNearby.routeOf(FluffyChatPushPayload.fromString(r'c|!room:x|$e')),
      isNull,
    );
  });

  group('with Matrix', () {
    late MiniHomeserver server;
    late _Phone phone;
    late Client alice;
    late Client bob;
    final clients = <Client>[];
    var count = 0;

    Future<Client> join(String name) async {
      final n = count++;
      final client = Client(
        'nearby_$name$n',
        httpClient: server.client(),
        database: await MatrixSdkDatabase.init(
          'nearby_$name$n',
          database: await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
            options: OpenDatabaseOptions(singleInstance: false),
          ),
          sqfliteFactory: databaseFactoryFfi,
        ),
      )..backgroundSync = false;
      client.homeserver = Uri.parse('https://localhost');
      await client.register(username: name, password: 'x');
      await client.oneShotSync(timeout: Duration.zero);
      clients.add(client);
      return client;
    }

    Future<void> sync() async {
      for (var i = 0; i < 2; i++) {
        for (final client in clients) {
          await client.oneShotSync(timeout: Duration.zero);
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }
      }
    }

    Future<void> chatOf(Client a, Client b) async {
      final id = await a.createRoom(
        invite: [b.userID!],
        isDirect: true,
        preset: CreateRoomPreset.privateChat,
        initialState: [
          StateEvent(
            type: EventTypes.Encryption,
            content: {
              'algorithm': Client.supportedGroupEncryptionAlgorithms.first,
            },
          ),
        ],
      );
      await b.joinRoom(id);
      a.accountData['m.direct'] = BasicEvent(
        type: 'm.direct',
        content: {
          b.userID!: [id],
        },
      );
      await sync();
    }

    /// Everything that [client] got of this, as its own s-comm would read it.
    List<Map<String, Object?>> inboxOf(Client client) {
      final inbox = <Map<String, Object?>>[];
      client.onToDeviceEvent.stream
          .where((e) => e.type == _type)
          .listen((e) => inbox.add(e.content));
      return inbox;
    }

    Future<void> say(
      Client from,
      Map<String, Object?> content, {
      bool encrypted = true,
    }) async {
      await from.updateUserDeviceKeys(additionalUsers: {alice.userID!});
      final devices = from.userDeviceKeys[alice.userID!]!.deviceKeys.values;
      if (encrypted) {
        await from.sendToDeviceEncrypted(devices.toList(), _type, content);
      } else {
        await from.sendToDevice(_type, 'txn${count++}', {
          alice.userID!: {alice.deviceID!: content},
        });
      }
      await sync();
    }

    Future<void> setUpPeople() async {
      await setUpVodozemac();
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      FlutterLocalNotificationsPlatform.instance = _Notifications();
      server = MiniHomeserver();
      phone = _Phone();
      SCommNearby.onAndroid = true;
      alice = await join('alice');
      bob = await join('bob');
      await chatOf(alice, bob);
    }

    tearDown(() async {
      await SCommNearby.reset();
      SCommNearby.onAndroid = null;
    });

    Map<String, Object?> cardOf(NearbyCard card) => {
      'kind': 'card',
      ...card.toJson(),
    };

    test('does nothing at all while it is off', () async {
      await setUpPeople();
      final inbox = inboxOf(bob);
      await SCommNearby.start([alice]);
      await say(bob, {'kind': 'ask'});
      expect(phone.calls, isEmpty);
      expect(inbox, isEmpty);
    });

    test("isn't turned on without the permission", () async {
      await setUpPeople();
      phone.permitted = false;
      expect(await SCommNearby.turnOn(alice), isFalse);
      expect(SCommSettings.nearby.value, isFalse);
      expect(SCommNearby.isOn, isFalse);
    });

    test('exchanges keys once both have it on, encrypted', () async {
      await setUpPeople();
      final inbox = inboxOf(bob);
      expect(await SCommNearby.turnOn(alice), isTrue);
      await sync();
      expect(inbox, [
        {'kind': 'ask'},
      ], reason: 'no key before the other side has it on');
      expect(phone.named('start'), isEmpty, reason: 'the radio stays off');

      inbox.clear();
      await say(bob, cardOf(_card(_bob)));
      expect(phone.friends.single, containsPair('id', _bob));
      expect(phone.friends.single, containsPair('key', _key(7)));
      expect(inbox.single, containsPair('kind', 'card'));
      expect(inbox.single, containsPair('key', _key(1)));

      // The answer to ours doesn't make us send it again.
      inbox.clear();
      await say(bob, cardOf(_card(_bob)));
      expect(inbox, isEmpty);

      // Once the phone learns its address, friends do too.
      phone.addr = '00:11:22:33:44:55';
      await phone.tell('changed');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await sync();
      expect(inbox.single, containsPair('addr', '00:11:22:33:44:55'));

      // Nothing readable went through the server.
      expect(server.toDeviceLog.where((e) => '$e'.contains('kind')), isEmpty);

      inbox.clear();
      await SCommNearby.turnOff();
      await sync();
      expect(inbox, [
        {'kind': 'off', 'id': _me},
      ]);
      expect(SCommNearby.isOn, isFalse);
      expect(phone.wiped, isTrue, reason: 'only when it was turned on first');
    });

    test('a new phone of a friend takes over their chat', () async {
      await setUpPeople();
      await SCommNearby.turnOn(alice);
      await say(bob, cardOf(_card(_bob)));
      await say(bob, cardOf(_card(_bob2, since: 2, key: 8)));
      expect(phone.friends.single, containsPair('id', _bob2));
      expect(phone.friends.single['was'], [_bob]);

      await say(bob, {'kind': 'off', 'id': _bob2});
      expect(phone.friends, isEmpty);
      expect(SCommNearby.friends[bob.userID!]!.off, isTrue);
    });

    test('ignores keys from strangers and unencrypted ones', () async {
      await setUpPeople();
      final eve = await join('eve');
      await SCommNearby.turnOn(alice);
      final inbox = inboxOf(eve);
      await say(eve, {'kind': 'ask'});
      await say(eve, cardOf(_card(_bob2)));
      await say(bob, cardOf(_card(_bob)), encrypted: false);
      expect(SCommNearby.friends.all, isEmpty);
      expect(inbox, isEmpty);
    });

    test('notifies about a message, unless it is hidden or muted', () async {
      await setUpPeople();
      final shown = <Map<Object?, Object?>>[];
      FlutterLocalNotificationsPlatform.instance =
          AndroidFlutterLocalNotificationsPlugin();
      const plugin = MethodChannel('dexterous.com/flutter/local_notifications');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(plugin, (call) async {
        if (call.method == 'show') shown.add(call.arguments as Map);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(plugin, null));
      await SCommNearby.turnOn(alice);
      await say(bob, cardOf(_card(_bob)));
      Future<void> arrives(String text) async {
        phone.message(text);
        await phone.tell('message', _bob);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      await arrives('over here');
      expect(shown.single['body'], 'over here');
      expect(
        SCommNearby.routeOf(
          FluffyChatPushPayload.fromString(shown.single['payload'] as String),
        ),
        SCommNearby.chatRoute(bob.userID!),
      );
      final android = shown.single['platformSpecifics'] as Map;
      expect(android['channelId'], SCommNearby.channelId);
      expect(
        android['visibility'],
        NotificationVisibility.private.index,
        reason: 'a locked phone hides the text unless the user wants it',
      );

      // Somebody who isn't a friend here.
      await phone.tell('message', _bob2);
      expect(shown, hasLength(1));

      const hook = NotificationHook(
        name: 'quiet',
        script: 'if notification.body == "psst" then return false end',
      );
      await NotificationHook.save([hook]);
      await hook.allow();
      await arrives('psst');
      expect(shown, hasLength(1));
      await arrives('loud');
      expect(shown, hasLength(2));
      expect(shown.last['body'], 'loud');

      // Looking at the chat already.
      SCommNearby.openChat = bob.userID;
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      await arrives('hello?');
      expect(shown, hasLength(2));
    });

    test('leaves nothing behind when the account is signed out', () async {
      await setUpPeople();
      await SCommNearby.turnOn(alice);
      await say(bob, cardOf(_card(_bob)));
      phone.wiped = false;
      await SCommNearby.removeForClient('somebody else');
      expect(phone.wiped, isFalse);
      await SCommNearby.removeForClient(alice.clientName);
      expect(phone.wiped, isTrue);
      expect(SCommSettings.nearby.value, isFalse);
      expect(
        AppSettings.store.getKeys().where(
          (key) => key.contains('.nearby.') && key != SCommSettings.nearby.key,
        ),
        isEmpty,
      );
    });

    testWidgets('the pages', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(420, 1000);
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await setUpPeople();
        await SCommNearby.turnOn(alice);
        await say(bob, cardOf(_card(_bob)));
      });
      Widget app(Widget page) => MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: page,
      );
      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await tester.pumpWidget(app(const NearbyPage()));
      await settle();
      expect(find.text('Not connecting'), findsOneWidget);
      expect(find.text('Ready'), findsOneWidget);
      expect(find.text('Meet for the first time'), findsNothing);

      phone.message('hello from the next seat');
      await tester.tap(find.text('4 hours'));
      await settle();
      final until = DateTime.fromMillisecondsSinceEpoch(phone.until!);
      expect(
        until.difference(DateTime.now()).inMinutes,
        inInclusiveRange(238, 240),
      );
      expect(find.textContaining('On until'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Turn off'));
      await settle();
      expect(find.text('Not connecting'), findsOneWidget);

      await tester.pumpWidget(app(NearbyChatPage(bob.userID!)));
      await settle();
      expect(find.text('hello from the next seat'), findsOneWidget);
      expect(phone.named('markRead'), isNotEmpty);
      expect(find.textContaining('Messages wait until'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'hi!');
      await tester.tap(find.byIcon(Icons.send_outlined));
      await settle();
      expect(phone.named('send').single.arguments, {
        'peer': _bob,
        'text': 'hi!',
        'reply_to': null,
      });
      expect(find.text('hi!'), findsOneWidget);
      expect(find.byIcon(Icons.schedule), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'go insecure!');
      await tester.tap(find.byIcon(Icons.send_outlined));
      await settle();
      expect(phone.named('send'), hasLength(1));

      await tester.longPress(find.text('hello from the next seat'));
      await settle();
      await tester.tap(find.text('👍'));
      await settle();
      expect(
        phone.named('react').single.arguments,
        containsPair('emoji', '👍'),
      );
      await tester.pumpWidget(const SizedBox());
      await settle();
      expect(SCommNearby.openChat, isNull);
    });
  });
}
