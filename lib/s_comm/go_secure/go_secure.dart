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
import 'package:fluffychat/s_comm/message_effects.dart';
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

/// Which thread a bubble is for. The announcement says so too, but a server
/// could make that up in rooms without encryption.
const _threadEventType = 'top.ws42.scomm.go_secure.thread';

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

  /// The announcement, whose thread the bubble is for, didn't get sent.
  notStarted,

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
/// "Go secure" starts a thread, and only that is secure. In a thread it starts
/// another one off that. Matrix has no threads in threads, so the new one's
/// root is a message in the main timeline that names its [parentOf], and
/// s-comm shows it in that thread instead ([hiddenRoot]).
///
/// The keys are stored in the same encrypted database as the account's
/// Matrix keys. Which threads have a bubble on is also noted outside of it, so
/// that losing a key blocks sending instead of quietly sending in the clear.
class GoSecure {
  static final Expando<GoSecure> _instances = Expando();

  final Client _client;
  final _lock = Lock();
  List<GoSecureSession> _sessions = [];
  Set<String> _on = {};
  Set<String> _endedByOthers = {};

  /// Bubbles this device is ending right now, whose end comes back from the
  /// server.
  final _ending = <String>{};

  /// When bubbles were announced whose key hasn't arrived yet.
  final _announced = <(String, String), (DateTime, String)>{};

  /// Roots of secure threads seen since the app started, whether or not this
  /// device has their key, with the thread each was started in.
  final _roots = <String, String?>{};

  /// Threads without a key here that somebody wants to write in anyway.
  final _acknowledged = <String>{};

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

  /// The bubble that what is typed in [thread] goes into.
  GoSecureSession? activeIn(String roomId, String? thread) => thread == null
      ? null
      : _sessions
            .where((s) => s.roomId == roomId && s.thread == thread)
            .firstOrNull;

  /// The newest secure thread in the room that hasn't been open here yet.
  GoSecureSession? unopenedIn(String roomId) => _sessions
      .where((s) => s.roomId == roomId && s.thread != null && !s.opened)
      .lastOrNull;

  Future<void> markOpened(String roomId, String thread) async {
    final session = activeIn(roomId, thread);
    if (session == null || session.opened) return;
    await _change(() {
      _sessions = [
        for (final s in _sessions)
          // The ones around it are where closing this leads.
          s.id == session.id ||
                  s.roomId == roomId && _isInside(session, s.thread)
              ? s.copyWith(opened: true)
              : s,
      ];
    });
  }

  /// The thread that the one off [root] was started in.
  String? parentOf(String root) =>
      _roots[root] ??
      _sessions.where((s) => s.thread == root).firstOrNull?.parent;

  static Map<String, Object?>? _infoOf(Event event) =>
      event.type == EventTypes.Message
      ? event.content.tryGetMap<String, Object?>(goSecureContentKey)
      : null;

  /// Whether [event] starts a secure thread.
  static bool startsThread(Event event) {
    final info = _infoOf(event);
    return info?.tryGet<String>('start') != null &&
        info!['thread'] == true &&
        event.relationshipType == null;
  }

  /// The thread that [event], the root of a secure one, is shown in instead of
  /// the main timeline. Null for everything else.
  static String? hiddenRoot(Event event) {
    final parent = _infoOf(event)?.tryGet<String>('parent');
    return parent != null &&
            parent.startsWith(r'$') &&
            parent != event.eventId &&
            startsThread(event)
        ? parent
        : null;
  }

  /// Notes the root of a secure thread that's on screen. It may have arrived
  /// in a part of the history that no sync handed over.
  void learn(Event event) {
    if (!startsThread(event) || !event.status.isSynced) return;
    _roots[event.eventId] = hiddenRoot(event);
    final id = _infoOf(event)!.tryGet<String>('start')!;
    if (_sessions.any(
      (s) => s.id == id && s.thread == null && s.startedBy == event.senderId,
    )) {
      _onAnnounced(event, id).catchError(_logError);
    }
  }

  /// Whether [thread] was started as a secure one but isn't for this device:
  /// its key is burned, or never came.
  bool noKeyFor(String roomId, String? thread) =>
      thread != null &&
      _roots.containsKey(thread) &&
      activeIn(roomId, thread) == null;

  /// Whether writing in [thread], see [noKeyFor], has to be confirmed first.
  bool asksFirst(String roomId, String? thread) =>
      noKeyFor(roomId, thread) && !_acknowledged.contains(thread);

