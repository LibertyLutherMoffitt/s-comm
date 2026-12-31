// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/image_viewer/image_viewer.dart';
import 'package:fluffychat/s_comm/quick_reactions.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/event_extension.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/filtered_timeline_extension.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

/// The open chat, and the message the keyboard acts on, for s-comm's
/// keyboard shortcuts and vim mode.
abstract class SCommChat {
  static ChatController? _active;

  /// The chat on screen, or null while another page such as its details or
  /// search covers it.
  static ChatController? get active {
    final c = _active;
    if (c == null || !c.mounted) return null;
    return (ModalRoute.of(c.context)?.isCurrent ?? true) ? c : null;
  }

  /// The room that is open, also while its details or search cover the chat.
  static String? get openRoomId {
    final c = _active;
    return c != null && c.mounted ? c.roomId : null;
  }

  /// The message under the keyboard cursor (vim's j/k), if any.
  static String? cursorEventId;

  static void attach(ChatController controller) {
    _active = controller;
    cursorEventId = null;
  }

  static void detach(ChatController controller) {
    if (_active == controller) {
      _active = null;
      cursorEventId = null;
    }
  }

  /// Messages as shown, newest first.
  static List<Event> visibleEvents(ChatController c) =>
      c.timeline?.events.filterByVisibleInGui(threadId: c.activeThreadId) ??
      const [];

  static bool _isMessage(Event e) =>
      {
        EventTypes.Message,
        EventTypes.Sticker,
        EventTypes.Encrypted,
        PollEventContent.startType,
      }.contains(e.type) &&
      !e.redacted;

  static Event? cursorEvent(ChatController c) {
    final id = cursorEventId;
    if (id == null) return null;
    return visibleEvents(c).firstWhereOrNull((e) => e.eventId == id);
  }

  /// Scrolls to [eventId], shown at [index]. Newer messages that load on the
  /// way there move it, which old search results always ran into. Then this
  /// goes on to where it is now.
  static Future<void> scrollTo(
    ChatController c,
    String eventId,
    int index,
  ) async {
    var target = index;
    for (var attempt = 0; attempt < 4; attempt++) {
      await c.scrollController.scrollToIndex(
        target + 1,
        duration: FluffyThemes.animationDuration,
        preferPosition: AutoScrollPosition.middle,
      );
      if (!c.mounted) return;
      final now =
          c.timeline?.events
              .filterByVisibleInGui(
                exceptionEventId: eventId,
                threadId: c.activeThreadId,
              )
              .indexWhere((event) => event.eventId == eventId) ??
          -1;
      if (now == -1 || now == target) return;
      target = now;
    }
  }

  /// What a shortcut acts on: the single selected message, else the cursor,
  /// else the newest message.
  static Event? target(ChatController c) =>
      c.selectedEvents.singleOrNull ??
      cursorEvent(c) ??
      visibleEvents(c).firstWhereOrNull(_isMessage);

  /// Like [target], for what needs the message to be on the server, such as
  /// a reaction: the newest message that is, or null if the one selected or
  /// under the cursor isn't.
  static Event? sentTarget(ChatController c) {
    final chosen = c.selectedEvents.singleOrNull ?? cursorEvent(c);
    if (chosen != null) return chosen.status.isSent ? chosen : null;
    return visibleEvents(
      c,
    ).firstWhereOrNull((e) => _isMessage(e) && e.status.isSent);
  }

  static void setCursor(ChatController c, Event event) {
    cursorEventId = event.eventId;
    c.scrollToEventIdMarker = event.eventId;
    c.scrollToEventId(event.eventId);
    c.refreshSelection();
  }

  static void clearCursor(ChatController c) {
    if (cursorEventId == null) return;
    if (c.scrollToEventIdMarker == cursorEventId) {
      c.scrollToEventIdMarker = null;
    }
    cursorEventId = null;
    c.refreshSelection();
  }

  /// Moves the cursor by [delta] messages; positive is older.
  static void moveCursor(ChatController c, int delta) {
    final events = visibleEvents(c).where(_isMessage).toList();
    if (events.isEmpty) return;
    final current = events.indexWhere((e) => e.eventId == cursorEventId);
    var index = current == -1 ? 0 : current + delta;
    if (index >= events.length) {
      c.requestHistory();
      index = events.length - 1;
    }
    setCursor(c, events[index.clamp(0, events.length - 1)]);
  }

