// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/code_editor/code_saves.dart';
import 'package:fluffychat/s_comm/code_editor/shared_project.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'utils/mini_homeserver.dart';
import 'utils/set_up_vodozemac.dart';

/// Runs against a real homeserver with open registration instead of the small
/// one in memory:
///
///     CODE_HOMESERVER=http://localhost:8008 \
///       flutter test test/s_comm_code_saves_test.dart
final _realServer = Platform.environment['CODE_HOMESERVER'];

void main() {
  late MiniHomeserver server;
  final clients = <Client>[];
  var count = 0;

  setUpAll(() async {
    await setUpVodozemac();
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    if (_realServer != null) HttpOverrides.global = null;
  });

  setUp(() => server = MiniHomeserver());

  tearDown(() async {
    for (final client in clients) {
      await client.dispose();
    }
    clients.clear();
  });

  Future<Client> join(String name) async {
    final n = '$name${count++}';
    final client = Client(
      n,
      httpClient: _realServer == null ? server.client() : http.Client(),
      database: await MatrixSdkDatabase.init(
        n,
        database: await databaseFactoryFfi.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        ),
        sqfliteFactory: databaseFactoryFfi,
      ),
    );
    client.backgroundSync = false;
    client.homeserver = Uri.parse(_realServer ?? 'https://localhost');
    await client.register(
      username: _realServer == null
          ? name
          : '$n-${DateTime.now().millisecondsSinceEpoch}',
      password: 'password',
      auth: AuthenticationData(type: 'm.login.dummy'),
    );
    clients.add(client);
    return client;
  }

  Future<void> sync() async {
    for (var i = 0; i < 3; i++) {
      for (final client in clients) {
        await client.oneShotSync(timeout: Duration.zero);
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }

  Future<String> makeRoom(Client owner, List<Client> others) async {
    final id = await owner.createRoom(
      invite: [for (final other in others) other.userID!],
      initialState: [
        StateEvent(
          content: {
            'algorithm': Client.supportedGroupEncryptionAlgorithms.first,
          },
          type: EventTypes.Encryption,
        ),
      ],
    );
    await sync();
    for (final other in others) {
      await other.joinRoomById(id);
    }
    await sync();
    return id;
  }

  CodeSaves open(Client client, String room) =>
      CodeSaves.of(client.getRoomById(RoomId(room))!);

  Map<String, String> textsOf(SharedProject project) => {
    for (final MapEntry(:key, :value) in project.files.entries)
      value: project.textOf(key),
  };

  test('what one saves, the other has', () async {
    final ann = await join('ann');
    final bo = await join('bo');
    final room = await makeRoom(ann, [bo]);
    final anns = open(ann, room);
    await anns.load();
    expect(anns.hasUnsaved, isFalse);
    final file = anns.project.add('main.py').file;
    anns.project.edit(file, (start: 0, end: 0, text: 'secret = 1'));
    expect(anns.hasUnsaved, isTrue);
    await anns.save();
    expect(anns.hasUnsaved, isFalse);
    await sync();

    final bos = open(bo, room);
    await bos.load();
    expect(textsOf(bos.project), {'main.py': 'secret = 1'});
    expect(bos.hasUnsaved, isFalse);
    expect(bos.hasUnreadable, isFalse);
    // The same again isn't another save.
    await bos.save();
    expect((await bos.list()).saves, hasLength(1));

    // It reaches someone who has the files open without LiveKit, too.
    bos.project.edit(file, (start: 0, end: 0, text: '# Bo\n'));
    bos.project.add('util.py');
    await bos.save();
    await sync();
    expect(textsOf(anns.project), {
      'main.py': '# Bo\nsecret = 1',
      'util.py': '',
    });
    expect(anns.hasUnsaved, isFalse);

    // The history has every version as it was.
    final saves = (await anns.list()).saves.nonNulls.toList();
    expect(saves.map((save) => save.senderId), [bo.userID, ann.userID]);
    expect(saves.first.changed, ['main.py', 'util.py']);
    expect(saves.last.changed, ['main.py']);
    expect(textsOf(SharedProject.open(await anns.download(saves.last))), {
      'main.py': 'secret = 1',
    });

    // The chat doesn't show it, and the server can't read it.
    final timeline = await anns.room.getTimeline();
    expect(
      timeline.events.filterByVisibleInGui().where((event) => !event.isState),
      isEmpty,
    );
    timeline.cancelSubscriptions();
    if (_realServer == null) {
      final seen = [
        jsonEncode(server.events),
        for (final file in server.media.values) latin1.decode(file),
      ].join();
      expect(seen, isNot(contains('main.py')));
      expect(seen, isNot(contains('secret')));
    }
  });

  test('nobody is notified', () async {
    final ann = await join('ann');
    final bo = await join('bo');
    final room = await makeRoom(ann, [bo]);
    final bosRoom = bo.getRoomById(RoomId(room))!;
    // Where the chat's list got to, and what a push rule could match.
    final before = bosRoom.lastEvent?.eventId;
    final sent = <Event>[];
    final subscription = bo.onTimelineEvent.stream.listen(sent.add);
    final anns = open(ann, room);
    anns.project.add('main.py');
    await anns.save();
    await sync();
    await subscription.cancel();
    expect(sent.single.type, CodeSaves.contentKey);
    expect(sent.single.content['ciphertext'], isNotNull);
    expect(bo.pushruleEvaluator.match(sent.single).notify, isFalse);
    expect(bosRoom.lastEvent?.eventId, before);
    expect(bosRoom.notificationCount, 0);
  });

  test('reads saves that are messages, from before 2027-01-02', () async {
    final ann = await join('ann');
    final bo = await join('bo');
    final room = await makeRoom(ann, [bo]);
    final anns = open(ann, room);
    anns.project.add('main.py');
    await anns.save();
    final save = (await anns.list()).saves.single!;
    final create = anns.room.getState(EventTypes.RoomCreate)! as MatrixEvent;
    server.events.removeLast();
    await anns.room.sendEvent({
      'msgtype': MessageTypes.Notice,
      'body': 'Saved the shared code: main.py',
      CodeSaves.contentKey: {
        'version': base64Encode(save.version),
        'changed': save.changed,
        'file': {
          'url': '${save.url}',
          'k': save.key.k,
          'iv': save.key.iv,
          'sha256': save.key.sha256,
        },
      },
      'm.relates_to': {
        'rel_type': CodeSaves.contentKey,
        'event_id': create.eventId,
      },
    });
    await sync();
    final bos = open(bo, room);
    await bos.load();
    expect(textsOf(bos.project), {'main.py': ''});
  }, skip: _realServer != null);

  test('saves that were made apart come together', () async {
    final ann = await join('ann');
    final bo = await join('bo');
    final cy = await join('cy');
    final room = await makeRoom(ann, [bo, cy]);
    final anns = open(ann, room);
    final bos = open(bo, room);
    await anns.load();
    await bos.load();
    anns.project.add('ann.py');
    bos.project.add('bo.py');
    await anns.save();
    await bos.save();
    final cys = open(cy, room);
    await sync();
    await cys.load();
    for (final saves in [anns, bos, cys]) {
      expect(saves.project.files.values, ['ann.py', 'bo.py']);
      // No save has both yet.
      expect(saves.hasUnsaved, isTrue);
    }
    await cys.save();
    await sync();
    expect(anns.hasUnsaved, isFalse);
    expect(bos.hasUnsaved, isFalse);
  });

  test('who joins later is told that there is something', () async {
    final ann = await join('ann');
    final room = await makeRoom(ann, []);
    final anns = open(ann, room);
    anns.project.add('main.py');
    await anns.save();

    final bo = await join('bo');
    await anns.room.invite(bo.userID!, waitForSync: false);
    await sync();
    await bo.joinRoomById(RoomId(room));
    await sync();
    final bos = open(bo, room);
    await bos.load();
    expect(bos.project.files, isEmpty);
    expect(bos.hasUnreadable, isTrue);
    expect((await bos.list()).saves, [null]);

    anns.project.add('util.py');
    await anns.save();
    await sync();
    expect(bos.project.files.values, ['main.py', 'util.py']);
    expect(bos.hasUnreadable, isFalse);
  });

  test('a save that fails can be tried again', () async {
    final ann = await join('ann');
    final anns = open(ann, await makeRoom(ann, []));
    await anns.load();
    anns.project.add('main.py');
    server.offline = true;
    await expectLater(anns.save(), throwsA(anything));
    expect(anns.hasUnsaved, isTrue);
    expect(anns.isSaving, isFalse);
    server.offline = false;
    await anns.save();
    expect(anns.hasUnsaved, isFalse);
  }, skip: _realServer != null);

  test('messages that only look like a save change nothing', () async {
    final ann = await join('ann');
    final anns = open(ann, await makeRoom(ann, []));
    anns.project.add('main.py');
    await anns.save();
    final create = anns.room.getState(EventTypes.RoomCreate)! as MatrixEvent;
    for (final save in [
      null,
      'x',
      {'version': 'x'},
      {
        'version': 'AAAA',
        'changed': [1],
        'file': {'url': 'https://x', 'k': '', 'iv': '', 'sha256': ''},
      },
    ]) {
      await anns.room.sendEvent({
        'msgtype': 'm.notice',
        'body': 'x',
        CodeSaves.contentKey: save,
        'm.relates_to': {
          'rel_type': CodeSaves.contentKey,
          'event_id': create.eventId,
        },
      });
    }
    await sync();
    expect((await anns.list()).saves, hasLength(1));
    await anns.load();
    expect(anns.project.files.values, ['main.py']);
  });
}
