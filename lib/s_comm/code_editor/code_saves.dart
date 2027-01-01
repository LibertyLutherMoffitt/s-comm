// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:fluffychat/s_comm/code_editor/shared_project.dart';
import 'package:fluffychat/utils/client_download_content_extension.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';

/// What someone saved, as the event in the room tells it.
class CodeSave {
  const CodeSave._({
    required this.senderId,
    required this.time,
    required this.changed,
    required this.version,
    required this.url,
    required this.key,
  });

  /// Null if [event] isn't a save, or one we can't read.
  static CodeSave? of(Event event) {
    try {
      if (event.content[CodeSaves.contentKey] case {
        'version': final String version,
        'changed': final List changed,
        'file': {
          'url': final String url,
          'k': final String k,
          'iv': final String iv,
          'sha256': final String sha256,
        },
      }) {
        final uri = Uri.parse(url);
        if (!uri.isScheme('mxc')) return null;
        final versionBytes = base64Decode(version);
        // Throws if it can't be read.
        SharedProject.covers(versionBytes, versionBytes);
        return CodeSave._(
          senderId: event.senderId,
          time: event.originServerTs,
          changed: changed.cast<String>().toList(),
          version: versionBytes,
          url: uri,
          key: (k: k, iv: iv, sha256: sha256),
        );
      }
    } catch (e, s) {
      Logs().w('Ignored a code save that makes no sense', e, s);
    }
    return null;
  }

  final String senderId;
  final DateTime time;

  /// The names of the files that were different from the save before.
  final List<String> changed;
  final Uint8List version;
  final Uri url;
  final ({String k, String iv, String sha256}) key;
}

/// The project of a chat, and its saves.
///
/// A save is an event in the room that points to an encrypted file with the
/// whole project and its history. All saves are related to the event that made
/// the room, so the server can list them without going through the chat.
///
/// What a save says is encrypted like a message, but its type isn't. With a
/// message's type the server would count it as unread and wake everyone's
/// phones, as it can't know that it's only a save. So it isn't shown in the
/// chat either. Saves from before 2027-01-02 are messages.
class CodeSaves extends ChangeNotifier {
  CodeSaves._(this.room) {
    room.client.onTimelineEvent.stream
        .where((event) => event.room.id == room.id)
        .listen((event) {
          // Our own is also told while it is on its way, and may not arrive.
          if (!event.status.isSynced) return;
          _someoneSent(event);
        });
  }

  /// The one of [room]. It keeps the project until s-comm is closed.
  factory CodeSaves.of(Room room) =>
      (_all[room.client] ??= {})[room.id] ??= CodeSaves._(room);

  static final _all = Expando<Map<String, CodeSaves>>();
  static const contentKey = 'top.ws42.scomm.code.save';
  static const _pageSize = 30;

  final Room room;
  final SharedProject project = SharedProject();

  /// Takes in a save. The page that shows the project sets it, as its text
  /// fields have to follow.
  void Function(Uint8List saved)? onMerge;

  final List<Uint8List> _savedVersions = [];

  /// What is in any of them.
  Uint8List _saved = SharedProject.nothing;
  bool _isLoaded = false;
  bool _isSaving = false;
  Future<void>? _loading;
  EventId? _rootId;

  /// Whether the saves were looked at since s-comm started.
  bool get isLoaded => _isLoaded;

  bool get isSaving => _isSaving;

  /// Whether there is something that no save has.
  bool get hasUnsaved => !project.isEmpty && !_savedVersions.any(project.isIn);

  /// Whether there are saves from before this device could read the chat.
  bool get hasUnreadable => _hasUnreadable;
  bool _hasUnreadable = false;

  /// Takes in what was saved. Throws if that isn't possible.
  Future<void> load() =>
      _loading ??= _load().whenComplete(() => _loading = null);

  Future<void> _load() async {
    final page = await list();
    var newestIsUnreadable = false;
    for (final (i, save) in page.saves.indexed) {
      if (save == null) {
        newestIsUnreadable |= i == 0;
        continue;
      }
      await _merge(save);
    }
    _hasUnreadable = newestIsUnreadable;
    _isLoaded = true;
    notifyListeners();
  }

  /// Usually only the newest has to be downloaded, as it has all the others.
  Future<void> _merge(CodeSave save) async {
    if (!project.has(save.version)) {
      final saved = await download(save);
      final merge = onMerge;
      merge == null ? project.receive(saved) : merge(saved);
    }
    _remember(save.version);
  }

