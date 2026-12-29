// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:fluffychat/s_comm/code_editor/shared_text.dart';
import 'package:fluffychat/s_comm/code_editor/shared_text_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:matrix/matrix.dart' show Logs, TryGetMapExtension;
import 'package:webcrypto/webcrypto.dart';

typedef CodeDevice = ({String userId, String deviceId});

/// How a [CodeSession] reaches the others.
abstract interface class CodeTransport {
  /// Sends a packet to everyone with the file open, or only to the connection
  /// [to]. Packets arrive in the order they were sent.
  Future<void> send(Uint8List packet, {String? to});

  /// Sends a key over an encrypted channel that proves who sent it.
  Future<void> sendKey(CodeDevice to, Map<String, Object?> content);
}

/// One file that is open here and on other devices at the same time.
///
/// Everyone encrypts with a key of their own, which they give to the devices of
/// the room's members through Matrix. The server in between only sees which
/// devices are there, and how much they send.
class CodeSession extends ChangeNotifier {
  CodeSession({
    required this.roomId,
    required this.me,
    required SharedText file,
    required String language,
    required this.transport,
    required this.isMember,
    required this.describe,
  }) : _file = file {
    controller = SharedTextController(
      file,
      language: language,
      toOthers: (edits) => _sendSealed(_Kind.edits, edits),
    )..addListener(_cursorMayHaveMoved);
    _newKey();
  }

  static const _hello = 0;
  static const _sealed = 1;
  static const _keyIdLength = 8;
  static const _nonceLength = 12;

  /// LiveKit takes 15 KiB reliably in one packet.
  static const _partLength = 14000;

  /// About 28 MB. More than that in one message is a mistake or an attack.
  static const _mostParts = 2048;
  static const _mostUnfinished = 32;
  static const _cursorDelay = Duration(milliseconds: 60);
  static const _askAgainDelay = Duration(seconds: 2);

  final String roomId;
  final CodeDevice me;
  final CodeTransport transport;

  /// Whether this user is in the room now.
  final bool Function(String userId) isMember;
  final ({String name, Color color}) Function(String userId) describe;
  final SharedText _file;
  late final SharedTextController controller;

  final _random = Random.secure();
  late Uint8List _keyId;
  late Uint8List _rawKey;
  late Future<AesGcmSecretKey> _key;

  /// The devices that have our current key.
  final Set<CodeDevice> _haveKey = {};

  /// The others' keys by their id.
  final Map<String, ({CodeDevice device, AesGcmSecretKey key})> _keys = {};

  /// Who said hello on which connection.
  final Map<String, CodeDevice> _present = {};
  final Map<String, List<Uint8List?>> _unfinished = {};
  final Map<String, DateTime> _lastAsked = {};

  int _messageId = 0;
  Timer? _cursorTimer;
  (TextSelection, String)? _sentCursor;
  Future<void> _sending = Future.value();
  Future<void> _receiving = Future.value();
  bool _leaving = false;
  bool _disposed = false;

  /// The others who have the file open and can read what we write.
  Set<CodeDevice> get others => {
    for (final device in _present.values)
      if (_haveKey.contains(device) &&
          _keys.values.any((key) => key.device == device))
        device,
  };

  /// Call when the connection is there, also after it was lost.
  void connected() {
    if (_disposed) return;
    _sayHello();
    // Whatever was typed meanwhile.
    _sendVersion(ask: true);
  }

  /// Call when the connection is lost. Editing goes on.
  void disconnected() {
    if (_disposed) return;
    _present.clear();
    // Who comes back may have started again without our key.
    _haveKey.clear();
    _unfinished.clear();
    for (final id in controller.others.keys.toList()) {
      controller.moveOther(id, null);
    }
    notifyListeners();
  }

  void joined(String connection) {
    if (!_disposed) _sayHello(to: connection);
  }

  /// LiveKit tells this up to 5 seconds late, and not at all about someone who
  /// was only there for a moment. So they say it themselves in [leave].
  void left(String connection) {
    if (_disposed) return;
    final device = _present.remove(connection);
    if (device == null || _present.containsValue(device)) return;
    controller.moveOther(_cursorId(device), null);
    notifyListeners();
  }

  /// Tells the others that we close the file. Nothing is taken in any more.
  Future<void> leave() {
    _leaving = true;
    _cursorTimer?.cancel();
    _sendSealed(_Kind.left, Uint8List(0));
    return _sending;
  }

  /// Call when someone may have left the room. They must not read any further.
  void membersChanged() {
    if (_disposed) return;
    final gone = {
      ..._haveKey,
      for (final key in _keys.values) key.device,
    }.where((device) => !isMember(device.userId)).toSet();
    if (gone.isEmpty) return;
    _keys.removeWhere((_, key) => gone.contains(key.device));
    _present.removeWhere((_, device) => gone.contains(device));
    for (final device in gone) {
      controller.moveOther(_cursorId(device), null);
    }
    final stay = _haveKey.difference(gone);
    _haveKey.clear();
    _newKey();
    for (final device in stay) {
      _giveKey(device);
    }
    notifyListeners();
  }