  static void cursorToNewest(ChatController c) {
    final newest = visibleEvents(c).firstWhereOrNull(_isMessage);
    if (newest != null) setCursor(c, newest);
  }

  static void cursorToOldestLoaded(ChatController c) {
    final oldest = visibleEvents(c).lastWhereOrNull(_isMessage);
    if (oldest != null) setCursor(c, oldest);
  }

  static void reply(ChatController c) {
    final event = sentTarget(c);
    if (event == null) return;
    clearCursor(c);
    c.replyAction(replyTo: event);
  }

  /// Edits the target if it's yours, else your last message.
  static void edit(ChatController c) {
    // Starting again would put the message being edited over the draft.
    if (c.editEvent != null) return;
    final event = target(c);
    final chosen = c.selectedEvents.isNotEmpty || cursorEvent(c) != null;
    clearCursor(c);
    if (event != null && event.senderId == c.room.client.userID) {
      c.selectedEvents
        ..clear()
        ..add(event);
      if (c.canEditSelectedEvents) {
        c.editSelectedEventAction();
        return;
      }
      c.selectedEvents.clear();
      // Chosen, but nothing that can be edited (a picture or poll).
      if (chosen) return;
    }
    c.editLastSentMessage();
  }

  static Set<String> _ownReactionKeys(ChatController c, Event event) => event
      .aggregatedEvents(c.timeline!, RelationshipTypes.reaction)
      .where((e) => e.senderId == c.room.client.userID)
      .map((e) => e.content.tryGetMap<String, Object?>('m.relates_to')?['key'])
      .whereType<String>()
      .toSet();

  /// Reacts to [on], or else the target, with [emoji]; reacting again takes
  /// it back.
  static Future<void> react(ChatController c, String emoji, {Event? on}) async {
    final event = on ?? sentTarget(c);
    if (event == null || c.timeline == null) return;
    if (_ownReactionKeys(c, event).contains(emoji)) {
      await unreact(c, emoji, event);
      return;
    }
    await event.room.sendReaction(event.eventId, emoji);
  }

  static Future<void> reactWithQuickReaction(ChatController c, int i) async {
    final reactions = c.room.client.quickReactions;
    if (i < reactions.length) await react(c, reactions[i]);
  }

  static Future<void> reactWithPicker(
    ChatController c,
    BuildContext context,
  ) async {
    // Chosen now: a newer message may come in while the picker is open.
    final event = sentTarget(c);
    if (event == null) return;
    final emoji = await pickEmoji(context, room: c.room);
    if (emoji != null) await react(c, emoji, on: event);
  }

  /// Takes back your reaction [emoji] on [on] or else the target, or all of
  /// them.
  static Future<void> unreact(
    ChatController c, [
    String? emoji,
    Event? on,
  ]) async {
    final event = on ?? sentTarget(c);
    final timeline = c.timeline;
    if (event == null || timeline == null) return;
    // A copy: the timeline drops each one as its removal syncs.
    final own = event
        .aggregatedEvents(timeline, RelationshipTypes.reaction)
        .where((e) => e.senderId == c.room.client.userID)
        .where(
          (e) =>
              emoji == null ||
              e.content.tryGetMap<String, Object?>('m.relates_to')?['key'] ==
                  emoji,
        )
        .toList();
    for (final r in own) {
      await r.redactEvent();
    }
  }

  static void _selectOnly(ChatController c, Event event) => c.selectedEvents
    ..clear()
    ..add(event);

  static void copy(ChatController c) {
    if (c.selectedEvents.isNotEmpty) {
      c.copyEventsAction();
      return;
    }
    final event = target(c);
    if (event == null) return;
    _selectOnly(c, event);
    c.copyEventsAction();
  }

  static Future<void> redact(ChatController c) async {
    final selectedHere = c.selectedEvents.isEmpty;
    if (selectedHere) {
      final event = target(c);
      if (event == null) return;
      _selectOnly(c, event);
    }
    if (!c.canRedactSelectedEvents) {
      c.clearSelectedEvents();
      return;
    }
    await c.redactEventsAction();
    if (!c.mounted) return;
    // Still selected if it was cancelled, and the next delete would take it
    // instead of the message under the cursor.
    if (selectedHere) c.clearSelectedEvents();
    clearCursor(c);
  }

