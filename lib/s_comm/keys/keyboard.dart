// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat_search/chat_search_page.dart';
import 'package:fluffychat/s_comm/browser_back.dart';
import 'package:fluffychat/s_comm/emoji_set.dart';
import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:fluffychat/s_comm/keys/chat_target.dart';
import 'package:fluffychat/s_comm/keys/composer_vim.dart';
import 'package:fluffychat/s_comm/keys/history.dart';
import 'package:fluffychat/s_comm/keys/room_list.dart';
import 'package:fluffychat/s_comm/keys/room_switcher.dart';
import 'package:fluffychat/s_comm/keys/vim_macros.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/look/peek.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/fluffy_chat_app.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// s-comm's keyboard layer, around the whole app.
///
/// Always on: Ctrl+K jumps to a room, Alt+Up/Down switch rooms and with
/// Shift spaces, Alt+Left/Right go back and forward, and in a
/// chat Alt+S sends the draft later, Alt+R replies, Alt+E edits, Alt+= reacts
/// and Alt+1…9 send a quick reaction, to the selected message or else the
/// newest one.
///
/// With vim mode on (Settings > s-comm), Escape in the message field switches
/// to normal mode on the draft ([SCommComposerVim]); k on its first line or
/// a second Escape goes up to the messages (or, while editing a message,
/// Escape cancels the edit), where j/k move a cursor and keys
/// and `:` commands work like iamb's (see [_VimEngine]). In the room list,
/// j/k move through the rooms and Enter opens one.
class SCommKeyboard extends StatefulWidget {
  final Widget child;
  const SCommKeyboard({super.key, required this.child});

  @override
  State<SCommKeyboard> createState() => _SCommKeyboardState();
}

