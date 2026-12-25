// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/go_secure/cipher.dart';
import 'package:fluffychat/s_comm/go_secure/phrases.dart';
import 'package:fluffychat/s_comm/go_secure/session.dart';
import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
// The SDK's own Markdown, as used for every other message, isn't exported.
// ignore: implementation_imports
import 'package:matrix/src/utils/markdown.dart';
import 'package:synchronized/synchronized.dart';

/// In message content: which session a signal belongs to, or that a message
/// starts or ends one.
const goSecureContentKey = 'top.ws42.scomm.go_secure';

/// Sent from device to device, always Olm-encrypted.
const _keyEventType = 'top.ws42.scomm.go_secure.key';
const _joinedEventType = 'top.ws42.scomm.go_secure.joined';
const _endEventType = 'top.ws42.scomm.go_secure.end';

/// Why a message wasn't sent. Nothing leaves the device in the clear when
/// one of these is thrown.
enum GoSecureProblem {
  /// "Go secure" without saying with whom, in a group.
  nobodyMentioned,

  /// A mention that is nobody in the room.
  unknownPerson,

  /// Somebody mentioned has no device that can receive a key.
  noDevices,
  tooLong,

  /// The bubble is on, but this device has lost its key.
  keyLost,

  /// "Go insecure" didn't reach the server, so the bubble is still on.
  notEnded,

  /// Somebody else ended the bubble, and nobody has confirmed since that
  /// what they write may be read by everyone.
  bubbleEnded,

  /// The edited message is sealed, and its key is burned. Sending the edit in
  /// the clear, or to another bubble, would give away what it said.
  editBurned,
}

class GoSecureException implements Exception {
  final GoSecureProblem problem;
  final String? detail;

  const GoSecureException(this.problem, [this.detail]);

  @override
  String toString() => 'GoSecureException: ${problem.name} $detail';
}

/// Go Secure for one account: hands out keys, keeps them, seals and opens
/// messages, and burns the keys when a bubble ends.
///
/// The keys are stored in the same encrypted database as the account's
/// Matrix keys. Which rooms have a bubble on is also noted outside of it, so
/// that losing a key blocks sending instead of quietly sending in the clear.
class GoSecure {
  static final Expando<GoSecure> _instances = Expando();

  final Client _client;
  final _lock = Lock();
  List<GoSecureSession> _sessions = [];
  Set<String> _roomsOn = {};
  Set<String> _endedByOthers = {};

  /// Bubbles this device is ending right now, whose end comes back from the
  /// server.
  final _ending = <String>{};

  /// When bubbles were announced whose key hasn't arrived yet.
  final _announced = <(String, String), DateTime>{};

  /// Goes up whenever a bubble starts, ends or changes.
  final ValueNotifier<int> changes = ValueNotifier(0);

  GoSecure._(this._client) {
    reload().catchError(_logError);
    // To-device messages are handed over once and not kept by the SDK, so
    // this listens for as long as the client exists.
    _client.onToDeviceEvent.stream.listen(
      (event) => _onToDevice(event).catchError(_logError),
    );
    _client.onTimelineEvent.stream.listen(
      (event) => _onTimeline(event).catchError(_logError),
    );
    _client.onDecryptedTimelineEvent.stream.listen(
      (event) => _onTimeline(event).catchError(_logError),
    );
    _client.onLoginStateChanged.stream.listen(
      (state) => (state == LoginState.loggedOut ? _forget() : reload())
          .catchError(_logError),
    );
  }

  static GoSecure of(Client client) =>
      _instances[client] ??= GoSecure._(client);

  static void _logError(Object e, StackTrace s) =>
      Logs().e('[Go Secure] Failed', e, s);

  // Reading

  /// The bubble that what is typed in the room goes into.
  GoSecureSession? activeIn(String roomId) =>
      _sessions.where((s) => s.roomId == roomId && s.active).firstOrNull;

