// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Lets Enter confirm a dialog (e.g. send the picked image) wherever the
/// keyboard focus is inside it, as on any desktop app. Escape still closes.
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

  @override
  Widget build(BuildContext context) {
    if (widget.onConfirm == null) return widget.child;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false):
            _confirm,
        const SingleActivator(
          LogicalKeyboardKey.numpadEnter,
          includeRepeats: false,
        ): _confirm,
      },
      child: Focus(autofocus: true, child: widget.child),
    );
  }
}
