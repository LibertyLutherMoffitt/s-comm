// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';
import 'dart:typed_data';

import 'package:fluffychat/s_comm/storage/storage_usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'utils/mini_homeserver.dart';
import 'utils/set_up_vodozemac.dart';

void main() {
  late Directory root;
  late Directory downloads;
  late Directory temporary;
  late Client client;
  late MiniHomeserver server;

  setUp(() async {
    await setUpVodozemac();
    root = await Directory.systemTemp.createTemp('s_comm_storage');
    downloads = await Directory(p.join(root.path, 'downloads')).create();
    temporary = await Directory(p.join(root.path, 'tmp')).create();
    server = MiniHomeserver();
    client = Client(
      'storage',
      httpClient: server.client(),
      database: await MatrixSdkDatabase.init(
        'storage',
        database: await databaseFactoryFfi.openDatabase(
          p.join(root.path, 'storage.sqlite'),
        ),
        sqfliteFactory: databaseFactoryFfi,
        maxFileSize: 1000,
        fileStorageLocation: downloads.uri,
        deleteFilesAfterDuration: const Duration(days: 30),
      ),
    )..backgroundSync = false;
    client.homeserver = Uri.parse('https://localhost');
    await client.register(username: 'alice', password: 'x');
  });

  tearDown(() async {
    await client.dispose();
    await root.delete(recursive: true);
  });

  Future<void> store(String uri, int size) =>
      client.database.storeFile(Uri.parse(uri), Uint8List(size), 0);
  Future<StorageUsage> measure() => StorageUsage.measureIn(
    [client],
    downloads: downloads,
    temporary: temporary,
  );
  void picture(String room, Map<String, Object?> content) => server.add(
    room,
    client.userID!,
    'm.room.message',
    {'msgtype': 'm.image', 'body': 'p.jpg', ...content},
  );

  test('downloads are counted for their chat, the biggest first', () async {
    final small = await client.createRoom();
    final big = await client.createRoom();
    picture(small, {'url': 'mxc://my.server.org/small_1'});
    picture(big, {
      'file': {'url': 'mxc://my.server.org/big'},
      'info': {
        'thumbnail_file': {'url': 'mxc://my.server.org/thumb'},
      },
    });
    // Nonsense that anyone could send.
    picture(big, {'url': 'mxc://'});
    picture(big, {'url': 5});
    await client.oneShotSync(timeout: Duration.zero);

    // By the SDK itself, so this fails if it ever changes the names.
    await store('mxc://my.server.org/small_1', 10);
    await store('mxc://my.server.org/big', 200);
    await store('mxc://my.server.org/thumb', 30);
    await store('mxc://my.server.org/avatar', 5);
    // A copy to play it, one being written, and another program's file.
    await File(
      p.join(temporary.path, 's-comm-video-big_v.mp4'),
    ).writeAsBytes(Uint8List(400));
    await File(
      p.join(temporary.path, 's-comm-video-big_v.mp4.part'),
    ).writeAsBytes(Uint8List(7));
    final foreign = await File(
      p.join(temporary.path, 'taxes.pdf'),
    ).writeAsBytes(Uint8List(7));

    final usage = await measure();
    expect(
      [for (final c in usage.chats) (c.room?.id, c.bytes, c.files.length)],
      [(big, 630, 3), (small, 10, 1)],
    );
    expect(usage.other.bytes, 5);
    expect(usage.downloadedBytes, 645);
    expect(usage.databaseBytes, greaterThan(0));

    await StorageUsage.delete(usage.chats.first.files);
    // Twice does no harm.
    await StorageUsage.delete(usage.chats.first.files);
    final after = await measure();
    expect(after.chats.single.room?.id, small);
    await StorageUsage.delete(after.downloads);
    expect((await measure()).downloads, isEmpty);
    expect(await foreign.exists(), isTrue);
  });

  test('a file waiting to be sent is never offered', () async {
    await store('cache://file/txid1', 100);
    await store('cache://thumbnail/txid1', 10);
    final usage = await measure();
    expect(usage.downloads, isEmpty);
    expect(await downloads.list().length, 2);
  });
}
