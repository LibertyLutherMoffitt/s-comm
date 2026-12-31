// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:fluffychat/pages/chat_search/chat_search_page.dart';
import 'package:fluffychat/s_comm/compact_suggestions.dart';
import 'package:fluffychat/s_comm/daily_games/daily_result.dart';
import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:fluffychat/s_comm/events/event_sheet.dart';
import 'package:fluffychat/s_comm/extras_menu.dart';
import 'package:fluffychat/s_comm/feed/feed_actions.dart';
import 'package:fluffychat/s_comm/feed_share/feed_share_sheet.dart';
import 'package:fluffychat/s_comm/formatting/timestamps.dart';
import 'package:fluffychat/s_comm/game_cards/start_game_sheet.dart';
import 'package:fluffychat/s_comm/go_secure/chat_actions.dart';
import 'package:fluffychat/s_comm/go_secure/go_secure.dart';
import 'package:fluffychat/s_comm/go_secure/phrases.dart';
import 'package:fluffychat/s_comm/keys/chat_target.dart';
import 'package:fluffychat/s_comm/keys/composer_vim.dart';
import 'package:fluffychat/s_comm/link_previews.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/scheduled_send_ui.dart';
import 'package:fluffychat/s_comm/spell/spell_keys.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:fluffychat/widgets/share_scaffold_dialog.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// What s-comm adds to writing and sending in a chat: Go Secure and its
/// threads, link previews, :shortcodes:, sending later and more. The chat page
/// has one ([ChatController.sComm]) and calls it where it would do its own
/// thing, which keeps our changes to that page small.
class SCommComposer {
  SCommComposer(this._chat);

  final ChatController _chat;
  Room get _room => _chat.room;
  TextEditingController get _text => _chat.sendController;

  /// On the + button, so that S-Comm Extras can open in its place.
  final addButtonKey = GlobalKey();

  Timer? _shortcodeTimer;

  /// Messages on their way out, which may not be shown yet.
  int _sending = 0;
  bool get isSending => _sending > 0;

  /// While "Go secure" is on its way, the thread it starts. What's sent until
  /// then goes there too.
  Future<EventId?>? _goingSecure;

  void dispose() => _shortcodeTimer?.cancel();

  /// Joins the call if the address says so, and takes that out of the
  /// address. Otherwise answering the next call would go to the same address
  /// and do nothing, and a reload would call again.
  void runAction() {
    if (!_chat.mounted || _chat.widget.action != 'call') return;
    final context = _chat.context;
    Matrix.of(context).activeCallRoomId.value = _room.id;
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final uri = ChatSearchPage.chatUri(router.state.uri);
    Router.neglect(context, () => router.go(uri.toString()));
  }

  /// What a key does before the chat page's own keys. Null if nothing.
  KeyEventResult? onKey(FocusNode node, KeyEvent event) {
    // Vim's normal mode on the draft takes the keys.
    if (SCommComposerVim.takes(event, _text)) return KeyEventResult.ignored;
    // Ctrl+. for spelling suggestions.
    final spell = SCommSpellKeys.onKey(_chat, event);
    if (spell == KeyEventResult.handled) return spell;
    return SCommSuggestions.handleKey(
      event,
      node.context,
      _text,
      _room,
      _chat.send,
    );
  }

  void onTyped(String text) {
    // Starts on link previews while the message is written, unless it may be
    // for a Go Secure bubble: that would tell others about the link.
    SCommLinkPreviews.prefetch(
      _room,
      text,
      allowed: () => !goSecureKeepsDraft(
        _room,
        thread: _chat.activeThreadId,
        editEvent: _chat.editEvent,
        timeline: _chat.timeline,
      ),
    );
    // Finished :shortcodes: turn into emoji once typing pauses.
    _shortcodeTimer?.cancel();
    _shortcodeTimer = Timer(const Duration(milliseconds: 600), () {
      if (_chat.mounted) _expandShortcodes();
    });
  }

  void _expandShortcodes() {
    _shortcodeTimer?.cancel();
    final expanded = SCommShortcodes.expand(_text.value, _room);
    if (expanded != null) _text.value = expanded;
  }

  /// A secure thread goes back to the one it was started in.
  void closeThread() {
    final threadId = _chat.activeThreadId;
    final parent = threadId == null
        ? null
        : GoSecure.of(_room.client).parentOf(threadId);
    setThread(parent == null ? null : EventId(parent));
  }