  /// A bubble somebody else started that includes this account, but would
  /// let more people read along than the current one.
  GoSecureSession? offeredIn(String roomId) {
    final current = activeIn(roomId);
    return _sessions
        .where(
          (s) =>
              s.roomId == roomId &&
              !s.active &&
              (current == null || s.started.isAfter(current.started)),
        )
        .lastOrNull;
  }

  /// Whether the bubble is on but the key is gone from this device.
  bool keyLostIn(String roomId) =>
      _roomsOn.contains(roomId) && activeIn(roomId) == null;

  /// Whether the bubble was ended by somebody else, or from another device,
  /// so what's in the composer may have been meant for the bubble only.
  /// Nothing is sent until [acknowledgeEnd] or a new bubble.
  bool endedByOther(String roomId) => _endedByOthers.contains(roomId);

  /// Whether what is being written in the room may be meant for a bubble only:
  /// one is on, with or without its key, or was ended by somebody else and
  /// that hasn't been confirmed. Until it's sent, such text mustn't leave the
  /// device in any other way either, such as for a translation.
  bool keepsDraft(String roomId) =>
      _roomsOn.contains(roomId) ||
      activeIn(roomId) != null ||
      endedByOther(roomId);

  Future<void> acknowledgeEnd(String roomId) =>
      _change(() => _endedByOthers.remove(roomId));

  static bool isSignal(Event event) =>
      !event.redacted &&
      event.type == EventTypes.Message &&
      event.content
              .tryGetMap<String, Object?>(goSecureContentKey)
              ?.tryGet<String>('signal') !=
          null &&
      GoSecureSignal.tryParse(event.body) != null;

  /// Whether this device has the key for [event], without trying it.
  bool canOpen(Event event) => _sessionOf(event) != null;

  static String? _signalOf(Event event) => event.content
      .tryGetMap<String, Object?>(goSecureContentKey)
      ?.tryGet<String>('signal');

  GoSecureSession? _sessionOf(Event event) {
    final id = _signalOf(event);
    return _sessions
        .where((s) => s.id == id && s.roomId == event.room.id)
        .firstOrNull;
  }

  GoSecureText? open(Event event) {
    final session = _sessionOf(event);
    if (session == null) return null;
    return GoSecureCipher.open(
      event.body,
      key: session.key,
      context: session.contextFor(event.senderId),
    );
  }

  // Sending

