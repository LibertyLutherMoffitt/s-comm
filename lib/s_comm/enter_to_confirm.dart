// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Lets Enter confirm a dialog (e.g. send the picked image) wherever the
/// keyboard focus is inside it, as on any desktop app. Escape still closes.
class EnterToConfirm extends StatelessWidget {
  final VoidCallback? onConfirm;
  final Widget child;

  const EnterToConfirm({
    super.key,
    required this.onConfirm,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final onConfirm = this.onConfirm;
    if (onConfirm == null) return child;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): onConfirm,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): onConfirm,
      },
      child: Focus(autofocus: true, child: child),
    );
  }
}