  /// Opens a thread, or the main timeline. A secure thread keeps its own
  /// draft, so its text can't end up in the open. With [takeText], what's in
  /// the message field goes along.
  void setThread(EventId? threadId, {bool takeText = false}) {
    if (threadId == _chat.activeThreadId) return;
    final root = _chat.timeline?.events.firstWhereOrNull(
      (e) => e.eventId == threadId,
    );
    if (root != null) GoSecure.of(_room.client).learn(root);
    final before = goSecureDraftKey(_room, _chat.activeThreadId);
    final after = goSecureDraftKey(_room, threadId);
    if (before != after) {
      if (_chat.editEvent != null) _chat.cancelReplyEventAction();
      _shortcodeTimer?.cancel();
      _chat.replyEvent = null;
    }
    _chat.activeThreadId = threadId;
    _chat.selectedEvents.clear();
    if (before != after) {
      final prefs = Matrix.of(_chat.context).store;
      prefs.setString(before, takeText ? '' : _text.text);
      if (takeText) {
        _chat.onDraftEdited(_text.text);
      } else {
        _chat.sCommSetDraft(prefs.getString(after) ?? '');
      }
    }
    _chat.refreshSelection();
  }

  /// Sends what was shared to this chat from elsewhere, if it's something
  /// that s-comm sends in its own way.
  bool share(ShareItem item) {
    final context = _chat.context;
    final room = _room;
    switch (item) {
      case TextShareItem(value: final text):
        // Links shared from other apps get a preview too.
        sendOrExplain(
          context,
          () => SCommLinkPreviews.send(
            room,
            text,
            withPreviews: !text.startsWith('/'),
            deliver: (previews) => GoSecure.of(
              room.client,
            ).sendText(room, text, linkPreviews: previews),
          ),
        );
      case FeedShareItem(:final article):
        sendOrExplain(context, () => article.send(room));
      case DailyResultShareItem(:final result):
        sendOrExplain(context, () => result.send(room));
      default:
        return false;
    }
    return true;
  }

  /// Asks first if somebody went insecure while this was being written.
  Future<bool> readyToSend() =>
      confirmOutsideBubble(_chat.context, _room, thread: _chat.activeThreadId);

  /// Expands the :shortcodes: that typing hasn't paused on yet. Just
  /// "+:shortcode:" reacts to the newest message instead of being sent: then
  /// this returns true.
  bool expandOrReact() {
    _expandShortcodes();
    if (_chat.editEvent != null) return false;
    final reaction = SCommShortcodes.reactionFor(_text.text, _room);
    if (reaction == null) return false;
    final event = _chat.replyEvent ?? SCommChat.sentTarget(_chat);
    if (event == null) return false;
    _room.sendReaction(event.eventId, reaction);
    _chat.replyEvent = null;
    _chat.sCommSetDraft('');
    return true;
  }

  /// Sends the draft through Go Secure, which seals it if a bubble is on, and
  /// else with link previews made by the sender ([SCommLinkPreviews]). The
  /// chat page empties the message field right after.
  void send({required bool parseCommands}) {
    final chat = _chat;
    final text = _text.text;
    final room = _room;
    final reply = chat.replyEvent;
    final edit = chat.editEvent;
    final editedFrom = edit == null
        ? null
        : goSecureEditedFrom(edit, chat.timeline);
    // It's a different one once "Go secure" before it has started one.
    final openThreadId = chat.activeThreadId;
    var threadId = openThreadId;
    final threadLastId = threadId == null ? null : chat.threadLastEventId;
    final starts = edit == null && GoSecurePhrases.parseStart(text) != null;
    final goingSecure = _goingSecure;
    final started = Completer<EventId?>();
    if (starts) _goingSecure = started.future;
    if (edit == null) _sending++;
    sendOrExplain(
      chat.context,
      () => SCommLinkPreviews.send(
        room,
        text,
        withPreviews:
            edit == null &&
            parseCommands &&
            !text.startsWith('/') &&
            goingSecure == null &&
            !goSecureKeepsDraft(room, thread: threadId),
        deliver: (previews) async {
          final secured = await goingSecure;
          if (goingSecure != null && secured == null) {
            throw const GoSecureException(GoSecureProblem.notStarted);
          }
          threadId = secured ?? threadId;
          final eventId = await GoSecure.of(room.client).sendText(
            room,
            text,
            inReplyTo: secured == null ? reply : null,
            editEventId: edit?.eventId,
            editedFrom: editedFrom,
            parseCommands: parseCommands,
            threadRootEventId: threadId,
            threadLastEventId: previews.isEmpty ? null : threadLastId,
            linkPreviews: previews,
          );
          if (starts) {
            started.complete(eventId == null ? null : EventId(eventId));
            if (chat.mounted &&
                eventId != null &&
                chat.activeThreadId == openThreadId) {
              setThread(EventId(eventId), takeText: true);
            }
          } else if (chat.mounted) {
            _leaveIfEnded(text, threadId);
          }
        },
      ),
      onRefused: () {
        // Not in the message field if that is somewhere else by now.
        if (!chat.mounted || chat.activeThreadId != threadId) {
          // An edit would come back as a new message.
          if (edit == null) goSecureKeepAsDraft(room, text, thread: threadId);
          return;
        }
        if (_text.text.isNotEmpty) return;
        chat.replyEvent = reply;
        chat.editEvent = edit;
        chat.sCommSetDraft(text);
        // Stores the draft again, which sending removed.
        chat.onDraftEdited(text);
      },
    ).whenComplete(() {
      if (!started.isCompleted) started.complete(null);
      if (_goingSecure == started.future) _goingSecure = null;
      if (edit == null) _sending--;
    });
    // A new message takes you down to it.
    if (edit == null) scrollToNewest();
  }