  /// Sends what somebody typed, and is the only way typed text may leave
  /// s-comm: in the clear without a bubble, sealed with one, and starting or
  /// ending one if that's what it says.
  ///
  /// An edit also needs [editedFrom], the message with the content that was
  /// edited. If that's sealed, the edit is sealed with the same key.
  ///
  /// [linkPreviews] only go along in the clear.
  Future<String?> sendText(
    Room room,
    String text, {
    Event? inReplyTo,
    EventId? editEventId,
    Event? editedFrom,
    bool parseCommands = true,
    EventId? threadRootEventId,
    EventId? threadLastEventId,
    bool displayPendingEvent = true,
    List<Map<String, Object?>> linkPreviews = const [],
  }) async {
    if (editEventId != null && editedFrom == null) {
      throw ArgumentError.notNull('editedFrom');
    }
    // Another isolate (a reply from a notification) may have changed them.
    await reload();

    if (editEventId == null) {
      if (GoSecurePhrases.isEnd(text) && _roomsOn.contains(room.id)) {
        return _end(room, text, threadRootEventId: threadRootEventId);
      }
      final mentions = GoSecurePhrases.parseStart(text);
      if (mentions != null) {
        return _start(
          room,
          text,
          mentions,
          threadRootEventId: threadRootEventId,
        );
      }
    }

    final GoSecureSession? session;
    if (editedFrom != null && _signalOf(editedFrom) != null) {
      session = _sessionOf(editedFrom);
      if (session == null) {
        throw const GoSecureException(GoSecureProblem.editBurned);
      }
    } else {
      session = _sessionForText(room.id);
    }
    if (session == null && linkPreviews.isNotEmpty) {
      return SCommLinkPreviews.sendText(
        room,
        text,
        previews: linkPreviews,
        inReplyTo: inReplyTo,
        threadRootEventId: threadRootEventId,
        threadLastEventId: threadLastEventId,
      );
    }
    if (session == null) {
      return room.sendTextEvent(
        text,
        inReplyTo: inReplyTo,
        editEventId: editEventId,
        parseCommands: parseCommands,
        threadRootEventId: threadRootEventId,
        threadLastEventId: threadLastEventId,
        displayPendingEvent: displayPendingEvent,
      );
    }

    var emote = false;
    if (parseCommands) {
      final command = RegExp(r'^/(\w+)(?:\s+|$)').firstMatch(text);
      final name = command?[1]!.toLowerCase();
      if (const {'me', 'send', 'plain', 'html'}.contains(name)) {
        // These send what follows them.
        emote = name == 'me';
        text = text.substring(command!.end);
        if (text.isEmpty) return null;
      } else if (_client.commands.containsKey(name)) {
        // The rest act on the room, or send something without own words.
        return room.sendTextEvent(
          text,
          inReplyTo: inReplyTo,
          editEventId: editEventId,
          threadRootEventId: threadRootEventId,
          threadLastEventId: threadLastEventId,
        );
      }
    }
    return room.sendEvent(
      sealContent(session, room, text, emote: emote, inReplyTo: inReplyTo),
      inReplyTo: inReplyTo,
      editEventId: editEventId,
      threadRootEventId: threadRootEventId,
      threadLastEventId: threadLastEventId,
      displayPendingEvent: displayPendingEvent,
    );
  }

  /// Who will be able to read what is sent to the room now, or null if that's
  /// everybody in it. Fails if nothing can be sent.
  Future<Set<String>?> readersIn(String roomId) async {
    await reload();
    return _sessionForText(roomId)?.members;
  }

  /// The content of a message with [text] for the bubble in the room, for
  /// whatever can't go through [sendText]. Null if there's none, and it may
  /// go out in the clear.
  ///
  /// With [onlyFor], it fails rather than letting anybody else read it. With
  /// [mentions] off, nobody named in [text] is notified.
  Future<Map<String, dynamic>?> seal(
    Room room,
    String text, {
    bool emote = false,
    Event? inReplyTo,
    bool mentions = true,
    Set<String>? onlyFor,
  }) async {
    await reload();
    final session = _sessionForText(room.id);
    if (onlyFor != null &&
        (session == null || !onlyFor.containsAll(session.members))) {
      throw const GoSecureException(GoSecureProblem.bubbleEnded);
    }
    if (session == null) return null;
    return sealContent(
      session,
      room,
      text,
      emote: emote,
      inReplyTo: inReplyTo,
      mentions: mentions,
    );
  }

  /// The bubble that new text goes into, or null if it may go out in the
  /// clear.
  GoSecureSession? _sessionForText(String roomId) {
    if (keyLostIn(roomId)) {
      throw const GoSecureException(GoSecureProblem.keyLost);
    }
    final session = activeIn(roomId);
    if (session == null && endedByOther(roomId)) {
      throw const GoSecureException(GoSecureProblem.bubbleEnded);
    }
    return session;
  }

  /// Sends a forwarded message. Text is sealed if there's a bubble; files
  /// aren't, as everywhere in Go Secure.
  Future<String?> sendForwarded(Room room, Map<String, dynamic> content) async {
    final isText = const {
      MessageTypes.Text,
      MessageTypes.Notice,
      MessageTypes.Emote,
    }.contains(content['msgtype']);
    if (isText) {
      await reload();
      final session = _sessionForText(room.id);
      if (session != null) {
        return room.sendEvent(
          sealContent(
            session,
            room,
            content.tryGet<String>('body') ?? '',
            emote: content['msgtype'] == MessageTypes.Emote,
          ),
        );
      }
    }
    return room.sendEvent(content);
  }

