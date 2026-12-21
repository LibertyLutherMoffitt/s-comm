// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Lets Enter confirm a dialog (e.g. send the picked image), also from its
/// text field, as on any desktop app. Escape still closes.
/// A held or repeated Enter confirms once: further presses wait until the
/// first has finished, so files aren't sent twice.
class EnterToConfirm extends StatefulWidget {
  final Future<void> Function()? onConfirm;
  final Widget child;

  const EnterToConfirm({
    super.key,
    required this.onConfirm,
    required this.child,
  });

  @override
  State<EnterToConfirm> createState() => _EnterToConfirmState();
}

class _EnterToConfirmState extends State<EnterToConfirm> {
  bool _busy = false;

  Future<void> _confirm() async {
    final onConfirm = widget.onConfirm;
    if (_busy || onConfirm == null) return;
    _busy = true;
    try {
      await onConfirm();
    } finally {
      if (mounted) _busy = false;
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event is! KeyDownEvent ||
        (event.logicalKey != LogicalKeyboardKey.enter &&
            event.logicalKey != LogicalKeyboardKey.numpadEnter) ||
        keyboard.isShiftPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    // A button or switch reached with Tab, such as Cancel, takes its own
    // Enter.
    final focus = FocusManager.instance.primaryFocus;
    final typing =
        focus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (focus != node && !typing) return KeyEventResult.ignored;
    _confirm();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onConfirm == null) return widget.child;
    return Focus(autofocus: true, onKeyEvent: _onKey, child: widget.child);
  }
}