  /// Whether the room has any secure thread, open to this device or not.
  bool hasThreads(String roomId) =>
      {..._on, ..._endedByOthers}.any((scope) => scope.startsWith('$roomId '));

  /// Whether [thread] is, or was, a secure one. What's written in it is then
  /// kept apart from the draft of the chat.
  bool isSecureThread(String roomId, String thread) =>
      _roots.containsKey(thread) ||
      _on.contains(_scope(roomId, thread)) ||
      _endedByOthers.contains(_scope(roomId, thread)) ||
      activeIn(roomId, thread) != null;

  /// What [_on] and [_endedByOthers] hold.
  static String _scope(String roomId, String thread) => '$roomId $thread';

  /// Whether the bubble is on but the key is gone from this device.
  bool keyLostIn(String roomId, String? thread) =>
      thread != null &&
      _on.contains(_scope(roomId, thread)) &&
      activeIn(roomId, thread) == null;

  /// Whether the bubble was ended by somebody else, or from another device,
  /// so what's in the composer may have been meant for the bubble only.
  /// Nothing is sent until [acknowledgeEnd].
  bool endedByOther(String roomId, String? thread) =>
      thread != null && _endedByOthers.contains(_scope(roomId, thread));

  /// Whether what is being written may be meant for a bubble only: one is on,
  /// with or without its key, or was ended by somebody else and that hasn't
  /// been confirmed. Until it's sent, such text mustn't leave the device in
  /// any other way either, such as for a translation.
  bool keepsDraft(String roomId, String? thread) =>
      activeIn(roomId, thread) != null ||
      keyLostIn(roomId, thread) ||
      endedByOther(roomId, thread) ||
      asksFirst(roomId, thread);

  Future<void> acknowledgeEnd(String roomId, String thread) async {
    _acknowledged.add(thread);
    await _change(() => _endedByOthers.remove(_scope(roomId, thread)));
  }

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
  /// ending one if that's what it says. Starting one returns the root of its
  /// thread.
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
      if (GoSecurePhrases.isEnd(text) &&
          (threadRootEventId == null
              ? _sessions.any((s) => s.roomId == room.id) || hasThreads(room.id)
              : _on.contains(_scope(room.id, threadRootEventId)))) {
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
      session = _sessionForText(room.id, threadRootEventId);
    }
    final effect = parseCommands ? SCommEffect.parse(text, room) : null;
    if (effect != null) {
      // In a bubble it's only the emoji: what it does would be in the clear.
      text = effect.text;
      parseCommands = false;
    }
    final me = parseCommands ? RegExp(r'^/me\s+(?=\S)').firstMatch(text) : null;
    if (session == null &&
        (!parseCommands || me != null || !text.startsWith('/'))) {
      return SCommLinkPreviews.sendText(
        room,
        me == null ? text : text.substring(me.end),
        previews: linkPreviews,
        msgtype: me == null ? MessageTypes.Text : MessageTypes.Emote,
        effect: editEventId == null ? effect?.content ?? const {} : const {},
        inReplyTo: inReplyTo,
        editEventId: editEventId,
        threadRootEventId: threadRootEventId,
        threadLastEventId: threadLastEventId,
        displayPendingEvent: displayPendingEvent,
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

  /// Who will be able to read what is sent now, or null if that's everybody in
  /// the room. Fails if nothing can be sent.
  Future<Set<String>?> readersIn(String roomId, String? thread) async {
    await reload();
    return _sessionForText(roomId, thread)?.members;
  }

  /// The content of a message with [text] for the bubble in [thread], for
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
    required String? thread,
  }) async {
    await reload();
    final session = _sessionForText(room.id, thread);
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
  GoSecureSession? _sessionForText(String roomId, String? thread) {
    if (keyLostIn(roomId, thread)) {
      throw const GoSecureException(GoSecureProblem.keyLost);
    }
    final session = activeIn(roomId, thread);
    if (session == null && endedByOther(roomId, thread)) {
      throw const GoSecureException(GoSecureProblem.bubbleEnded);
    }
    return session;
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
      final around = activeIn(room.id, threadRootEventId);
      final partner = room.directChatMatrixID;
      if (around != null) {
        // In a secure thread: the same people again, if they're still here.
        others.addAll(around.members.where(inRoom.contains));
      } else if (partner != null) {
        others.add(partner);
      } else {
        throw const GoSecureException(GoSecureProblem.nobodyMentioned);
      }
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
      parent: threadRootEventId,
    );
    // Keys first: once everyone sees the announcement, they can take part.
    await _sendToMembers(session, _keyEventType, session.toKeyContent());
    await _change(() => _sessions = [..._sessions, session]);

    EventId? root;
    try {
      // Servers refuse threads off a message that is in a thread itself.
      root = await room.sendEvent(
        _announcement(room, text, {
          'start': session.id,
          'thread': true,
          'parent': ?threadRootEventId,
        }),
        displayPendingEvent: false,
      );
    } catch (e, s) {
      Logs().w('[Go Secure] Unable to announce the bubble', e, s);
    }
    // The bubble stays: if only the answer got lost, it's bound to its thread
    // once the announcement comes back.
    if (root == null) throw const GoSecureException(GoSecureProblem.notStarted);
    final thread = root;
    _roots[thread] = threadRootEventId;
    await _change(() => _bind(session.id, thread));
    try {
      await _sendToMembers(session, _threadEventType, {
        'session_id': session.id,
        'thread_id': thread,
      });
    } catch (e, s) {
      Logs().w('[Go Secure] Unable to send the thread to devices', e, s);
    }
    return root;
  }