  @visibleForTesting
  Map<String, dynamic> sealContent(
    GoSecureSession session,
    Room room,
    String text, {
    bool emote = false,
    Event? inReplyTo,
    bool mentions = true,
  }) {
    if (!GoSecureCipher.fits(text)) {
      throw const GoSecureException(GoSecureProblem.tooLong);
    }
    final signal = GoSecureCipher.seal(
      text,
      key: session.key,
      keyGroup: session.keyGroup,
      context: session.contextFor(_client.userID!),
      emote: emote,
    );
    // Who gets notified has to stay readable for the server, or nobody would
    // be. This is what the SDK does for text in the clear.
    final mentioned = {
      if (mentions)
        for (final match in GoSecurePhrases.mentionsIn(text))
          ?_resolve(room, match),
      ?inReplyTo?.senderId,
    }..remove(_client.userID);
    final mentionsRoom = mentions && RegExp(r'@room\b').hasMatch(text);
    return {
      'msgtype': MessageTypes.Text,
      // For everybody else: groups of five wrap well anywhere, and clients
      // that show HTML line them up.
      'body': signal,
      // Left out of long ones, to stay within the size of an event.
      if (signal.length < 4000) ...{
        'format': 'org.matrix.custom.html',
        'formatted_body': signal
            .split('\n')
            .map((line) => '<code>$line</code>')
            .join('<br>'),
      },
      if (mentioned.isNotEmpty || mentionsRoom)
        'm.mentions': {
          if (mentionsRoom) 'room': true,
          if (mentioned.isNotEmpty) 'user_ids': mentioned.toList(),
        },
      goSecureContentKey: {'signal': session.id},
    };
  }

  String? _resolve(Room room, String mention) => mention.isValidMatrixIdStrict()
      ? mention
      : room.getMention(mention) ??
            // Typed by hand: the part of the ID before the server.
            room
                .getParticipants()
                .where(
                  (u) =>
                      u.id.localpart.toLowerCase() ==
                      mention.substring(1).toLowerCase(),
                )
                .map((u) => u.id.toString())
                .singleOrNull;

  // Starting

  Future<String?> _start(
    Room room,
    String text,
    List<String> mentions, {
    EventId? threadRootEventId,
  }) async {
    final self = _client.userID!.toString();
    await room.requestParticipants();
    final inRoom = room.getParticipants([Membership.join]).map((u) => u.id);
    final others = <String>{};
    if (mentions.isEmpty) {
      final partner = room.directChatMatrixID;
      if (partner == null) {
        throw const GoSecureException(GoSecureProblem.nobodyMentioned);
      }
      others.add(partner);
    }
    for (final mention in mentions) {
      final userId = _resolve(room, mention);
      if (userId == null || !inRoom.contains(userId)) {
        throw GoSecureException(GoSecureProblem.unknownPerson, mention);
      }
      others.add(userId);
    }
    others.remove(self);
    if (others.isEmpty) {
      throw const GoSecureException(GoSecureProblem.nobodyMentioned);
    }

    // In rooms without encryption the SDK doesn't follow people's devices.
    await _client.updateUserDeviceKeys(additionalUsers: others);
    for (final userId in others) {
      if (_devicesOf({userId}).isEmpty) {
        throw GoSecureException(
          GoSecureProblem.noDevices,
          room
              .unsafeGetUserFromMemoryOrFallback(UserId(userId))
              .calcDisplayname(),
        );
      }
    }

    final session = GoSecureSession(
      id: _hex(GoSecureCipher.randomBytes(16)),
      roomId: room.id,
      key: GoSecureCipher.randomBytes(GoSecureCipher.keyLength),
      members: {self, ...others},
      startedBy: self,
      created: DateTime.now(),
      joined: {self},
      active: true,
    );
    // Keys first: once everyone sees the announcement, they can take part.
    await _sendToMembers(session, _keyEventType, session.toKeyContent());
    await _change(() => _activate(session));

    final content = _announcement(room, text, {'start': session.id});
    return room.sendEvent(content, threadRootEventId: threadRootEventId);
  }

