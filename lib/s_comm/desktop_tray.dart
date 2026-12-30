// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

/// Desktop s-comm (Linux and Windows) keeps running in the tray when its
/// window is closed, so notifications keep coming. The tray icon opens it
/// again, and its menu quits. `s-comm --background` starts it in the tray
/// with no window. Settings > s-comm turns this off, and closing then quits.
abstract final class SCommTray {
  static bool get _supported =>
      PlatformInfos.isLinux || PlatformInfos.isWindows;

  static final _listener = _Listener();
  static bool _trayShown = false;

  /// Called once at start, with the command line's arguments.
  static Future<void> init(List<String> args) async {
    if (!_supported) return;
    try {
      await windowManager.ensureInitialized();
      windowManager.addListener(_listener);
      trayManager.addListener(_listener);
      await apply();
    } catch (e, s) {
      Logs().w('s-comm: no tray', e, s);
    }
  }

  /// Follows the setting: a tray icon, and closing hides the window.
  static Future<void> apply() async {
    if (!_supported) return;
    final enabled = SCommSettings.runInBackground.value;
    await windowManager.setPreventClose(enabled);
    if (enabled && !_trayShown) {
      await trayManager.setIcon(
        PlatformInfos.isWindows
            ? 'assets/s-comm/logo/s-comm-tray.ico'
            : 'assets/s-comm/logo/png/s-comm-tray-64.png',
      );
      // Linux has no tray tooltip: tray_manager throws there, which used
      // to stop the menu below from being set.
      if (PlatformInfos.isWindows) await trayManager.setToolTip('s-comm');
      await trayManager.setContextMenu(
        Menu(
          items: [
            MenuItem(key: _open, label: 'Open s-comm'),
            MenuItem.separator(),
            MenuItem(key: _quit, label: 'Quit s-comm'),
          ],
        ),
      );
      _trayShown = true;
    } else if (!enabled && _trayShown) {
      await trayManager.destroy();
      _trayShown = false;
    }
  }

  static const _open = 'open';
  static const _quit = 'quit';

  static Future<void> _show() async {
    await windowManager.show();
    await windowManager.focus();
  }

  static Future<void> _quitApp() async {
    await windowManager.setPreventClose(false);
    if (_trayShown) await trayManager.destroy();
    await windowManager.destroy();
  }

  /// Whether this platform gets an Exit in the account and settings menu:
  /// desktop, where s-comm stays in the tray, and Android, where it stays
  /// in memory. A browser tab is closed by the browser.
  static bool get canExit => _supported || PlatformInfos.isAndroid;

  /// Quits s-comm altogether, the tray and anything left running included.
  /// Android notifications still come, as they wake s-comm on their own.
  static Future<void> exitApp() async {
    if (_supported) {
      try {
        await _quitApp();
        return;
      } catch (e, s) {
        Logs().w('s-comm: could not close the window', e, s);
      }
    } else if (PlatformInfos.isAndroid) {
      await SystemNavigator.pop();
    }
    exit(0);
  }
}

class _Listener with WindowListener, TrayListener {
  @override
  void onWindowClose() => SCommSettings.runInBackground.value
      ? windowManager.hide()
      : windowManager.destroy();

  @override
  void onTrayIconMouseDown() => SCommTray._show();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case SCommTray._open:
        SCommTray._show();
      case SCommTray._quit:
        SCommTray._quitApp();
    }
  }
}

/// The setting, for Settings > s-comm (desktop only).
class SCommTraySettings extends StatelessWidget {
  const SCommTraySettings({super.key});

  @override
  Widget build(BuildContext context) {
    if (!SCommTray._supported) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: SCommSettings.changes,
      builder: (context, _, _) => SwitchListTile.adaptive(
        value: SCommSettings.runInBackground.value,
        title: const Text('Keep running in the tray'),
        subtitle: const Text(
          'Closing the window leaves s-comm in the tray, so notifications '
          'keep coming. Start it with s-comm --background to open it there.',
        ),
        onChanged: (value) async {
          await SCommSettings.runInBackground.setItem(value);
          await SCommTray.apply();
        },
      ),
    );
  }
}
