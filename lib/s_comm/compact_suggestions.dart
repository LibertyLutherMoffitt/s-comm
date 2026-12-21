// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart' show Room;

/// The open suggestion list of the message field, for the keyboard: Tab
/// and Shift+Tab move through it, Enter takes the highlighted one.
abstract class SCommSuggestions {
  static _SuggestionsState? _open;

  /// The message field's own key handling asks this first. While the
  /// list is open, Tab / Shift+Tab move the highlight and Enter takes it.
  /// Taking a suggestion for a `+:` reaction also sends it, through
  /// [send], unless it turns out not to be one. Returns null for keys it leaves alone.
  /// Whether what was typed is more likely a smiley like :D or :p than the
  /// start of an emoji's name: a single letter.
  @visibleForTesting
  static bool isSmiley(TextEditingValue value) {
    final cursor = value.selection.baseOffset;
    final typed = cursor < 0 ? value.text : value.text.substring(0, cursor);
    return RegExp(r'(?:^|\s):-?[\p{L}\p{N}]$', unicode: true).hasMatch(typed);
  }

  static KeyEventResult? handleKey(
    KeyEvent event,
    BuildContext? fieldContext,
    TextEditingController text,
    Room room,
    VoidCallback send,
  ) {
    final open = _open;
    if (open == null || !open.mounted || fieldContext == null) return null;
    if (event is KeyUpEvent) return null;
    final key = event.logicalKey;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    if (key == LogicalKeyboardKey.tab) {
      open._chosen = true;
      Actions.maybeInvoke(
        fieldContext,
        shift
            ? const AutocompletePreviousOptionIntent()
            : const AutocompleteNextOptionIntent(),
      );
      return KeyEventResult.handled;
    }
    if ((key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter) &&
        !shift &&
        event is KeyDownEvent) {
      if (!open._chosen && open._highlighted == 0 && isSmiley(text.value)) {
        return null;
      }
      final reacting = RegExp(r'^\+:\S*$').hasMatch(text.text.trim());
      open.take();
      if (reacting && SCommShortcodes.reactionFor(text.text, room) != null) {
        send();
      }
      return KeyEventResult.handled;
    }
    return null;
  }
}

/// The suggestion list, made short and keyboard-friendly like Discord's.
class _Suggestions<T extends Object> extends StatefulWidget {
  final List<T> options;
  final void Function(T) onSelected;
  final Widget child;

  const _Suggestions({
    required this.options,
    required this.onSelected,
    required this.child,
  });

  @override
  State<_Suggestions<T>> createState() => _SuggestionsState<T>();
}

class _SuggestionsState<T extends Object> extends State<_Suggestions<T>> {
  int _highlighted = 0;

  /// Whether Tab picked a row, so Enter surely means that one.
  bool _chosen = false;

  void take() {
    if (widget.options.isEmpty) return;
    widget.onSelected(
      widget.options[_highlighted.clamp(0, widget.options.length - 1)],
    );
  }

  @override
  void initState() {
    super.initState();
    SCommSuggestions._open = this;
  }

  @override
  void dispose() {
    if (SCommSuggestions._open == this) SCommSuggestions._open = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _highlighted = AutocompleteHighlightedOption.of(context);
    return ListTileTheme(
      data: const ListTileThemeData(
        dense: true,
        visualDensity: VisualDensity(horizontal: -2, vertical: -4),
        minVerticalPadding: 0,
        minLeadingWidth: 24,
        horizontalTitleGap: 10,
        contentPadding: EdgeInsets.symmetric(horizontal: 10),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 260),
        child: widget.child,
      ),
    );
  }
}

/// The message field's suggestions (`:emoji`, `@user`, `#room`, `/command`)
/// as a tight list like Discord's: short rows, small padding, and the row
/// the keyboard is on highlighted.
extension SCommCompactSuggestions on Widget {
  /// Makes the list's rows short and lets the keyboard take [options].
  Widget compactSCommSuggestions<T extends Object>(
    List<T> options,
    void Function(T) onSelected,
  ) => _Suggestions<T>(options: options, onSelected: onSelected, child: this);

  /// Highlights row [index] while the keyboard is on it.
  Widget sCommHighlight(BuildContext context, int index) {
    final highlighted = AutocompleteHighlightedOption.of(context) == index;
    if (!highlighted) return this;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Scrollable.ensureVisible(context);
      });
    }
    return ColoredBox(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: this,
    );
  }
}