  /// Puts a bubble in the thread off [thread], from when on it can be used.
  void _bind(String sessionId, String thread) {
    final before = _sessions.where((s) => s.id == sessionId).firstOrNull;
    if (before == null || before.thread == thread) return;
    final wrong = before.thread;
    if (wrong != null) _on.remove(_scope(before.roomId, wrong));
    _on.add(_scope(before.roomId, thread));
    _sessions = [
      for (final s in _sessions)
        s.id == sessionId ? s.copyWith(thread: thread) : s,
    ];
  }

  // Ending

  /// In a thread, ends its bubble. In the main timeline, ends every bubble in
  /// the room. Either way the ones started inside end too.
  Future<String?> _end(
    Room room,
    String text, {
    EventId? threadRootEventId,
  }) async {
    final self = _client.userID!.toString();
    final named = activeIn(room.id, threadRootEventId);
    final ending = _sessions
        .where(
          (s) => _ends(
            s,
            room.id,
            by: self,
            named: named,
            at: named == null ? DateTime(9999) : null,
            thread: threadRootEventId,
          ),
        )
        .toList();
    // Without one, the key is lost: this device can only stop waiting for it.
    // Without the message, others would go on in a bubble that this device
    // has left.
    final ids = {for (final s in ending) s.id};
    _ending.addAll(ids);
    final EventId? eventId;
    try {
      eventId = await room.sendEvent(
        // Without a name it ends all that began before it.
        _announcement(room, text, {'end': named?.id ?? ''}),
        threadRootEventId: threadRootEventId,
      );
      if (eventId == null) throw StateError('Not sent');
    } catch (e, s) {
      Logs().w('[Go Secure] Unable to end the bubble', e, s);
      _ending.removeAll(ids);
      throw const GoSecureException(GoSecureProblem.notEnded);
    }
    for (final session in ending) {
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
    }
    await _burn((s) => ids.contains(s.id));
    await _change(
      () => threadRootEventId == null
          ? _on.removeWhere((scope) => scope.startsWith('${room.id} '))
          : _on.remove(_scope(room.id, threadRootEventId)),
    );
    _ending.removeAll(ids);
    return eventId;
  }

  /// Whether [s] ends when [by] says so. Only members can end a bubble.
  ///
  /// With [named], that's the one, with those started in its thread. Otherwise
  /// what began before [at]: the bubble of the [thread] it was said in and
  /// those inside, or all of them.
  bool _ends(
    GoSecureSession s,
    String roomId, {
    required String by,
    GoSecureSession? named,
    DateTime? at,
    String? thread,
  }) {
    if (s.roomId != roomId || !s.members.contains(by)) return false;
    if (named != null) return s.id == named.id || _isInside(s, named.thread);
    if (at == null || s.started.isAfter(at)) return false;
    return thread == null || s.thread == thread || _isInside(s, thread);
  }

  /// Whether [s] was started in [thread], or in one off that, and so on.
  bool _isInside(GoSecureSession s, String? thread) {
    if (thread == null) return false;
    final seen = <String>{};
    var parent = s.parent;
    while (parent != null && seen.add(parent)) {
      if (parent == thread) return true;
      parent = parentOf(parent);
    }
    return false;
  }

