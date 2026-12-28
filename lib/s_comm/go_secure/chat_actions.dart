// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/go_secure/phrases.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

String _describe(GoSecureException e) => switch (e.problem) {
  GoSecureProblem.nobodyMentioned =>
    'Say who with, for example: Go secure @alice @bob',
  GoSecureProblem.unknownPerson => '${e.detail} isn\'t in this chat',
  GoSecureProblem.noDevices =>
    '${e.detail} has no device that can receive the key',
  GoSecureProblem.tooLong => 'Too long to send in one Go Secure message',
  GoSecureProblem.keyLost =>
    'Not sent: this device has lost the key. Go insecure first.',
  GoSecureProblem.bubbleEnded =>
    'Not sent: somebody went insecure in the meantime',
  GoSecureProblem.editBurned =>
    'Not changed: the keys of this message are burned',
  GoSecureProblem.notStarted => 'Not sent: couldn\'t go secure',
  GoSecureProblem.notEnded => 'Couldn\'t go insecure, the bubble is still on',
};

/// What went wrong, for places that show it themselves.
String describeGoSecureProblem(GoSecureException e) => _describe(e);

/// Asks before sending if somebody ended the bubble while this was being
/// written, as it may have been meant for the bubble only. Also in a secure
/// thread that this device has no key for.
Future<bool> confirmOutsideBubble(
  BuildContext context,
  Room room, {
  String? thread,
}) async {
  final goSecure = GoSecure.of(room.client);
  final ended = goSecure.endedByOther(room.id, thread);
  if (!ended && !goSecure.asksFirst(room.id, thread)) return true;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.lock_open_outlined),
      title: Text(ended ? 'No longer secure' : 'Not secure'),
      content: Text(
        ended
            ? 'Somebody went insecure in the meantime. Everyone in this chat '
                  'will be able to read your message.'
            : 'This device has no key for this thread. Everyone in this chat '
                  'will be able to read your message.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Send anyway'),
        ),
      ],
    ).withLatinLetters(),
  );
  if (confirmed != true) return false;
  if (thread != null) await goSecure.acknowledgeEnd(room.id, thread);
  return true;
}

/// Before somebody picks something to send: whether anything can be sent. Asks
/// if the bubble was ended by somebody else, and explains any other problem.
Future<bool> goSecureReady(
  BuildContext context,
  Room room, {
  String? thread,
}) async {
  if (!await confirmOutsideBubble(context, room, thread: thread) ||
      !context.mounted) {
    return false;
  }
  var ready = false;
  await sendOrExplain(context, () async {
    await GoSecure.of(room.client).readersIn(room.id, thread);
    ready = true;
  });
  return ready;
}

/// Runs [send], and if Go Secure refused, says why and calls [onRefused],
/// for example to put the text back in the composer.
Future<void> sendOrExplain(
  BuildContext context,
  Future<void> Function() send, {
  VoidCallback? onRefused,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  try {
    await send();
  } on GoSecureException catch (e) {
    onRefused?.call();
    if (!navigator.mounted) return;
    // Not a snack bar: whoever types on without noticing it would send their
    // secret unsealed.
    await showDialog<void>(
      context: navigator.context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.lock_open_outlined),
        title: const Text('Go Secure'),
        content: Text(_describe(e)),
        actions: [
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      ).withLatinLetters(),
    );
  }
}

Future<void> goInsecure(BuildContext context, Room room, {EventId? thread}) =>
    sendOrExplain(
      context,
      () => GoSecure.of(
        room.client,
      ).sendText(room, GoSecurePhrases.end, threadRootEventId: thread),
    );

/// What goes in the composer to edit [event]: the text for a message this
/// device can open, otherwise [fallback].
String goSecureEditText(Event event, String fallback) =>
    GoSecure.isSignal(event)
    ? GoSecure.of(event.room.client).open(event)?.text ?? fallback
    : fallback;

/// Whether what's in the composer may be meant for a bubble only, so it
/// mustn't leave this device in the clear: see [GoSecure.keepsDraft]. The text
/// of a sealed message being edited never may.
bool goSecureKeepsDraft(
  Room room, {
  String? thread,
  Event? editEvent,
  Timeline? timeline,
}) =>
    GoSecure.of(room.client).keepsDraft(room.id, thread) ||
    (editEvent != null &&
        GoSecure.isSignal(goSecureEditedFrom(editEvent, timeline)));

/// The message whose content an edit of [event] starts from.
Event goSecureEditedFrom(Event event, Timeline? timeline) {
  final shown = timeline == null ? event : event.getDisplayEvent(timeline);
  return GoSecure.isSignal(event) ? event : shown;
}

/// Sends a reply typed into a notification for [eventId], into the secure
/// thread that one is in. If it can't go out sealed, or nobody has confirmed
/// that it may be readable, it waits in the composer as a draft.
Future<void> goSecureReply(Room room, String text, {String? eventId}) async {
  final goSecure = GoSecure.of(room.client);
  EventId? thread;
  try {
    await goSecure.reload();
    thread = await _secureThreadOf(room, eventId);
    if (goSecure.asksFirst(room.id, thread)) {
      throw const GoSecureException(GoSecureProblem.bubbleEnded);
    }
    await goSecure.sendText(
      room,
      text,
      parseCommands: false,
      threadRootEventId: thread,
      displayPendingEvent: false,
    );
  } on GoSecureException catch (e) {
    Logs().w('[Go Secure] Kept a reply as a draft', e);
    await goSecureKeepAsDraft(room, text, thread: thread);
  }
}

/// The secure thread that a notification was about. Fails if that's unknown
/// while the room has any, as the reply may then be a secret.
Future<EventId?> _secureThreadOf(Room room, String? eventId) async {
  final goSecure = GoSecure.of(room.client);
  final event = eventId == null
      ? null
      : await room
            .getEventById(EventId(eventId))
            .timeout(const Duration(seconds: 20))
            .then<Event?>((event) => event, onError: (_) => null);
  if (event == null) {
    if (!goSecure.hasThreads(room.id)) return null;
    throw const GoSecureException(GoSecureProblem.bubbleEnded);
  }
  if (GoSecure.startsThread(event)) {
    goSecure.learn(event);
    return event.eventId;
  }
  final root = event.relationshipEventId;
  if (event.relationshipType != RelationshipTypes.thread || root == null) {
    return null;
  }
  // A sealed message can only be answered where it is.
  return goSecure.isSecureThread(room.id, root) || GoSecure.isSignal(event)
      ? EventId(root)
      : null;
}

/// Where the composer's text waits: one place for the chat, and one for each
/// secure thread, so that closing it can't leave a secret in the open.
String goSecureDraftKey(Room room, String? thread) =>
    thread != null && GoSecure.of(room.client).isSecureThread(room.id, thread)
    ? 'draft_${room.id} $thread'
    : 'draft_${room.id}';

/// Puts [text], which couldn't be sent, in the composer for the next time the
/// chat or [thread] is opened, after what is already waiting there.
Future<void> goSecureKeepAsDraft(
  Room room,
  String text, {
  String? thread,
}) async {
  final store = AppSettings.store;
  final key = goSecureDraftKey(room, thread);
  final draft = store.getString(key);
  await store.setString(
    key,
    draft == null || draft.isEmpty ? text : '$draft\n$text',
  );
}
