// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/widgets.dart';

/// For FluffyChat's buttons: wraps without moving their code.
extension SCommRightClick on Widget {
  Widget onSCommRightClick(VoidCallback onTap) =>
      GestureDetector(onSecondaryTap: onTap, child: this);
}