  static void pin(ChatController c) {
    final event = target(c);
    if (event == null) return;
    _selectOnly(c, event);
    if (c.canPinSelectedEvents) c.pinEvent();
    c.clearSelectedEvents();
  }

  static void download(ChatController c) {
    final event = target(c);
    if (event == null || !event.hasAttachment) return;
    event.saveFile(c.context);
  }

  /// Opens the target: images and videos in the viewer, else its first link.
  static void open(ChatController c) {
    final event = target(c);
    if (event == null) return;
    if ({MessageTypes.Image, MessageTypes.Video}.contains(event.messageType) ||
        event.type == EventTypes.Sticker) {
      showDialog(
        context: c.context,
        builder: (_) =>
            ImageViewer(event, timeline: c.timeline, outerContext: c.context),
      );
      return;
    }
    if (event.hasAttachment) {
      event.saveFile(c.context);
      return;
    }
    final link = RegExp(r'https?://[^\s<>"]+').firstMatch(event.body)?.group(0);
    if (link != null) UrlLauncher(c.context, link).launchUrl();
  }

  /// Cancels a reply or edit in progress. With nothing to cancel, Escape
  /// goes back down to the newest message instead.
  static void cancel(ChatController c) {
    if (scrollToNewestIfIdle(c)) return;
    clearCursor(c);
    if (c.replyEvent != null || c.editEvent != null) {
      c.cancelReplyEventAction();
    }
    if (c.selectedEvents.isNotEmpty) c.clearSelectedEvents();
  }

  /// Escape when it has nothing else to do: scrolls all the way down to the
  /// newest message. Returns whether Escape had nothing else to do.
  static bool scrollToNewestIfIdle(ChatController c) {
    if (cursorEventId != null ||
        c.selectedEvents.isNotEmpty ||
        c.replyEvent != null ||
        c.editEvent != null ||
        c.showEmojiPicker) {
      return false;
    }
    if (c.showScrollDownButton ||
        (c.scrollController.hasClients && c.scrollController.offset > 0)) {
      c.scrollDown();
    }
    return true;
  }

  /// Toggles whether the cursor message is selected (vim's visual mode).
  static void toggleSelectCursor(ChatController c) {
    final event = cursorEvent(c) ?? target(c);
    if (event == null) return;
    c.onSelectMessage(event);
  }

  static Timer? _focusTimer;
  static String _typedAhead = '';

  static void focusComposer(ChatController c) {
    clearCursor(c);
    _typedAhead = '';
    _focusSoon(c);
  }

  /// Focuses the message field after the key that asked for it (i, a, o) is
  /// done, or the desktop's input method types that letter into the field.
  static void _focusSoon(ChatController c) {
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(milliseconds: 50), () {
      _focusTimer = null;
      final typed = _typedAhead;
      _typedAhead = '';
      if (!c.mounted) return;
      if (typed.isNotEmpty) {
        _insert(c, typed);
        c.onInputBarChanged(c.sendController.text);
      }
      c.inputFocus.requestFocus();
    });
  }

  /// While the message field is about to get the focus, keeps what is typed
  /// for it. Returns false when it isn't, and the key means something else.
  static bool typeAhead(ChatController? c, KeyEvent event) {
    if (c == null || _focusTimer?.isActive != true) return false;
    final keyboard = HardwareKeyboard.instance;
    final character = event.character;
    if (character != null &&
        character.isNotEmpty &&
        character.codeUnitAt(0) >= 0x20 &&
        character.codeUnitAt(0) != 0x7f &&
        !keyboard.isControlPressed &&
        !keyboard.isMetaPressed) {
      _typedAhead += character;
      _focusSoon(c);
    }
    return true;
  }

  static void _insert(ChatController c, String text) {
    final controller = c.sendController;
    final selection = controller.selection;
    final start = selection.isValid ? selection.start : controller.text.length;
    final end = selection.isValid ? selection.end : controller.text.length;
    controller.value = TextEditingValue(
      text: controller.text.replaceRange(start, end, text),
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  static Future<void> pasteIntoComposer(ChatController c) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || !c.mounted) return;
    _insert(c, text);
    c.onInputBarChanged(c.sendController.text);
    focusComposer(c);
  }
}
