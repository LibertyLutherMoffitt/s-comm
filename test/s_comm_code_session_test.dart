// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:fluffychat/s_comm/code_editor/code_session.dart';
import 'package:fluffychat/s_comm/code_editor/shared_project.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Stands in for LiveKit and Matrix between the sessions.
class _Server {
  final Map<String, _Device> online = {};
  final Set<String> members = {'@ann:b', '@bo:b', '@cy:b'};
  final List<Uint8List> seen = [];
  int keysToDrop = 0;
  bool dropPackets = false;
}

class _Device implements CodeTransport {
  _Device(this.server, this.userId) {
    session = CodeSession(
      roomId: '!room:b',
      me: (userId: userId, deviceId: 'D$userId'),
      project: project,
      transport: this,
      isMember: server.members.contains,
      describe: (userId) => (name: userId, color: Colors.green),
    );
    addTearDown(session.dispose);
  }

  final _Server server;
  final String userId;

  /// Everyone has the same empty file from the start.
  static final _empty = (SharedProject()..add('main.py')).save();
  final SharedProject project = SharedProject.open(_empty);
  late final CodeSession session;

  /// Not the user's name, as LiveKit doesn't tell it either.
  String get connection => 'c$userId';

  void connect() {
    for (final other in server.online.values) {
      other.session.joined(connection);
    }
    server.online[connection] = this;
    session.connected();
  }

  void disconnect() {
    server.online.remove(connection);
    session.disconnected();
    for (final other in server.online.values) {
      other.session.left(connection);
    }
  }

