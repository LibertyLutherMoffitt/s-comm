// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:typed_data';

import 'package:fluffychat/s_comm/go_secure/cipher.dart';
import 'package:matrix/matrix.dart';

/// One bubble: the people in it and the key they share. Exists only on
/// devices that have the key, and only until somebody says "Go insecure".
///
/// It lives in a thread off the message that announced it.
class GoSecureSession {
  final String id;
  final String roomId;
  final Uint8List key;

  /// Everybody in the bubble, whoever started it included.
  final Set<String> members;
  final String startedBy;
  final DateTime created;

  /// When the server got the message that announced it, if that is known.
  final DateTime? announced;

  /// Members whose s-comm has confirmed that it has the key.
  final Set<String> joined;

  /// The root of its thread. Null while the announcement isn't known here, as
  /// the key arrives first, and for those from before bubbles had threads.
  /// Such a key only opens messages.
  final String? thread;

  /// The thread it was started in, if any.
  final String? parent;

  /// Whether its thread has been open on this device.
  final bool opened;

  const GoSecureSession({
    required this.id,
    required this.roomId,
    required this.key,
    required this.members,
    required this.startedBy,
    required this.created,
    this.announced,
    this.joined = const {},
    this.thread,
    this.parent,
    this.opened = false,
  });

  String get keyGroup => GoSecureCipher.keyGroup(id);

  String contextFor(String senderId) =>
      jsonEncode(['go-secure-1', roomId, id, senderId]);

  /// When it started. By the server's clock if possible, as [created] is by
  /// the clock of whoever started it, which may be wrong.
  DateTime get started => announced ?? created;

  GoSecureSession copyWith({
    Set<String>? joined,
    DateTime? announced,
    String? thread,
    bool? opened,
  }) => GoSecureSession(
    id: id,
    roomId: roomId,
    key: key,
    members: members,
    startedBy: startedBy,
    created: created,
    announced: announced ?? this.announced,
    joined: joined ?? this.joined,
    thread: thread ?? this.thread,
    parent: parent,
    opened: opened ?? this.opened,
  );

  /// What the other members' devices get, inside an Olm-encrypted message.
  Map<String, Object?> toKeyContent() => {
    'version': 1,
    'session_id': id,
    'room_id': roomId,
    'key': base64Encode(key),
    'members': members.toList(),
    'created': created.millisecondsSinceEpoch,
    'parent': ?parent,
  };

  Map<String, Object?> toJson() => {
    ...toKeyContent(),
    'started_by': startedBy,
    'joined': joined.toList(),
    'announced': ?announced?.millisecondsSinceEpoch,
    'thread_id': ?thread,
    'opened': opened,
  };

  /// Null if anything is missing or malformed.
  static GoSecureSession? tryFromKeyContent(
    Map<String, Object?> content, {
    required String startedBy,
  }) {
    final id = content.tryGet<String>('session_id');
    final roomId = content.tryGet<String>('room_id');
    final keyBase64 = content.tryGet<String>('key');
    final members = content.tryGetList<String>('members')?.toSet();
    final created = content.tryGet<int>('created');
    if (content['version'] != 1 ||
        id == null ||
        id.isEmpty ||
        roomId == null ||
        keyBase64 == null ||
        members == null ||
        created == null ||
        !members.contains(startedBy)) {
      return null;
    }
    final Uint8List key;
    final DateTime createdAt;
    try {
      key = base64Decode(keyBase64);
      createdAt = DateTime.fromMillisecondsSinceEpoch(created);
    } catch (_) {
      return null;
    }
    if (key.length != GoSecureCipher.keyLength) return null;
    return GoSecureSession(
      id: id,
      roomId: roomId,
      key: key,
      members: members,
      startedBy: startedBy,
      created: createdAt,
      parent: content.tryGet<String>('parent'),
    );
  }

  static GoSecureSession? tryFromJson(Map<String, Object?> json) {
    final startedBy = json.tryGet<String>('started_by');
    if (startedBy == null) return null;
    final announced = json.tryGet<int>('announced');
    return tryFromKeyContent(json, startedBy: startedBy)?.copyWith(
      joined: json.tryGetList<String>('joined')?.toSet() ?? {},
      announced: announced == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(announced),
      thread: json.tryGet<String>('thread_id'),
      opened: json['opened'] == true,
    );
  }
}