class _SCommKeyboardState extends State<SCommKeyboard> {
  late final _VimEngine _vim = _VimEngine(this);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    SCommHistory.start();
    HardwareKeyboard.instance.addHandler(SCommPeek.onKey);
    _lifecycle = AppLifecycleListener(onInactive: SCommPeek.release);
  }

  @override
  void dispose() {
    SCommHistory.stop();
    HardwareKeyboard.instance.removeHandler(SCommPeek.onKey);
    _lifecycle.dispose();
    SCommPeek.release();
    super.dispose();
  }

  BuildContext? get _navContext =>
      FluffyChatApp.router.routerDelegate.navigatorKey.currentContext;

  Client get _client => Matrix.of(context).client;

  static bool get _isTyping {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  static bool get _inPopup {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return ModalRoute.of(focusContext) is PopupRoute;
  }

  /// Whether [focus] is the text selection area around a chat's messages,
  /// which takes the focus on a click. It has no use for Enter or arrows.
  static bool _isSelectionArea(FocusNode focus) {
    var result = false;
    focus.context?.visitAncestorElements((element) {
      result = element.widget is SelectableRegion;
      return !result && element.widget is! Focus;
    });
    return result;
  }

  /// Whether text is selected there, which Ctrl+C then copies.
  static bool _hasSelectedText(FocusNode focus) {
    final area = focus.context
        ?.findAncestorStateOfType<SelectableRegionState>();
    return area != null &&
        area.contextMenuButtonItems.any(
          (item) => item.type == ContextMenuButtonType.copy,
        );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final chat = SCommChat.active;
    final isDown = event is KeyDownEvent;

    final popup = SCommBrowserBack.openPopup;
    final popupContext = popup?.subtreeContext;
    if (popup != null && popupContext != null) {
      // Whatever in it has a use for Escape has already had it. Flutter closes
      // it too, but not if it has a Scaffold, which keeps Escape for a drawer.
      if (key == LogicalKeyboardKey.escape && popup.barrierDismissible) {
        if (isDown) SCommBrowserBack.closePopup();
        return KeyEventResult.handled;
      }
      // One that opened while the messages kept the focus: its keys must not
      // act on the chat behind it.
      final focusContext = FocusManager.instance.primaryFocus?.context;
      if (focusContext == null || ModalRoute.of(focusContext) != popup) {
        FocusScope.of(popupContext).requestFocus();
        return KeyEventResult.handled;
      }
    }

    // Shortcuts that work everywhere.
    if (isDown && keyboard.isControlPressed && !keyboard.isAltPressed) {
      if (key == LogicalKeyboardKey.keyK && !_inPopup) {
        _roomSwitcher();
        return KeyEventResult.handled;
      }
      // Ctrl+F alone scrolls the messages in vim mode, which has / instead.
      if (key == LogicalKeyboardKey.keyF &&
          !_inPopup &&
          (keyboard.isShiftPressed || !SCommSettings.vimMode.value)) {
        _search(everywhere: keyboard.isShiftPressed);
        return KeyEventResult.handled;
      }
    }
    // On a Mac (also the web app in a Mac browser) Option is Alt, and while
    // typing it makes characters (€, [, |, ...) and moves by word, so leave it
    // to the text field there.
    final macOptionTyping =
        _isTyping &&
        (defaultTargetPlatform == TargetPlatform.macOS ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (isDown &&
        keyboard.isAltPressed &&
        !keyboard.isControlPressed &&
        !macOptionTyping) {
      if (!_inPopup) {
        final nav = _navContext;
        final back = key == LogicalKeyboardKey.arrowLeft;
        if (!keyboard.isShiftPressed &&
            (back || key == LogicalKeyboardKey.arrowRight)) {
          if (nav != null) SCommHistory.go(nav, _client, back ? -1 : 1);
          return KeyEventResult.handled;
        }
        final up = key == LogicalKeyboardKey.arrowUp;
        if (keyboard.isShiftPressed &&
            (up || key == LogicalKeyboardKey.arrowDown)) {
          if (nav != null) {
            SCommHistory.switchSpaceBy(nav, _client, up ? -1 : 1);
          }
          return KeyEventResult.handled;
        }
      }
      if (key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.arrowDown) {
        final nav = _navContext;
        if (nav != null) {
          switchRoomBy(
            nav,
            _client,
            SCommChat.openRoomId,
            key == LogicalKeyboardKey.arrowDown ? 1 : -1,
          );
        }
        return KeyEventResult.handled;
      }
      if (chat != null && !_inPopup) {
        if (key == LogicalKeyboardKey.keyR) {
          SCommChat.reply(chat);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyE) {
          SCommChat.edit(chat);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.keyS) {
          chat.sComm.scheduleSend();
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.equal) {
          SCommChat.reactWithPicker(chat, chat.context);
          return KeyEventResult.handled;
        }
        final digit = _digits.indexOf(key);
        if (digit >= 0) {
          SCommChat.reactWithQuickReaction(chat, digit);
          return KeyEventResult.handled;
        }
      }
    }

    if (_inPopup) return KeyEventResult.ignored;

    if (SCommSettings.vimMode.value) {
      final composer = chat != null && chat.inputFocus.hasPrimaryFocus
          ? chat
          : null;
      // Normal mode belongs to one draft: not to another room's.
      if (SCommComposerVim.isNormal &&
          (composer == null ||
              !SCommComposerVim.isNormalFor(composer.sendController))) {
        SCommComposerVim.exit();
      }
      if (composer != null) return _composerKey(composer, event);
      if (!_isTyping && SCommChat.typeAhead(chat, event)) {
        return KeyEventResult.handled;
      }
      if (!_isTyping) {
        final token = _token(event);
        // A focused button or switch (reached with Tab) keeps Enter, Space
        // and the arrows. Keys that no binding uses (Tab, Ctrl+C, ...) keep
        // their normal meaning too.
        final focus = FocusManager.instance.primaryFocus;
        final controlFocused =
            focus != null &&
            focus != node &&
            focus is! FocusScopeNode &&
            !_isSelectionArea(focus) &&
            const {
              '<Enter>',
              '<Space>',
              '<Up>',
              '<Down>',
              '<Left>',
              '<Right>',
            }.contains(token);
        if (token != null &&
            !controlFocused &&
            !(token == '<C-c>' && focus != null && _hasSelectedText(focus)) &&
            _vim.feed(token)) {
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    }

    // Without vim mode, Escape outside a text field drops the cursor.
    if (isDown &&
        key == LogicalKeyboardKey.escape &&
        chat != null &&
        !_isTyping &&
        (SCommChat.cursorEventId != null || chat.selectedEvents.isNotEmpty)) {
      SCommChat.cancel(chat);
      return KeyEventResult.handled;
    }
    // The emoji picker doesn't take the focus until its search is clicked.
    if (isDown &&
        key == LogicalKeyboardKey.escape &&
        chat != null &&
        chat.showEmojiPicker &&
        !_isTyping) {
      chat.emojiPickerAction();
      return KeyEventResult.handled;
    }
    // Escape that would do nothing else, also in the message field: back
    // down to the newest message.
    if (isDown &&
        key == LogicalKeyboardKey.escape &&
        chat != null &&
        (!_isTyping || chat.inputFocus.hasPrimaryFocus) &&
        SCommChat.scrollToNewestIfIdle(chat)) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The message field in vim mode: Escape switches to normal mode on the
  /// draft, where [SCommComposerVim] takes the keys.
  KeyEventResult _composerKey(ChatController chat, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (!SCommComposerVim.isNormal) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        SCommComposerVim.enter(
          chat.sendController,
          onEdited: chat.onDraftEdited,
        );
        _vim.reset();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    final token = _token(event);
    if (token == null) return KeyEventResult.ignored;
    switch (SCommComposerVim.feed(token)) {
      case ComposerVimResult.handled:
        return KeyEventResult.handled;
      case ComposerVimResult.ignored:
        return KeyEventResult.ignored;
      case ComposerVimResult.toMessages:
        SCommComposerVim.exit();
        if (token == '<Esc>' && chat.editEvent != null) {
          chat.cancelEdit();
          return KeyEventResult.handled;
        }
        chat.inputFocus.unfocus();
        SCommChat.cursorToNewest(chat);
        _vim.reset();
        return KeyEventResult.handled;
      case ComposerVimResult.send:
        if (chat.sendController.text.trim().isNotEmpty) chat.send();
        return KeyEventResult.handled;
    }
  }

  static final _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  /// The vim name of a key press, e.g. `j`, `G`, `<Enter>`, `<C-d>`.
  static String? _token(KeyEvent event) {
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    const named = {
      'Enter': 'Enter',
      'Numpad Enter': 'Enter',
      'Escape': 'Esc',
      'Tab': 'Tab',
      'Backspace': 'BS',
      'Arrow Up': 'Up',
      'Arrow Down': 'Down',
      'Arrow Left': 'Left',
      'Arrow Right': 'Right',
    };
    final name = named[key.keyLabel];
    if (keyboard.isControlPressed || keyboard.isMetaPressed) {
      final label = name ?? key.keyLabel.toLowerCase();
      if (label.isEmpty || keyboard.isMetaPressed) return null;
      return normaliseKey('<C-$label>');
    }
    if (name != null) return '<$name>';
    if (key == LogicalKeyboardKey.space) return '<Space>';
    final character = event.character;
    if (character == null || character.isEmpty) return null;
    if (character.codeUnitAt(0) < 0x20) return null;
    return character;
  }

  /// The corner display: the message field's mode, or vim's pending keys.
  String? get _badgeText {
    final mode = SCommComposerVim.label.value;
    if (mode != null) return '-- $mode -- ${SCommComposerVim.pending.value}';
    return _vim.pendingDisplay.value;
  }

  /// Searches the open room, or without one (or [everywhere]) all of them.
  void _search({bool everywhere = false, String query = ''}) {
    final roomId = everywhere ? null : SCommChat.openRoomId;
    // Already there: back to typing, with the search as it is.
    if (query.isEmpty && ChatSearchPage.focusOpen(roomId)) return;
    final context = _navContext;
    if (context == null) return;
    ChatSearchPage.go(context, roomId: roomId, query: query);
  }

  Future<void> _roomSwitcher([
    RoomSwitcherFilter filter = RoomSwitcherFilter.all,
  ]) async {
    final nav = _navContext;
    if (nav == null) return;
    await showRoomSwitcher(nav, _client, filter: filter);
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: _onKey,
    child: Stack(
      children: [
        widget.child,
        ListenableBuilder(
          listenable: Listenable.merge([
            _vim.pendingDisplay,
            SCommComposerVim.label,
            SCommComposerVim.pending,
          ]),
          builder: (context, _) => _badgeText == null
              ? const SizedBox.shrink()
              : Positioned(
                  right: 12,
                  // Above the message field and its send button.
                  bottom: SCommChat.active == null ? 12 : 84,
                  child: IgnorePointer(
                    child: Material(
                      elevation: 2,
                      borderRadius: BorderRadius.circular(6),
                      color: Theme.of(context).colorScheme.inverseSurface,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Text(
                          _badgeText!,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            color: Theme.of(
                              context,
                            ).colorScheme.onInverseSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    ),
  );
}

typedef _Action = FutureOr<void> Function(int count);

/// Vim normal mode, as in iamb: counts, multi-key sequences, macros and an
/// `:` command line.
class _VimEngine {
  final _SCommKeyboardState keyboard;
  _VimEngine(this.keyboard);

  static const _sep = '\u001f';
  final List<String> _pending = [];
  String _count = '';
  Timer? _timeout;

  /// What's typed so far, shown in the corner like vim's `showcmd`.
  final ValueNotifier<String?> pendingDisplay = ValueNotifier(null);

  final List<String> history = [];

  void reset() {
    _timeout?.cancel();
    _pending.clear();
    _count = '';
    pendingDisplay.value = null;
  }

  ChatController? get _chat => SCommChat.active;

  BuildContext? get _nav => keyboard._navContext;

  Map<String, _Action>? _bindingsCache;
  int _bindingsVersion = -1;

  Map<String, _Action> get _bindings {
    if (_bindingsCache != null &&
        _bindingsVersion == SCommSettings.changes.value) {
      return _bindingsCache!;
    }
    final map = <String, _Action>{..._builtins};
    for (final macro in loadVimMacros().entries) {
      map[parseKeys(macro.key).join(_sep)] = (count) async {
        for (var i = 0; i < count; i++) {
          await runKeys(macro.value);
        }
      };
    }
    _bindingsVersion = SCommSettings.changes.value;
    return _bindingsCache = map;
  }

  void _withChat(void Function(ChatController c) f) {
    final c = _chat;
    if (c != null) f(c);
  }

  /// In a room, [inChat]; in the room list, [inList].
  void _chatOrList(
    void Function(ChatController c) inChat,
    VoidCallback inList,
  ) {
    final c = _chat;
    if (c != null) {
      inChat(c);
    } else {
      inList();
    }
  }

  /// Back to the room list, with its cursor on the room that was open.
  void _toRoomList() {
    final roomId = SCommChat.openRoomId;
    _nav?.go('/rooms');
    SCommRoomList.moveTo(roomId);
  }

  late final Map<String, _Action> _builtins = {
    for (final entry in <String, _Action>{
      'j': (n) => _chatOrList(
        (c) => SCommChat.moveCursor(c, -n),
        () => SCommRoomList.move(n),
      ),
      '<Down>': (n) => _chatOrList(
        (c) => SCommChat.moveCursor(c, -n),
        () => SCommRoomList.move(n),
      ),
      'k': (n) => _chatOrList(
        (c) => SCommChat.moveCursor(c, n),
        () => SCommRoomList.move(-n),
      ),
      '<Up>': (n) => _chatOrList(
        (c) => SCommChat.moveCursor(c, n),
        () => SCommRoomList.move(-n),
      ),
      '<C-d>': (n) => _chatOrList(
        (c) => SCommChat.moveCursor(c, -10 * n),
        () => SCommRoomList.move(10 * n),
      ),
      '<C-u>': (n) => _chatOrList(
        (c) => SCommChat.moveCursor(c, 10 * n),
        () => SCommRoomList.move(-10 * n),
      ),
      '<C-f>': (n) => _withChat((c) => SCommChat.moveCursor(c, -20 * n)),
      '<C-b>': (n) => _withChat((c) => SCommChat.moveCursor(c, 20 * n)),
      'gg': (_) =>
          _chatOrList(SCommChat.cursorToOldestLoaded, SCommRoomList.first),
      'G': (_) => _chatOrList(SCommChat.cursorToNewest, SCommRoomList.last),
      'zz': (_) => _withChat((c) {
        final e = SCommChat.cursorEvent(c);
        if (e != null) SCommChat.setCursor(c, e);
      }),
      'i': (_) => _withChat(SCommChat.focusComposer),
      'a': (_) => _withChat(SCommChat.focusComposer),
      'I': (_) => _withChat(SCommChat.focusComposer),
      'A': (_) => _withChat(SCommChat.focusComposer),
      'o': (_) => _withChat(SCommChat.focusComposer),
      'O': (_) => _withChat(SCommChat.focusComposer),
      'r': (_) => _withChat(SCommChat.reply),
      'R': (_) => _withChat(SCommChat.reply),
      '<Enter>': (_) => _chatOrList(SCommChat.open, SCommRoomList.open),
      'yy': (_) => _withChat(SCommChat.copy),
      'Y': (_) => _withChat(SCommChat.copy),
      '"+y': (_) => _withChat(SCommChat.copy),
      '"+y\$': (_) => _withChat(SCommChat.copy),
      'dd': (_) => _withChat(SCommChat.redact),
      '"_d': (_) => _withChat(SCommChat.redact),
      '"_D': (_) => _withChat(SCommChat.redact),
      'p': (_) => _withChat(SCommChat.pasteIntoComposer),
      'P': (_) => _withChat(SCommChat.pasteIntoComposer),
      '"+p': (_) => _withChat(SCommChat.pasteIntoComposer),
      '"+P': (_) => _withChat(SCommChat.pasteIntoComposer),
      'v': (_) => _withChat(SCommChat.toggleSelectCursor),
      'V': (_) => _withChat(SCommChat.toggleSelectCursor),
      'x': (_) => _withChat(SCommChat.toggleSelectCursor),
      '<Esc>': (_) => _chatOrList(SCommChat.cancel, SCommRoomList.hide),
      'gt': _switchRoom,
      'gT': (n) => _switchRoom(-n),
      '<C-n>': _switchRoom,
      '<C-p>': (n) => _switchRoom(-n),
      '<C-k>': (_) => keyboard._roomSwitcher(),
      '<C-o>': (_) => _nav?.go('/rooms'),
      'ZZ': (_) => _nav?.go('/rooms'),
      'ZQ': (_) => _nav?.go('/rooms'),
      ':': (_) => openCommandLine(''),
      '/': (_) => keyboard._search(),
      'g/': (_) => keyboard._search(everywhere: true),
      '?': (_) => showHelp(),
    }.entries)
      parseKeys(entry.key).join(_sep): entry.value,
  };

  void _switchRoom(int by) {
    final nav = _nav;
    if (nav == null) return;
    switchRoomBy(nav, keyboard._client, SCommChat.openRoomId, by);
  }

  /// Builtins that act on the open chat. Without a chat they don't apply,
  /// so their keys (arrows, Enter, Esc, ...) keep their normal meaning.
  /// The room list's own keys are the exception.
  late final Set<String> _chatOnly = _builtins.keys
      .where(
        (k) => !const {
          'j',
          'k',
          '<Down>',
          '<Up>',
          '<C-d>',
          '<C-u>',
          'gg',
          'G',
          '<Enter>',
          '<Esc>',
          'gt',
          'gT',
          '<C-n>',
          '<C-p>',
          '<C-k>',
          '<C-o>',
          'ZZ',
          'ZQ',
          ':',
          '?',
        }.map((key) => parseKeys(key).join(_sep)).contains(k),
      )
      .toSet();

  Map<String, _Action> _available(Map<String, _Action> all) {
    final chat = _chat;
    final inList = chat == null && SCommRoomList.isShown;
    final listing = inList && SCommRoomList.cursor.value != null;
    return {
      for (final e in all.entries)
        if (chat != null || !_chatOnly.contains(e.key))
          if (chat != null || inList || !_listKeys.contains(e.key))
            if (switch (e.key) {
              '<Enter>' =>
                chat != null ? SCommChat.cursorEventId != null : listing,
              '<Esc>' => chat != null || listing,
              _ => true,
            })
              e.key: e.value,
    };
  }

  static const _listKeys = {
    'j',
    'k',
    '<Down>',
    '<Up>',
    '<C-d>',
    '<C-u>',
    'g\u001fg',
    'G',
    '<Enter>',
    '<Esc>',
  };

  /// Feeds one key. Returns whether vim used it: a count digit, a binding
  /// or part of one, or the key that ended an unfinished sequence.
  /// [noremap] resolves against the builtins only, like vim's `noremap`, so
  /// a macro such as `G = Gzz` can't call itself forever.
  bool feed(String token, {bool noremap = false}) {
    _timeout?.cancel();
    final bindings = _available(noremap ? _builtins : _bindings);
    if (_pending.isEmpty &&
        RegExp(r'^[0-9]$').hasMatch(token) &&
        (token != '0' || _count.isNotEmpty) &&
        !bindings.containsKey(token)) {
      _count += token;
      pendingDisplay.value = _count;
      return true;
    }
    final hadPending = _pending.isNotEmpty || _count.isNotEmpty;
    _pending.add(token);
    final key = _pending.join(_sep);
    final exact = bindings[key];
    final isPrefix = bindings.keys.any((k) => k.startsWith('$key$_sep'));
    final count = _count.isEmpty ? 1 : parseVimCount(_count);
    if (exact != null && !isPrefix) {
      reset();
      exact(count);
      return true;
    }
    if (isPrefix) {
      pendingDisplay.value = _count + _pending.join();
      // Like vim's timeoutlen: an ambiguous prefix runs after a pause.
      _timeout = Timer(const Duration(milliseconds: 1000), () {
        reset();
        exact?.call(count);
      });
      return true;
    }
    reset();
    return hadPending;
  }

  /// Runs a macro's right-hand side: `:cmd<Enter>` runs a command, `:cmd `
  /// opens the command line with it typed, anything else is fed as keys.
  Future<void> runKeys(String keys) async {
    if (keys.startsWith(':')) {
      final tokens = parseKeys(keys.substring(1));
      final enter = tokens.indexOf('<Enter>');
      final text = (enter == -1 ? tokens : tokens.sublist(0, enter))
          .map((t) => t == '<Space>' ? ' ' : t)
          .join();
      if (enter == -1) {
        await openCommandLine(text);
      } else {
        await runCommand(text);
      }
      return;
    }
    final tokens = parseKeys(keys);
    final key = tokens.join(_sep);
    final builtin = _builtins[key];
    if (builtin != null) {
      await builtin(1);
      return;
    }
    for (final t in tokens) {
      feed(t, noremap: true);
    }
  }

  Future<void> openCommandLine(String initial) async {
    final nav = _nav;
    if (nav == null) return;
    final command = await showGeneralDialog<String>(
      context: nav,
      barrierDismissible: true,
      barrierLabel: 'Command line',
      barrierColor: Colors.transparent,
      pageBuilder: (context, _, _) =>
          _CommandLine(initial: initial, history: history),
    );
    if (command == null || command.trim().isEmpty) return;
    history.remove(command);
    history.add(command);
    await runCommand(command);
  }

  void _say(String message) {
    final nav = _nav;
    if (nav == null) return;
    ScaffoldMessenger.maybeOf(nav)?.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
    );
  }

  Future<String?> _resolveEmoji(String arg) async {
    final shortcode = arg.trim().replaceAll(':', '');
    if (shortcode.isEmpty) return null;
    final known = SCommShortcodes.emojiFor(shortcode);
    if (known != null) return known;
    if (shortcode.runes.any((r) => r > 0x7f)) return shortcode;
    final results = await EmojiPickerUtils().searchEmoji(
      shortcode.replaceAll('_', ' '),
      sCommEmojiSet(const Locale('en')),
    );
    return results.firstOrNull?.emoji;
  }

  /// iamb's commands, as far as they make sense here.
  Future<void> runCommand(String input) async {
    final line = input.trim().replaceFirst(RegExp(r'^:'), '');
    final space = line.indexOf(' ');
    final name = space == -1 ? line : line.substring(0, space);
    final arg = space == -1 ? '' : line.substring(space + 1).trim();
    final chat = _chat;
    final nav = _nav;
    if (nav == null) return;

    switch (name) {
      case 'chats':
        return _toRoomList();
      case 'rooms':
        return keyboard._roomSwitcher(RoomSwitcherFilter.groups);
      case 'dms':
        return keyboard._roomSwitcher(RoomSwitcherFilter.dms);
      case 'spaces':
        return keyboard._roomSwitcher(RoomSwitcherFilter.spaces);
      case 'join':
        return _join(arg);
      case 'search':
        return keyboard._search(query: arg);
      case 'q' || 'quit' || 'close' || 'q!' || 'quit!':
        nav.go('/rooms');
        return;
      case 'help' || 'h':
        return showHelp();
      case 'vim':
        await SCommSettings.vimMode.setItem(arg != 'off');
        _say(arg == 'off' ? 'Vim mode off' : 'Vim mode on');
        return;
    }

    if (chat == null) {
      _say('Open a room first for :$name');
      return;
    }
    switch (name) {
      case 'reply':
        SCommChat.reply(chat);
      case 'edit':
        SCommChat.edit(chat);
      case 'react' || 'react!':
        if (arg.isEmpty) {
          if (chat.mounted) {
            await SCommChat.reactWithPicker(chat, chat.context);
          }
          return;
        }
        final emoji = name == 'react!' ? arg : await _resolveEmoji(arg);
        if (emoji == null) {
          _say('No emoji called $arg');
          return;
        }
        await SCommChat.react(chat, emoji);
      case 'unreact':
        final emoji = arg.isEmpty ? null : await _resolveEmoji(arg);
        await SCommChat.unreact(chat, emoji);
      case 'redact' || 'delete':
        await SCommChat.redact(chat);
      case 'open':
        SCommChat.open(chat);
      case 'download':
        SCommChat.download(chat);
      case 'pin' || 'unpin':
        SCommChat.pin(chat);
      case 'copy' || 'yank':
        SCommChat.copy(chat);
      case 'cancel' || 'cancel!':
        SCommChat.cancel(chat);
      case 'upload':
        await chat.sendFileAction();
      case 'thread':
        final event = SCommChat.target(chat);
        if (event != null) chat.enterThread(event.eventId);
      case 'leave':
        await chat.leaveChat();
      case 'members':
        _nav?.go('/rooms/${chat.roomId}/details/members');
      case 'details' || 'room':
        _nav?.go('/rooms/${chat.roomId}/details');
      case 'message':
        SCommChat.focusComposer(chat);
      default:
        _say('Not a command: :$name (try :help)');
    }
  }

  Future<void> _join(String arg) async {
    final nav = _nav;
    if (nav == null) return;
    final client = keyboard._client;
    if (arg.isEmpty) return keyboard._roomSwitcher();
    if (arg.startsWith('!') || arg.startsWith('#')) {
      final known = client.rooms.firstWhereOrNull(
        (r) =>
            r.membership == Membership.join &&
            (r.id == arg ||
                r.canonicalAlias == arg ||
                r
                        .getState(EventTypes.RoomCanonicalAlias)
                        ?.content
                        .tryGetList<String>('alt_aliases')
                        ?.contains(arg) ==
                    true),
      );
      if (known != null) {
        nav.go('/rooms/${known.id}');
        return;
      }
      final result = await showFutureLoadingDialog(
        context: nav,
        future: () => client.joinRoom(arg),
      );
      final roomId = result.result;
      if (roomId != null && nav.mounted) nav.go('/rooms/$roomId');
      return;
    }
    final query = arg.toLowerCase();
    final room = client.rooms.firstWhereOrNull(
      (r) =>
          r.membership == Membership.join &&
          r.sCommDisplayname().toLowerCase().contains(query),
    );
    if (room == null) {
      _say('No room matching $arg');
      return;
    }
    nav.go('/rooms/${room.id}');
  }

  Future<void> showHelp() async {
    final nav = _nav;
    if (nav != null) await showKeyboardHelp(nav);
  }
}

/// Lists the shortcuts, the vim keys and the user's macros.
Future<void> showKeyboardHelp(BuildContext context) {
  final macros = loadVimMacros();
  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Keyboard'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: _HelpTable(
            '$_helpText\nYour macros (Settings > s-comm > Keyboard)\n'
            '${macros.entries.map((e) => '  ${e.key}   ${e.value}').join('\n')}',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

const _helpText = '''
Everywhere
  Ctrl+K            jump to a room
  Ctrl+F            search this room (not in vim mode)
  Ctrl+Shift+F      search all rooms
  Alt+Up / Down     previous / next room in the list
  Alt+Shift+Up/Dn   previous / next space
  Alt+Left/Right    back / forward
  Alt+R  Alt+E      reply / edit (selected, else newest message)
  Alt+S             send your draft later
  Alt+=  Alt+1..9   react / quick reaction 1..9
  F2 (hold)         Latin letters instead of runes
  Ctrl+.            spelling suggestions (without vim mode)

Vim mode: the message field
  Esc               normal mode on your draft
  h j k l  w b e    move (W B E: whole words)
  0 ^ \$  gg G       line start / first letter / line end, first / last line
  f t F T  ; ,      find a letter on the line, repeat
  i a I A o O       back to typing
  x X D C s S       delete / change letters and lines
  d c y + motion    e.g. dw, cw, ciw, di(, ya", dd, yy
  p P  "+p  "+y     paste / clipboard paste, clipboard yank
  u  Ctrl-r         undo / redo
  r ~ J             replace a letter, flip case, join lines
  v V               select, then d c y or ~
  Enter             send
  k on line 1, Esc   up to the messages
  z=  then 1..9     spelling suggestions for the word, pick one
  za                add the word to your dictionary

Vim mode: the messages
  j k  Up Down      next / previous message (counts work: 5k)
  Ctrl-d Ctrl-u     half a page down / up
  gg  G             oldest loaded / newest
  i a o             write a message
  r  g<Enter>       reply
  ge                edit
  =x  gr            react
  gu                unreact
  Enter  gx  gX     open / open / download
  yy  p             copy message / paste into the message field
  dd                delete (redact)
  v                 select or unselect, then j/k and v again
  gt gT  Ctrl-k     next / previous room, jump to a room
  -                 back to the room list
  _  g-  g_         DMs, rooms, spaces
  /  g/             search this room / all rooms
  :                 command line
  ZZ  :q            close the room

Vim mode: the room list
  j k  gg G         move through the rooms
  Ctrl-d Ctrl-u     ten rooms down / up
  Enter             open the room
  Esc               hide the cursor

Commands
  :chats :dms :rooms :spaces :join <room>
  :reply :edit :react <emoji or shortcode> :react! <text>
  :unreact [emoji] :redact :open :download :pin :copy
  :cancel :upload :thread :members :details :leave
  :search <words, from:alice, has:file, in:room, after:7d, ...>
  :q :help :vim off
''';

class _CommandLine extends StatefulWidget {
  final String initial;
  final List<String> history;
  const _CommandLine({required this.initial, required this.history});

  @override
  State<_CommandLine> createState() => _CommandLineState();
}

class _CommandLineState extends State<_CommandLine> {
  late final _controller = TextEditingController(text: widget.initial);
  late int _historyIndex = widget.history.length;

  void _history(int delta) {
    if (widget.history.isEmpty) return;
    _historyIndex = (_historyIndex + delta).clamp(0, widget.history.length);
    final text = _historyIndex == widget.history.length
        ? ''
        : widget.history[_historyIndex];
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: Material(
        color: theme.colorScheme.surfaceContainerHigh,
        elevation: 8,
        child: SafeArea(
          top: false,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  _history(-1),
              const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                  _history(1),
              const SingleActivator(
                LogicalKeyboardKey.keyP,
                control: true,
              ): () =>
                  _history(-1),
              const SingleActivator(
                LogicalKeyboardKey.keyN,
                control: true,
              ): () =>
                  _history(1),
            },
            child: TextField(
              controller: _controller,
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              style: TextStyle(fontFamily: SCommLook.exactFont ?? 'monospace'),
              onSubmitted: (text) => Navigator.of(context).pop(text),
              onChanged: (text) {
                if (text.isEmpty) Navigator.of(context).pop();
              },
              decoration: const InputDecoration(
                prefixText: ':',
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The help text as a table: headings on their own lines, then a key column
/// and a description column, so it lines up in any font.
class _HelpTable extends StatelessWidget {
  final String text;
  const _HelpTable(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = <TableRow>[];
    for (final line in text.split('\n')) {
      if (line.trim().isEmpty) continue;
      final indented = line.startsWith(' ');
      final match = RegExp(r'^\s+(\S.*?)\s{3,}(\S.*)$').firstMatch(line);
      if (indented && match == null) {
        rows.add(
          TableRow(
            children: [const SizedBox.shrink(), SelectableText(line.trim())],
          ),
        );
        continue;
      }
      if (match == null) {
        rows.add(
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(line.trim(), style: theme.textTheme.titleSmall),
              ),
              const SizedBox.shrink(),
            ],
          ),
        );
        continue;
      }
      rows.add(
        TableRow(
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 16, bottom: 2),
              child: SelectableText(
                match[1]!,
                style: TextStyle(color: theme.colorScheme.primary),
              ),
            ),
            SelectableText(match[2]!),
          ],
        ),
      );
    }
    return Table(
      columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
      children: rows,
    );
  }
}