  /// Takes part in a bubble from [offeredIn].
  Future<void> accept(GoSecureSession session) =>
      _change(() => _activate(session.copyWith(active: true)));

  void _activate(GoSecureSession session) {
    // Older bubbles in the room keep their keys until one of their members
    // says "Go insecure", so their messages stay readable.
    _sessions = [
      for (final s in _sessions)
        if (s.id != session.id)
          s.roomId == session.roomId ? s.copyWith(active: false) : s,
      session,
    ];
    _roomsOn.add(session.roomId);
    _endedByOthers.remove(session.roomId);
  }

  // Ending

  Future<String?> _end(
    Room room,
    String text, {
    EventId? threadRootEventId,
  }) async {
    final session = activeIn(room.id);
    if (session == null) {
      // The key is lost: this device can only stop waiting for it.
      final eventId = await room.sendEvent(
        _announcement(room, text, {'end': ''}),
        threadRootEventId: threadRootEventId,
      );
      await _change(() => _roomsOn.remove(room.id));
      return eventId;
    }
    // Without the message, others would go on in a bubble that this device
    // has left.
    _ending.add(session.id);
    final String? eventId;
    try {
      eventId = await room.sendEvent(
        _announcement(room, text, {'end': session.id}),
        threadRootEventId: threadRootEventId,
      );
    } catch (e, s) {
      Logs().w('[Go Secure] Unable to end the bubble', e, s);
      _ending.remove(session.id);
      throw const GoSecureException(GoSecureProblem.notEnded);
    }
    if (eventId == null) {
      _ending.remove(session.id);
      throw const GoSecureException(GoSecureProblem.notEnded);
    }
    try {
      // For devices that miss the message in the room, for example because
      // they were offline for long.
      await _sendToMembers(session, _endEventType, {
        'room_id': room.id,
        'session_id': session.id,
      });
    } catch (e, s) {
      Logs().w('[Go Secure] Unable to send the end to devices', e, s);
    }
    await _burn(room.id, by: _client.userID!, sessionId: session.id);
    _ending.remove(session.id);
    return eventId;
  }

  /// Deletes the keys of [sessionId] and of every older bubble in the room
  /// that [by] is in. Only members can end a bubble.
  Future<void> _burn(
    String roomId, {
    required String by,
    String? sessionId,
    DateTime? at,
  }) async {
    final named = _sessions
        .where(
          (s) =>
              s.id == sessionId && s.roomId == roomId && s.members.contains(by),
        )
        .firstOrNull;
    final until = named?.started ?? at;
    if (until == null) return;
    bool ends(GoSecureSession s) =>
        s.roomId == roomId &&
        s.members.contains(by) &&
        !s.started.isAfter(until);
    if (!_sessions.any(ends)) return;
    await _change(() {
      final wasActive = _sessions.any((s) => ends(s) && s.active);
      for (final s in _sessions.where(ends)) {
        s.key.fillRange(0, s.key.length, 0);
      }
      _sessions = _sessions.where((s) => !ends(s)).toList();
      if (wasActive) {
        _roomsOn.remove(roomId);
        if (!_ending.contains(sessionId)) _endedByOthers.add(roomId);
      }
    });
  }

  // Receiving

  Future<void> _onToDevice(ToDeviceEvent event) async {
    if (!const {
      _keyEventType,
      _joinedEventType,
      _endEventType,
    }.contains(event.type)) {
      return;
    }
    if (!await _isFromKnownDevice(event)) {
      Logs().w('[Go Secure] Ignoring ${event.type} from ${event.sender}');
      return;
    }
    final sender = event.sender.toString();
    switch (event.type) {
      case _keyEventType:
        await _onKey(sender, event.content);
      case _joinedEventType:
        final id = event.content.tryGet<String>('session_id');
        await _change(() {
          _sessions = [
            for (final s in _sessions)
              s.id == id && s.members.contains(sender)
                  ? s.copyWith(joined: {...s.joined, sender})
                  : s,
          ];
        });
      case _endEventType:
        await reload();
        await _burn(
          event.content.tryGet<String>('room_id') ?? '',
          by: sender,
          sessionId: event.content.tryGet<String>('session_id'),
        );
    }
  }