  /// Takes in a packet from [connection].
  Future<void> receive(String connection, Uint8List packet) =>
      _receiving = _receiving.then((_) async {
        if (_leaving || _disposed || packet.isEmpty) return;
        try {
          switch (packet.first) {
            case _hello:
              _receiveHello(connection, packet);
            case _sealed:
              await _receiveSealed(connection, packet);
          }
        } catch (e, s) {
          Logs().w('Ignored a code packet that makes no sense', e, s);
        }
      });

  /// Takes in a key that [from] sent us with [CodeTransport.sendKey].
  Future<void> receiveKey(CodeDevice from, Map<String, Object?> content) async {
    if (content.tryGet<String>('room_id') != roomId ||
        from == me ||
        !isMember(from.userId)) {
      return;
    }
    try {
      final id = content['key_id'] as String;
      if (base64Decode(id).length != _keyIdLength) return;
      final known = _keys[id];
      if (known != null && known.device != from) return;
      final key = await AesGcmSecretKey.importRawKey(
        base64Decode(content['key'] as String),
      );
      if (_leaving || _disposed) return;
      // Only their newest key, as they don't go back to an older one.
      _keys.removeWhere((_, key) => key.device == from);
      _keys[id] = (device: from, key: key);
    } catch (e, s) {
      Logs().w('Ignored a code key that makes no sense', e, s);
      return;
    }
    notifyListeners();
    // What they sent before that was lost.
    _sendVersion(ask: true);
    _sentCursor = null;
    _cursorMayHaveMoved();
  }

  void _newKey() {
    _keyId = _randomBytes(_keyIdLength);
    _rawKey = _randomBytes(32);
    _key = AesGcmSecretKey.importRawKey(_rawKey);
  }

  Uint8List _randomBytes(int length) => Uint8List.fromList([
    for (var i = 0; i < length; i++) _random.nextInt(256),
  ]);

  Future<void> _giveKey(CodeDevice device) async {
    if (!_haveKey.add(device)) return;
    final keyId = _keyId;
    try {
      await transport.sendKey(device, {
        'room_id': roomId,
        'key_id': base64Encode(keyId),
        'key': base64Encode(_rawKey),
      });
    } catch (e, s) {
      Logs().w('Unable to share the code key', e, s);
      if (identical(keyId, _keyId)) _haveKey.remove(device);
    }
    if (!_disposed) notifyListeners();
  }

  /// Tells who we are, so that we get the others' keys. This isn't encrypted:
  /// a false one only sends a key to another member.
  void _sayHello({String? to, bool isReply = false}) => _send(
    () => [
      Uint8List.fromList([
        _hello,
        ...utf8.encode(
          jsonEncode({
            'user_id': me.userId,
            'device_id': me.deviceId,
            'reply': isReply,
          }),
        ),
      ]),
    ],
    to: to,
  );

  void _receiveHello(String connection, Uint8List packet) {
    final json = jsonDecode(utf8.decode(packet.sublist(1)));
    if (json is! Map<String, Object?>) return;
    final device = (
      userId: json['user_id'] as String,
      deviceId: json['device_id'] as String,
    );
    if (device == me || !isMember(device.userId)) return;
    _present[connection] = device;
    if (json['reply'] != true) {
      // They may have started again, and have nothing any more.
      _haveKey.remove(device);
      _sayHello(to: connection, isReply: true);
    }
    _giveKey(device);
    notifyListeners();
  }

  void _sendVersion({required bool ask, String? to}) => _sendSealed(
    _Kind.version,
    Uint8List.fromList([ask ? 1 : 0, ..._file.version]),
    to: to,
  );

  void _cursorMayHaveMoved() {
    _cursorTimer ??= Timer(_cursorDelay, () {
      _cursorTimer = null;
      final selection = controller.selection;
      final now = (selection, controller.text);
      if (!selection.isValid || _sentCursor == now) return;
      _sentCursor = now;
      _sendSealed(
        _Kind.cursor,
        utf8.encode(jsonEncode([selection.baseOffset, selection.extentOffset])),
      );
    });
  }