  void _remember(Uint8List version) {
    _savedVersions.add(version);
    _saved = SharedProject.together(_saved, version);
  }

  Future<void> _someoneSent(Event event) async {
    try {
      // Not before [load], which then finds this one, too.
      if (!_isLoaded) return;
      final save = CodeSave.of(await _decrypt(event));
      if (save == null) return;
      await _merge(save);
      _hasUnreadable = false;
      notifyListeners();
    } catch (e, s) {
      Logs().w('Unable to take in a code save', e, s);
    }
  }

  static bool _isEncrypted(MatrixEvent event) =>
      event.type == EventTypes.Encrypted ||
      event.type == contentKey && event.content['algorithm'] != null;

  /// The SDK only does this by itself for messages.
  Future<Event> _decrypt(Event event) async {
    final encryption = room.client.encryption;
    if (encryption == null || !_isEncrypted(event)) return event;
    return encryption.decryptRoomEvent(
      Event(
        type: EventTypes.Encrypted,
        content: event.content,
        eventId: event.eventId,
        senderId: event.senderId,
        originServerTs: event.originServerTs,
        unsigned: event.unsigned,
        room: room,
      ),
      waitForKeyBackupAndRetry: true,
    );
  }

  /// The saves, the newest first, with null for one that can't be read here.
  Future<({List<CodeSave?> saves, String? next})> list({String? from}) async {
    final response = await room.client.getRelatingEventsWithRelType(
      room.id,
      await _root(),
      contentKey,
      from: from,
      limit: _pageSize,
      dir: .b,
    );
    final saves = <CodeSave?>[];
    for (final matrixEvent in response.chunk) {
      var event = Event.fromMatrixEvent(matrixEvent, room);
      if (event.redacted) continue;
      event = await _decrypt(event);
      final save = CodeSave.of(event);
      final isUnreadable =
          event.type == EventTypes.Encrypted ||
          event.messageType == MessageTypes.BadEncrypted;
      if (save != null || isUnreadable) saves.add(save);
    }
    return (saves: saves, next: response.nextBatch);
  }

  /// The project as it was saved, for [SharedProject.open].
  Future<Uint8List> download(CodeSave save) async {
    final client = room.client;
    final zipped = await client.nativeImplementations.decryptFile(
      EncryptedFile(
        data: await client.downloadMxcCached(save.url),
        k: save.key.k,
        iv: save.key.iv,
        sha256: save.key.sha256,
      ),
    );
    if (zipped == null) throw Exception('This save is damaged');
    return GZipDecoder().decodeBytes(zipped);
  }

  /// Saves the project to the chat, unless a save has it all already.
  Future<void> save() async {
    // Otherwise it could look like there are no other saves.
    if (!_isLoaded) await load();
    if (_isSaving || !hasUnsaved) return;
    _isSaving = true;
    notifyListeners();
    try {
      final client = room.client;
      final version = project.version;
      final changed = project.changedSince(_saved);
      final file = await encryptFile(
        Uint8List.fromList(GZipEncoder().encodeBytes(project.save())),
      );
      final url = await client.uploadContent(
        file.data,
        filename: 'file',
        contentType: 'application/octet-stream',
      );
      await _send({
        contentKey: {
          'version': base64Encode(version),
          'changed': changed,
          'file': {
            'url': url.toString(),
            'k': file.k,
            'iv': file.iv,
            'sha256': file.sha256,
          },
        },
        'm.relates_to': {'rel_type': contentKey, 'event_id': await _root()},
      });
      _remember(version);
    } finally {
      _isSaving = false;
      notifyListeners();
    }
  }

  Future<void> _send(Map<String, Object?> content) async {
    final client = room.client;
    final encrypted = await client.encryption?.encryptGroupMessagePayload(
      room.id,
      content,
      type: contentKey,
    );
    // It gives back what it got if the room isn't encrypted.
    if (encrypted == null || encrypted['ciphertext'] == null) {
      throw Exception('The save could not be encrypted');
    }
    await client.sendMessage(
      room.id,
      contentKey,
      client.generateUniqueTransactionId(),
      encrypted,
    );
  }

  /// The event that made the room, which everyone in it can see.
  Future<EventId> _root() async {
    if (_rootId case final id?) return id;
    final known = room.getState(EventTypes.RoomCreate);
    if (known is MatrixEvent) return _rootId = known.eventId;
    final event = await room.client.getRoomStateWithKey(
      room.id,
      EventTypes.RoomCreate,
      '',
      format: .event,
    );
    return _rootId = EventId(event['event_id'] as String);
  }
}