  /// The SDK also hands over to-device messages that weren't encrypted, or
  /// that come from a device it can't match to the sender. A homeserver
  /// could have made those up.
  Future<bool> _isFromKnownDevice(ToDeviceEvent event) async {
    final senderKey = event.encryptedContent?.tryGet<String>('sender_key');
    if (senderKey == null) return false;
    bool known() => _devicesOf({
      event.sender,
    }, all: true).any((d) => d.curve25519Key == senderKey);
    if (known()) return true;
    await _client.updateUserDeviceKeys(additionalUsers: {event.sender});
    return known();
  }

  Future<void> _onKey(String sender, Map<String, Object?> content) async {
    final self = _client.userID!.toString();
    final session = GoSecureSession.tryFromKeyContent(
      content,
      startedBy: sender,
    );
    if (session == null || !session.members.contains(self)) return;
    final room = _client.getRoomById(RoomId(session.roomId));
    if (room == null || room.membership != Membership.join) return;
    final starter = await room.requestUser(
      UserId(sender),
      ignoreErrors: true,
      requestProfile: false,
    );
    if (starter?.membership != Membership.join) return;

    var added = false;
    await _change(() {
      if (_sessions.any((s) => s.id == session.id)) return;
      added = true;
      final received = session.copyWith(
        joined: {sender, self},
        announced: _announced.remove((sender, session.id)),
      );
      final current = activeIn(session.roomId);
      // Never let new people read along without asking.
      if (sender == self ||
          current == null ||
          current.members.containsAll(session.members)) {
        _activate(received.copyWith(active: true));
      } else {
        _sessions = [..._sessions, received];
      }
    });
    if (added) {
      await _sendToMembers(session, _joinedEventType, {
        'session_id': session.id,
      });
    }
  }

  /// Notes the server's time of a bubble's announcement.
  Future<void> _onAnnounced(Event event, String id) => _change(() {
    final sender = event.senderId.toString();
    if (!_sessions.any((s) => s.id == id)) {
      _announced[(sender, id)] = event.originServerTs;
    }
    _sessions = [
      for (final s in _sessions)
        s.id == id && s.startedBy == sender && s.announced == null
            ? s.copyWith(announced: event.originServerTs)
            : s,
    ];
  });

  /// Ends the bubble when a member says so, also from another client.
  Future<void> _onTimeline(Event event) async {
    if (event.type != EventTypes.Message ||
        event.redacted ||
        !event.status.isSynced) {
      return;
    }
    final info = event.content.tryGetMap<String, Object?>(goSecureContentKey);
    final started = info?.tryGet<String>('start');
    if (started != null) return _onAnnounced(event, started);
    final named = info?.tryGet<String>('end');
    if (named == null && !GoSecurePhrases.isEnd(event.body)) return;
    await reload();
    if ((named == null || named.isEmpty) &&
        _sessions.any(
          (s) => s.roomId == event.room.id && s.announced == null,
        )) {
      // This may be older than a bubble whose announcement comes later in the
      // same sync, and only the server's clock can tell. Without one, the
      // bubble ends if its starter's clock says so.
      await _client.onSyncStatus.stream
          .firstWhere((s) => s.status == SyncStatus.finished)
          .timeout(
            const Duration(seconds: 5),
            onTimeout: () => const SyncStatusUpdate(SyncStatus.finished),
          );
      await reload();
    }
    await _burn(
      event.room.id,
      by: event.senderId,
      sessionId: named,
      // An end that names a bubble ends that one only, so its echo can't end
      // the next one. Typed elsewhere, or without the key, it has no name.
      at: named == null || named.isEmpty ? event.originServerTs : null,
    );
  }

