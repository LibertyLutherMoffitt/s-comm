// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:collection/collection.dart';
import 'package:fluffychat/s_comm/wallpaper.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/flutter_matrix_dart_sdk_database/builder.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Downloaded files that belong together.
class StoredFiles {
  /// The chat they are from, or null for those of no chat that we know of.
  final Room? room;
  final List<File> files;
  final int bytes;

  const StoredFiles(this.room, this.files, this.bytes);
}

/// What s-comm keeps on this device: the pictures, videos and files it has
/// downloaded, by chat, and the database with the messages.
///
/// The Matrix SDK has one folder for the downloads of all accounts, named by
/// their address. Which chat one is from comes from the messages on this
/// device, so one whose message isn't here any more counts as [other], as do
/// profile pictures and custom emojis.
class StorageUsage {
  /// How the SDK names what is waiting to be sent. That's the only copy s-comm
  /// has, so it is left out of everything here.
  static final _unsent = RegExp(r'^(file|thumbnail)_');

  /// Decrypted copies of videos, made to play them (video_source.dart).
  static const _video = 's-comm-video-';

  /// Biggest first.
  final List<StoredFiles> chats;
  final StoredFiles other;

  /// The messages, keys and settings of the accounts.
  final int databaseBytes;

  const StorageUsage._(this.chats, this.other, this.databaseBytes);

  /// All that can be deleted: s-comm downloads it again when it's needed.
  List<File> get downloads => [
    for (final chat in chats) ...chat.files,
    ...other.files,
  ];

  int get downloadedBytes => chats.map((c) => c.bytes).sum + other.bytes;

  static Future<StorageUsage> measure(List<Client> clients) async {
    if (kIsWeb) return measureIn(clients, downloads: null, temporary: null);
    return measureIn(
      clients,
      downloads: await getFileStorageLocation(),
      temporary: await getTemporaryDirectory(),
    );
  }

  @visibleForTesting
  static Future<StorageUsage> measureIn(
    List<Client> clients, {
    required Directory? downloads,
    required Directory? temporary,
  }) async {
    final files = <(File, int)>[
      ...await _list(downloads, (name) => !_unsent.hasMatch(name)),
      // Other programs' files are in there too, and videos being written.
      ...await _list(
        temporary,
        (name) => name.startsWith(_video) && !name.endsWith('.part'),
      ),
    ];

    final roomOfName = <String, Room>{};
    final roomOfVideo = <String, Room>{};
    if (files.isNotEmpty) {
      for (final client in clients.where((c) => c.isLogged())) {
        await client.roomsLoading;
        for (final room in client.rooms.toList()) {
          final wallpaper = SCommWallpaper.of(room)?.url;
          if (wallpaper != null) roomOfName[_nameOf(wallpaper)] ??= room;
          for (final event in await client.database.getEventList(room)) {
            for (final uri in _addresses(event)) {
              roomOfName[_nameOf(uri)] ??= room;
              roomOfVideo['$_video${Uri.encodeComponent(uri.pathSegments.last)}_'] ??=
                  room;
            }
          }
        }
      }
    }

    // By ID, as two accounts can be in the same chat.
    final byRoom = <String?, List<(File, int)>>{};
    final rooms = <String, Room>{};
    for (final file in files) {
      final name = p.basename(file.$1.path);
      final room = name.startsWith(_video)
          ? roomOfVideo.entries
                .firstWhereOrNull((e) => name.startsWith(e.key))
                ?.value
          : roomOfName[name];
      if (room != null) rooms[room.id] ??= room;
      (byRoom[room?.id] ??= []).add(file);
    }
    StoredFiles group(Room? room, List<(File, int)> files) => StoredFiles(
      room,
      [for (final (file, _) in files) file],
      files.map((f) => f.$2).sum,
    );
    return StorageUsage._(
      [
        for (final MapEntry(:key, :value) in byRoom.entries)
          if (key != null) group(rooms[key], value),
      ].sorted((a, b) => b.bytes.compareTo(a.bytes)),
      group(null, byRoom[null] ?? const []),
      await _databaseBytes(clients),
    );
  }

  static Future<List<(File, int)>> _list(
    Directory? directory,
    bool Function(String name) counts,
  ) async {
    if (directory == null || !await directory.exists()) return const [];
    final files = <(File, int)>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File || !counts(p.basename(entity.path))) continue;
      final stat = await entity.stat();
      // Gone since it was listed.
      if (stat.type == FileSystemEntityType.notFound) continue;
      files.add((entity, stat.size));
    }
    return files;
  }

  static Iterable<Uri> _addresses(Event event) {
    if (event.type != EventTypes.Message && event.type != EventTypes.Sticker) {
      return const [];
    }
    try {
      return [
        ?event.attachmentMxcUrl,
        ?event.thumbnailMxcUrl,
      ].where((uri) => uri.pathSegments.isNotEmpty);
    } catch (_) {
      // Anyone can send a message with nonsense for an address.
      return const [];
    }
  }

  /// The SDK's name for a downloaded file, which it keeps to itself
  /// (DatabaseFileStorage). If it ever changes, files count as [other].
  static String _nameOf(Uri mxc) =>
      '${mxc.host.replaceAll('.', '_')}_${mxc.pathSegments.join('_')}_';

  static Future<int> _databaseBytes(List<Client> clients) async {
    if (kIsWeb) return 0;
    var bytes = 0;
    for (final client in clients) {
      final database = client.database;
      final path = database is MatrixSdkDatabase
          ? database.database?.path
          : null;
      if (path == null) continue;
      for (final suffix in ['', '-wal', '-shm', '-journal']) {
        final stat = await File('$path$suffix').stat();
        if (stat.type == FileSystemEntityType.file) bytes += stat.size;
      }
    }
    return bytes;
  }

  /// Deletes [files], and goes on if one is gone or in use.
  static Future<void> delete(List<File> files) async {
    for (final file in files) {
      try {
        await file.delete();
      } on FileSystemException catch (e) {
        Logs().d('Unable to delete a downloaded file', e);
      }
    }
  }
}
