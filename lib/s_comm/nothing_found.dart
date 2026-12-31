// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:material_ui/material_ui.dart';

/// For FluffyChat's lists: wraps without moving their code.
extension SCommNothingFound on Widget {
  /// Says so instead of showing an empty box.
  Widget orSCommNothingFound(bool isEmpty) => !isEmpty
      ? this
      : Builder(
          builder: (context) =>
              Center(child: Text(L10n.of(context).nothingFound)),
        );
}
