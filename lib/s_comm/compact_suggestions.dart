// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// The message field's suggestions (`:emoji`, `@user`, `#room`, `/command`)
/// as a tight list like Discord's: short rows, small padding, and the row
/// the arrow keys are on highlighted.
extension SCommCompactSuggestions on Widget {
  /// Makes the list's rows short.
  Widget compactSCommSuggestions() => ListTileTheme(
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
      child: this,
    ),
  );

  /// Highlights row [index] while the arrow keys are on it.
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