  void type(String text, {int? at}) {
    final controller = session.controller!;
    final start = at ?? controller.text.length;
    controller.value = TextEditingValue(
      text: controller.text.replaceRange(start, start, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  String get text => session.controller!.text;

  @override
  Future<void> send(Uint8List packet, {String? to}) async {
    if (!server.online.containsKey(connection) || server.dropPackets) return;
    expect(packet.length, lessThan(15 * 1024));
    server.seen.add(packet);
    for (final MapEntry(:key, :value) in server.online.entries.toList()) {
      if (key == connection || (to != null && key != to)) continue;
      scheduleMicrotask(() => value.session.receive(connection, packet));
    }
  }

  @override
  Future<void> sendKey(CodeDevice to, Map<String, Object?> content) async {
    if (server.keysToDrop > 0) {
      server.keysToDrop--;
      throw Exception('No network');
    }
    // Slower than LiveKit, like Matrix.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    server.online['c${to.userId}']?.session.receiveKey((
      userId: userId,
      deviceId: 'D$userId',
    ), jsonDecode(jsonEncode(content)) as Map<String, Object?>);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle([int milliseconds = 150]) =>
      Future<void>.delayed(Duration(milliseconds: milliseconds));

  test('everyone gets what the others type, and sees their cursors', () async {
    final server = _Server();
    final ann = _Device(server, '@ann:b')
      ..type('one ')
      ..connect();
    final bo = _Device(server, '@bo:b')..connect();
    await settle();
    expect(bo.text, 'one ');
    bo.type('two');
    await settle();
    expect(ann.text, 'one two');
    expect(ann.session.others.map((other) => other.userId), ['@bo:b']);
    final cursor = ann.session.controller!.others.values.single;
    expect(cursor.name, '@bo:b');
    expect(cursor.selection.extentOffset, 7);

    bo.disconnect();
    expect(ann.session.others, isEmpty);
    expect(ann.session.controller!.others, isEmpty);
  });

  test('someone who closes the file is gone at once', () async {
    final server = _Server();
    final ann = _Device(server, '@ann:b')..connect();
    final bo = _Device(server, '@bo:b')..connect();
    await settle();
    bo.type('x');
    await settle();
    // LiveKit can be wrong about it for a moment.
    ann.session.left(bo.connection);
    expect(ann.session.others, isEmpty);
    bo.type('y');
    await settle();
    expect(ann.session.others, hasLength(1));
    await bo.session.leave();
    ann.type('z');
    await settle();
    expect(ann.session.others, isEmpty);
    expect(ann.session.controller!.others, isEmpty);
    // Bo's file may be open again already, so nothing goes in through this.
    expect(bo.text, 'xy');
  });

  test('everyone has all files, and sees who is in which', () async {
    final server = _Server();
    final ann = _Device(server, '@ann:b')..connect();
    final bo = _Device(server, '@bo:b')..connect();
    await settle();
    final main = ann.session.openFile!;
    ann.session.addFile('util.py');
    final util = ann.session.openFile!;
    ann.type('helper');
    await settle();
    expect(bo.project.files.values, ['main.py', 'util.py']);
    // Bo is not taken along, but sees where Ann is.
    expect(bo.session.openFile, main);
    expect(bo.text, '');
    expect(bo.session.othersIn(util).single.userId, '@ann:b');
    expect(bo.session.othersIn(main), isEmpty);
    bo.session.open(util);
    expect(bo.text, 'helper');
    expect(bo.session.controller!.others.values.single.name, '@ann:b');

    // Edits to a file that isn't open here are there later.
    ann.session.open(main);
    bo.type('s');
    await settle();
    expect(bo.session.controller!.others, isEmpty);
    expect(ann.text, '');
    expect(ann.session.controllerOf(util).text, 'helpers');

    bo.session.renameFile(util, 'notes.md');
    await settle();
    expect(ann.project.files[util], 'notes.md');
    expect(ann.session.controllerOf(util).language, 'md');

    // Whoever is in a deleted file goes to another.
    ann.session.deleteFile(util);
    await settle();
    expect(bo.session.openFile, main);
    bo.session.restoreFile(util, 'notes.md', 'old text');
    await settle();
    expect(ann.project.files[util], 'notes.md');
    expect(ann.session.controllerOf(util).text, 'old text');
  });

  test('what was saved goes into the open files', () async {
    final server = _Server();
    final ann = _Device(server, '@ann:b')..type('one');
    final bo = _Device(server, '@bo:b')..type('two ');
    bo.session.mergeSaved(ann.project.save());
    expect(bo.text, allOf(contains('one'), contains('two ')));
    bo.session.controller!.undo();
    expect(bo.text, 'one');
  });

  test('the server in between can read nothing', () async {
    final server = _Server();
    _Device(server, '@ann:b')
      ..type('secret plan')
      ..connect();
    final bo = _Device(server, '@bo:b')..connect();
    await settle();
    expect(bo.text, 'secret plan');
    expect(server.seen, isNotEmpty);
    for (final packet in server.seen) {
      expect(latin1.decode(packet), isNot(contains('secret')));
    }
  });

  test('edits made without a connection come later', () async {
    final server = _Server();
    final ann = _Device(server, '@ann:b')..connect();
    final bo = _Device(server, '@bo:b')..connect();
    ann.type('start');
    await settle();
    bo.disconnect();
    bo.type(' of Bo');
    ann.type('A ', at: 0);
    await settle();
    expect(ann.text, 'A start');
    bo.connect();
    await settle();
    expect(ann.text, 'A start of Bo');
    expect(bo.text, ann.text);
  });

  test('someone who starts again without our key gets it again', () async {
    final server = _Server();
    final ann = _Device(server, '@ann:b')..connect();
    _Device(server, '@bo:b').connect();
    await settle();
    ann.disconnect();
    // Bo's app was closed and opened while Ann was away.
    server.online.remove('c@bo:b');
    final bo = _Device(server, '@bo:b')..connect();
    ann.type('hi');
    ann.connect();
    await settle();
    expect(bo.text, 'hi');
    bo.type('!');
    await settle();
    expect(ann.text, 'hi!');
  });

  test('a lost edit or key is made up for', () async {
    final server = _Server()..keysToDrop = 1;
    final ann = _Device(server, '@ann:b')..connect();
    final bo = _Device(server, '@bo:b')..connect();
    await settle();
    ann.type('a');
    bo.type('b');
    await settle();
    // A new hello, as after a short break, brings what is missing.
    ann.session.connected();
    await settle();
    expect(ann.text, bo.text);
    expect(ann.text, hasLength(2));

    server.dropPackets = true;
    ann.type('lost');
    await settle();
    server.dropPackets = false;
    ann.type('!');
    await settle();
    expect(bo.text, ann.text);
  });

  test('who left the room can read nothing new', () async {
    final server = _Server();
    final ann = _Device(server, '@ann:b')..connect();
    final bo = _Device(server, '@bo:b')..connect();
    final cy = _Device(server, '@cy:b')..connect();
    ann.type('old');
    await settle();
    expect(cy.text, 'old');

    server.members.remove('@cy:b');
    ann.session.membersChanged();
    bo.session.membersChanged();
    ann.type(' new');
    await settle();
    expect(bo.text, 'old new');
    expect(cy.text, 'old');
    expect(ann.session.others.map((other) => other.userId), ['@bo:b']);
    // Neither do they get in again, or write.
    cy.session.connected();
    cy.type('bad');
    await settle();
    expect(cy.text, 'oldbad');
    expect(ann.text, 'old new');
  });

  test('a big paste arrives in parts', () async {
    final server = _Server();
    final ann = _Device(server, '@ann:b')..connect();
    final bo = _Device(server, '@bo:b')..connect();
    await settle();
    ann.type(List.generate(2000, (i) => 'line $i 🍉\n').join());
    await settle(1500);
    expect(bo.text, ann.text);
    expect(server.seen.length, greaterThan(10));
  });

  test('nonsense from the server changes nothing', () async {
    final server = _Server();
    final ann = _Device(server, '@ann:b')..connect();
    final bo = _Device(server, '@bo:b')..connect();
    ann.type('fine');
    await settle();
    final random = Random(1);
    final real = server.seen.where((packet) => packet.first == 1).toList();
    for (var i = 0; i < 300; i++) {
      final packet = Uint8List.fromList(real[random.nextInt(real.length)]);
      switch (random.nextInt(4)) {
        case 0: // The same once more.
          break;
        case 1:
          packet[random.nextInt(packet.length)] ^= 1 << random.nextInt(8);
        case 2:
          packet.fillRange(1, packet.length, random.nextInt(256));
        case 3:
          await bo.session.receive(
            'x',
            Uint8List.sublistView(packet, 0, random.nextInt(packet.length)),
          );
          continue;
      }
      await bo.session.receive(['x', ann.connection][i % 2], packet);
    }
    for (final hello in ['', '{', '[]', '{}', '{"user_id":1}']) {
      await bo.session.receive(
        'x',
        Uint8List.fromList([0, ...utf8.encode(hello)]),
      );
    }
    for (final key in <Map<String, Object?>>[
      {},
      {'room_id': '!room:b'},
      {'room_id': '!room:b', 'key_id': 'AAAAAAAAAAA=', 'key': 'AAAA'},
    ]) {
      await bo.session.receiveKey((userId: '@ann:b', deviceId: 'X'), key);
    }
    expect(bo.text, 'fine');
    ann.type('!');
    await settle();
    expect(bo.text, 'fine!');
  });

  test('three people typing with breaks end up the same', () async {
    final server = _Server();
    final random = Random(7);
    final all = [
      for (final name in ['@ann:b', '@bo:b', '@cy:b'])
        _Device(server, name)..connect(),
    ];
    for (var i = 0; i < 400; i++) {
      final one = all[random.nextInt(3)];
      switch (random.nextInt(12)) {
        case 0:
          server.online.containsKey(one.connection)
              ? one.disconnect()
              : one.connect();
        case 1 || 2:
          one.session.controller!.undo();
        default:
          one.type('$i ', at: random.nextInt(one.text.length + 1));
      }
      if (random.nextInt(4) == 0) await settle(random.nextInt(12));
    }
    for (final one in all) {
      if (!server.online.containsKey(one.connection)) one.connect();
    }
    await settle(1000);
    expect(all[1].text, all.first.text);
    expect(all[2].text, all.first.text);
    expect(all.first.text, isNotEmpty);
  });
}