  /// Deletes the keys of the bubbles that [ends] picks.
  Future<void> _burn(bool Function(GoSecureSession) ends) async {
    if (!_sessions.any(ends)) return;
    await _change(() {
      final burning = _sessions.where(ends).toList();
      _sessions = _sessions.where((s) => !burning.contains(s)).toList();
      for (final s in burning) {
        s.key.fillRange(0, s.key.length, 0);
        final thread = s.thread;
        if (thread == null) continue;
        final scope = _scope(s.roomId, thread);
        _on.remove(scope);
        if (!_ending.contains(s.id)) _endedByOthers.add(scope);
      }
    });
  }

  GoSecureSession? _byId(String roomId, String? id) =>
      _sessions.where((s) => s.id == id && s.roomId == roomId).firstOrNull;

  // Receiving

  Future<void> _onToDevice(ToDeviceEvent event) async {
    if (!const {
      _keyEventType,
      _joinedEventType,
      _endEventType,
      _threadEventType,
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
        final roomId = event.content.tryGet<String>('room_id') ?? '';
        final named = _byId(roomId, event.content.tryGet<String>('session_id'));
        if (named == null || !named.members.contains(sender)) return;
        await _burn((s) => _ends(s, roomId, by: sender, named: named));
      case _threadEventType:
        final id = event.content.tryGet<String>('session_id');
        final thread = event.content.tryGet<String>('thread_id');
        if (id == null || thread == null) return;
        await _change(() {
          if (_sessions.any((s) => s.id == id && s.startedBy == sender)) {
            _bind(id, thread);
          }
        });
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
      final announced = _announced.remove((sender, session.id));
      final received = session.copyWith(
        joined: {sender, self},
        announced: announced?.$1,
      );
      _sessions = [..._sessions, received];
      if (announced != null) _bind(session.id, announced.$2);
    });
    if (added) {
      await _sendToMembers(session, _joinedEventType, {
        'session_id': session.id,
      });
    }
  }

  /// Notes the server's time of a bubble's announcement, and its thread.
  Future<void> _onAnnounced(Event event, String id) => _change(() {
    final sender = event.senderId.toString();
    if (!_sessions.any((s) => s.id == id)) {
      _announced[(sender, id)] = (event.originServerTs, event.eventId);
    }
    _sessions = [
      for (final s in _sessions)
        s.id == id && s.startedBy == sender && s.announced == null
            ? s.copyWith(announced: event.originServerTs)
            : s,
    ];
    if (_sessions.any(
      (s) => s.id == id && s.startedBy == sender && s.thread == null,
    )) {
      _bind(id, event.eventId);
    }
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
    if (started != null) {
      if (!startsThread(event)) return;
      _roots[event.eventId] = hiddenRoot(event);
      return _onAnnounced(event, started);
    }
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
    final roomId = event.room.id;
    // An end that names a bubble ends that one only, so its echo can't end
    // the next one. Typed elsewhere, or without the key, it has no name.
    final unnamed = named == null || named.isEmpty;
    final bubble = unnamed ? null : _byId(roomId, named);
    if (!unnamed &&
        (bubble == null || !bubble.members.contains(event.senderId))) {
      return;
    }
    await _burn(
      (s) => _ends(
        s,
        roomId,
        by: event.senderId,
        named: bubble,
        at: unnamed ? event.originServerTs : null,
        thread: event.relationshipType == RelationshipTypes.thread
            ? event.relationshipEventId
            : null,
      ),
    );
  }

  // Helpers

  Map<String, dynamic> _announcement(
    Room room,
    String text,
    Map<String, Object?> info,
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

  String get _threadsKey =>
      'top.ws42.scomm.go_secure.threads.${_client.clientName}';

  String get _endedKey =>
      'top.ws42.scomm.go_secure.ended_threads.${_client.clientName}';

  Future<void> _saveThreads() async {
    final prefs = AppSettings.store;
    await prefs.setStringList(_threadsKey, _on.toList());
    await prefs.setStringList(_endedKey, _endedByOthers.toList());
  }

  Future<void> reload() => _lock.synchronized(_load);

  /// The SDK has just deleted the account's database, keys included.
  Future<void> _forget() async {
    await _lock.synchronized(() async {
      _sessions = [];
      _on = {};
      _loaded = false;
      _endedByOthers = {};
      _roots.clear();
      _acknowledged.clear();
      await AppSettings.store.remove(_threadsKey);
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
    _on = prefs.getStringList(_threadsKey)?.toSet() ?? {};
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
      // The threads first: other isolates look at them when they see that the
      // sessions have changed.
      await _saveThreads();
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
