// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:material_ui/material_ui.dart';

enum GoSecureReveal {
  hold('Hold', 'Press and hold a message to read it'),
  tap('Tap', 'Tap to read, tap again to scramble'),
  always('Always', 'Show messages as soon as they arrive');

  final String label;
  final String description;
  const GoSecureReveal(this.label, this.description);

  static GoSecureReveal get current =>
      values.firstWhereOrNull(
        (r) => r.name == SCommSettings.goSecureReveal.value,
      ) ??
      hold;
}

/// The colours of a sealed message.
class GoSecurePalette {
  final Color background;
  final Color letters;
  final Color dim;

  /// Letters while they are being decoded.
  final Color lamp;
  final bool glow;

  const GoSecurePalette({
    required this.background,
    required this.letters,
    required this.dim,
    required this.lamp,
    this.glow = false,
  });
}

enum GoSecureStyle {
  /// Black crackle paint and yellow lamps, like the machine itself.
  machine('Machine'),

  /// A typed signal form.
  paper('Signal form'),

  /// The chat's own bubbles.
  bubble('Bubble');

  final String label;
  const GoSecureStyle(this.label);

  static GoSecureStyle get current =>
      values.firstWhereOrNull(
        (s) => s.name == SCommSettings.goSecureStyle.value,
      ) ??
      machine;

  GoSecurePalette palette(Color bubbleText) => switch (this) {
    machine => const GoSecurePalette(
      background: Color(0xFF1B1A18),
      letters: Color(0xFFD9CDB0),
      dim: Color(0xFF9A8F78),
      lamp: Color(0xFFFFC94D),
      glow: true,
    ),
    paper => const GoSecurePalette(
      background: Color(0xFFEDE3C8),
      letters: Color(0xFF2E2A24),
      dim: Color(0xFF6F6450),
      lamp: Color(0xFFA3271C),
    ),
    bubble => GoSecurePalette(
      background: Colors.transparent,
      letters: bubbleText,
      dim: bubbleText.withAlpha(190),
      lamp: bubbleText,
    ),
  };
}

bool goSecureAnimates(BuildContext context) =>
    SCommSettings.goSecureAnimations.value &&
    !MediaQuery.disableAnimationsOf(context);