  void _sendSealed(_Kind kind, Uint8List payload, {String? to}) {
    if (others.isEmpty && _haveKey.isEmpty) return;
    final messageId = _messageId++;
    _send(() async {
      final keyId = _keyId;
      final key = await _key;
      final header = [_sealed, ...keyId];
      final parts = max(1, (payload.length / _partLength).ceil());
      return [
        for (var part = 0; part < parts; part++)
          await () async {
            final nonce = _randomBytes(_nonceLength);
            final start = part * _partLength;
            final plain = BytesBuilder(copy: false)
              ..addByte(kind.index)
              ..add(
                (ByteData(8)
                      ..setUint32(0, messageId)
                      ..setUint16(4, part)
                      ..setUint16(6, parts))
                    .buffer
                    .asUint8List(),
              )
              ..add(
                Uint8List.sublistView(
                  payload,
                  start,
                  min(payload.length, start + _partLength),
                ),
              );
            final secret = await key.encryptBytes(
              plain.takeBytes(),
              nonce,
              additionalData: _boundTo(header),
            );
            return Uint8List.fromList([...header, ...nonce, ...secret]);
          }(),
      ];
    }, to: to);
  }

  /// A packet can't be used in another room.
  Uint8List _boundTo(List<int> header) =>
      Uint8List.fromList([...header, ...utf8.encode(roomId)]);

  /// Sends one message after the other, as encrypting takes a moment.
  void _send(FutureOr<List<Uint8List>> Function() packets, {String? to}) =>
      _sending = _sending.then((_) async {
        if (_disposed) return;
        try {
          for (final packet in await packets()) {
            await transport.send(packet, to: to);
          }
        } catch (e, s) {
          // The next version that is exchanged makes up for it.
          Logs().w('Unable to send a code packet', e, s);
        }
      });

  Future<void> _receiveSealed(String connection, Uint8List packet) async {
    const headerLength = 1 + _keyIdLength;
    if (packet.length < headerLength + _nonceLength) return;
    final header = Uint8List.sublistView(packet, 0, headerLength);
    final keyId = base64Encode(Uint8List.sublistView(header, 1));
    final sender = _keys[keyId];
    if (sender == null) {
      // Their key got lost or is still on its way.
      if (_mayAsk('key $connection')) _sayHello(to: connection);
      return;
    }
    final plain = await sender.key.decryptBytes(
      Uint8List.sublistView(packet, headerLength + _nonceLength),
      Uint8List.sublistView(packet, headerLength, headerLength + _nonceLength),
      additionalData: _boundTo(header),
    );
    if (_leaving || _disposed || !_keys.containsKey(keyId)) return;
    if (_present[connection] != sender.device) {
      _present[connection] = sender.device;
      notifyListeners();
    }
    final numbers = ByteData.sublistView(plain, 1, 9);
    final part = numbers.getUint16(4);
    final parts = numbers.getUint16(6);
    if (part >= parts || parts > _mostParts) return;
    var payload = Uint8List.sublistView(plain, 9);
    if (parts > 1) {
      final id = '$keyId ${numbers.getUint32(0)}';
      if (_unfinished.length >= _mostUnfinished &&
          !_unfinished.containsKey(id)) {
        _unfinished.remove(_unfinished.keys.first);
      }
      final received = _unfinished[id] ??= List.filled(parts, null);
      if (received.length != parts) return;
      received[part] = payload;
      if (received.contains(null)) return;
      _unfinished.remove(id);
      final whole = BytesBuilder(copy: false);
      received.nonNulls.forEach(whole.add);
      payload = whole.takeBytes();
    }
    _receiveMessage(
      connection,
      sender.device,
      _Kind.values[plain.first],
      payload,
    );
  }

  void _receiveMessage(
    String connection,
    CodeDevice from,
    _Kind kind,
    Uint8List payload,
  ) {
    switch (kind) {
      case _Kind.version:
        final theirs = Uint8List.sublistView(payload, 1);
        if (!const ListEquality<int>().equals(theirs, _file.version)) {
          _sendSealed(_Kind.edits, _file.editsSince(theirs), to: connection);
        }
        if (payload.first == 1) _sendVersion(ask: false, to: connection);
      case _Kind.edits:
        controller.receive(payload);
        if (_file.isMissingEdits && _mayAsk('edits $connection')) {
          _sendVersion(ask: false, to: connection);
        }
      case _Kind.cursor:
        final [base as int, extent as int] =
            jsonDecode(utf8.decode(payload)) as List;
        final person = describe(from.userId);
        controller.moveOther(_cursorId(from), (
          name: person.name,
          color: person.color,
          selection: TextSelection(baseOffset: base, extentOffset: extent),
        ));
      case _Kind.left:
        left(connection);
    }
  }

  /// Not again and again while an answer is on its way.
  bool _mayAsk(String what) {
    final now = DateTime.now();
    final last = _lastAsked[what];
    if (last != null && now.difference(last) < _askAgainDelay) return false;
    _lastAsked[what] = now;
    return true;
  }

  static String _cursorId(CodeDevice device) =>
      '${device.userId} ${device.deviceId}';

  @override
  void dispose() {
    _disposed = true;
    _cursorTimer?.cancel();
    controller.dispose();
    super.dispose();
  }
}

enum _Kind { version, edits, cursor, left }
