// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:fluffychat/utils/platform_infos.dart';
import 'package:matrix/matrix.dart';

/// Flutter on Linux ignores the desktop's font setting and falls back
/// through Roboto, Ubuntu, Cantarell, DejaVu Sans… so s-comm asks the
/// desktop for its default sans font at startup and uses that.
abstract class SCommSystemFont {
  static String? family;

  static Future<void> init() async {
    if (!PlatformInfos.isLinux) return;
    family = await _fromFontconfig() ?? await _fromGtk();
    Logs().v('System font: $family');
  }

  /// GTK desktops without fontconfig tools: `org.gnome.desktop.interface
  /// font-name`,
  /// e.g. `'Cantarell 11'`.
  static Future<String?> _fromGtk() async {
    try {
      final result = await Process.run('gsettings', [
        'get',
        'org.gnome.desktop.interface',
        'font-name',
      ]).timeout(const Duration(seconds: 2));
      if (result.exitCode != 0) return null;
      final value = (result.stdout as String).trim().replaceAll("'", '');
      final family = value.replaceFirst(RegExp(r'\s+[\d.]+$'), '').trim();
      return family.isEmpty ? null : family;
    } catch (_) {
      return null;
    }
  }

  /// fontconfig's sans-serif, which NixOS (Stylix too) and most desktops set.
  static Future<String?> _fromFontconfig() async {
    try {
      final result = await Process.run('fc-match', [
        '-f',
        '%{family[0]}',
        'sans-serif',
      ]).timeout(const Duration(seconds: 2));
      if (result.exitCode != 0) return null;
      final family = (result.stdout as String).trim();
      return family.isEmpty ? null : family;
    } catch (_) {
      return null;
    }
  }
}