  /// Out of a secure thread once "Go insecure" has ended it.
  void _leaveIfEnded(String text, String? threadId) {
    if (GoSecurePhrases.isEnd(text) &&
        _chat.activeThreadId == threadId &&
        GoSecure.of(_room.client).noKeyFor(_room.id, threadId)) {
      closeThread();
    }
  }

  /// Scrolls all the way down, if not there already.
  void scrollToNewest() {
    if (!_chat.mounted) return;
    final scroll = _chat.scrollController;
    if (_chat.showScrollDownButton ||
        (scroll.hasClients && scroll.offset > 0)) {
      _chat.scrollDown();
    }
  }

  /// Asks when to send the draft and keeps it on this device until then.
  Future<void> scheduleSend() async {
    final chat = _chat;
    if (chat.editEvent != null || _text.text.trim().isEmpty) return;
    final proceed = await showTrustUserInRoomDialog(chat.context, _room);
    if (!chat.mounted || !proceed) return;
    final ready = await goSecureReady(
      chat.context,
      _room,
      thread: chat.activeThreadId,
    );
    if (!chat.mounted || !ready) return;
    final bubble = await GoSecure.of(
      _room.client,
    ).readersIn(_room.id, chat.activeThreadId);
    if (!chat.mounted) return;
    _expandShortcodes();

    final scheduled = await scheduleMessage(
      chat.context,
      _room,
      text: _text.text,
      bubble: bubble,
      replyTo: chat.replyEvent?.eventId,
      threadRoot: chat.activeThreadId,
      threadLast: chat.threadLastEventId,
    );
    if (!chat.mounted || !scheduled) return;
    Matrix.of(
      chat.context,
    ).store.remove(goSecureDraftKey(_room, chat.activeThreadId));
    if (chat.currentlyTyping) {
      chat.typingCoolDown?.cancel();
      chat.currentlyTyping = false;
      _room.setTyping(false);
    }
    chat.replyEvent = null;
    chat.sCommSetDraft('');
  }

  /// [event] as text to edit: a Go Secure message isn't edited as letters.
  String editableText(Event event) {
    final displayEvent = event.getDisplayEvent(_chat.timeline!);
    return goSecureEditText(
      displayEvent,
      displayEvent.calcLocalizedBody(
        MatrixLocals(L10n.of(_chat.context)),
        hideReply: true,
      ),
    );
  }

  String get sendTooltip {
    final send = L10n.of(_chat.context).send;
    if (_chat.editEvent != null) return send;
    return '$send (${PlatformInfos.isMobile ? 'hold' : 'right-click'}: '
        'send later)';
  }

  /// The + menu can put a time in what's being written, so it stays.
  bool get keepsAddButton =>
      SCommSettings.timestamps.value &&
      _chat.replyEvent == null &&
      _chat.editEvent == null;

  /// The choices that s-comm adds to the + menu.
  void onMenu(AddPopupMenuActions choice) {
    final context = _chat.context;
    final thread = _chat.activeThreadId;
    switch (choice) {
      case .game:
        StartGameSheet.start(context, _room, threadRootEventId: thread);
      case .time:
        SCommTimestamps.insert(context, _text, _chat.inputFocus);
      case .event:
        EventSheet.create(context, _room, threadRootEventId: thread);
      case .article:
        FeedShareSheet.open(context, _room, threadRootEventId: thread);
      case .extras:
        final button = addButtonKey.currentContext;
        if (button == null) return;
        SCommExtrasMenu.open(button, _chat.onAddPopupMenuButtonSelected);
      default:
        break;
    }
  }
}