  // Helpers

  Map<String, dynamic> _announcement(
    Room room,
    String text,
    Map<String, String> info,
  ) {
    final mentioned = {
      for (final match in GoSecurePhrases.mentionsIn(text))
        ?_resolve(room, match),
    }..remove(_client.userID);
    return {
      'msgtype': MessageTypes.Text,
      'body': text.trim(),
      'format': 'org.matrix.custom.html',
      'formatted_body': markdown(text.trim(), getMention: room.getMention),
      if (mentioned.isNotEmpty) 'm.mentions': {'user_ids': mentioned.toList()},
      goSecureContentKey: info,
    };
  }

  List<DeviceKeys> _devicesOf(Set<String> userIds, {bool all = false}) => [
    for (final userId in userIds)
      for (final device
          in _client.userDeviceKeys[UserId(userId)]?.deviceKeys.values ??
              const <DeviceKeys>[])
        if (all ? !device.blocked : device.encryptToDevice) device,
  ];

  Future<void> _sendToMembers(
    GoSecureSession session,
    String type,
    Map<String, Object?> content,
  ) => _client.sendToDeviceEncryptedChunked(
    _devicesOf(session.members),
    type,
    content,
  );

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  // Storage

  String get _roomsOnKey =>
      'top.ws42.scomm.go_secure.rooms.${_client.clientName}';

  String get _endedKey =>
      'top.ws42.scomm.go_secure.ended.${_client.clientName}';

  Future<void> _saveRooms() async {
    final prefs = AppSettings.store;
    await prefs.setStringList(_roomsOnKey, _roomsOn.toList());
    await prefs.setStringList(_endedKey, _endedByOthers.toList());
  }

  Future<void> reload() => _lock.synchronized(_load);

  /// The SDK has just deleted the account's database, keys included.
  Future<void> _forget() async {
    await _lock.synchronized(() async {
      _sessions = [];
      _roomsOn = {};
      _loaded = false;
      _endedByOthers = {};
      await AppSettings.store.remove(_roomsOnKey);
      await AppSettings.store.remove(_endedKey);
    });
    changes.value++;
  }

  bool _loaded = false;
  String? _lastJson;

  Future<void> _load() async {
    if (!_client.isLogged()) {
      _sessions = [];
      _loaded = false;
      return;
    }
    final stored = await _client.database.getSSSSCache(goSecureContentKey);
    final json = stored?.content;
    final sessions = json == null || json.isEmpty
        ? const <Object?>[]
        : jsonDecode(json) as List;
    _sessions = [
      for (final s in sessions)
        ?GoSecureSession.tryFromJson((s as Map).cast<String, Object?>()),
    ];
    if (_loaded && json == _lastJson) return;
    // At startup, or after another isolate has changed something. Only then,
    // as this reloads every setting and could undo one that's being saved.
    final prefs = AppSettings.store;
    await prefs.reload();
    _roomsOn = prefs.getStringList(_roomsOnKey)?.toSet() ?? {};
    _endedByOthers = prefs.getStringList(_endedKey)?.toSet() ?? {};
    _lastJson = json;
    _loaded = true;
    changes.value++;
  }

  Future<void> _change(void Function() change) async {
    await _lock.synchronized(() async {
      // Without the database there would be nothing to add the change to,
      // and saving would delete the keys it has.
      if (!_client.isLogged()) throw StateError('Not signed in');
      await _load();
      change();
      // The rooms first: other isolates look at them when they see that the
      // sessions have changed.
      await _saveRooms();
      final json = jsonEncode([for (final s in _sessions) s.toJson()]);
      await _client.database.storeSSSSCache(
        goSecureContentKey,
        goSecureContentKey,
        '',
        json,
      );
      _lastJson = json;
    });
    changes.value++;
  }
}
