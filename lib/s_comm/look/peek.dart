// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A look at the Latin letters behind the runes, in the whole app: while F2
/// is held, or between two taps on [SCommPeekButton]. Not stored, so the app
/// always starts in runes.
abstract class SCommPeek {
  static const key = LogicalKeyboardKey.f2;

  static bool _held = false;
  static bool _toggled = false;

  static bool get active => _held || _toggled;
  static bool get toggled => _toggled;

  static void _set({bool? held, bool? toggled}) {
    final before = active;
    _held = held ?? _held;
    _toggled = toggled ?? _toggled;
    if (active != before) SCommSettings.lookChanges.value++;
  }

  static void toggle() => _set(toggled: !_toggled);

  /// The window lost the focus, so the key's release may never arrive.
  static void release() => _set(held: false);

  static void reset() => _set(held: false, toggled: false);

  /// For [HardwareKeyboard.addHandler], so it also works in dialogs and
  /// whatever has the focus.
  static bool onKey(KeyEvent event) {
    if (event.logicalKey != key) return false;
    if (event is KeyUpEvent) {
      if (!_held) return false;
      release();
      return true;
    }
    if (SCommLook.font != SCommFont.runic) return false;
    _set(held: true);
    return true;
  }
}

/// Switches between runes and Latin letters. Only there with the runic font.
class SCommPeekButton extends StatelessWidget {
  const SCommPeekButton({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SCommSettings.lookChanges,
    builder: (context, _, _) {
      if (SCommLook.font != SCommFont.runic) return const SizedBox.shrink();
      final label = SCommPeek.toggled ? 'Show runes' : 'Show Latin letters';
      return Tooltip(
        richMessage: TextSpan(
          text: PlatformInfos.isMobile ? label : '$label (or hold F2)',
          style: SCommLook.exactText,
        ),
        child: IconButton(
          isSelected: SCommPeek.toggled,
          icon: const Icon(Icons.visibility_outlined),
          selectedIcon: const Icon(Icons.visibility_off_outlined),
          onPressed: SCommPeek.toggle,
        ),
      );
    },
  );
}
