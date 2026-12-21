// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:fluffychat/utils/platform_infos.dart';

abstract class SCommUpdates {
  /// The end of the release asset name for this platform, or null where
  /// s-comm doesn't update itself (web, Nix, Apple).
  static String? assetSuffixForThisPlatform() {
    if (PlatformInfos.isWindows) return '-windows-x64-setup.exe';
    if (PlatformInfos.isAndroid) return '.apk';
    if (PlatformInfos.isLinux) {
      // Nix manages its own packages: users update their flake instead.
      if (Platform.resolvedExecutable.startsWith('/nix/store/')) return null;
      // Platform.version ends in e.g. `on "linux_arm64"`. (Not dart:ffi's
      // Abi, which would break the web build.)
      return Platform.version.contains('linux_arm64')
          ? '-linux-arm64.tar.gz'
          : '-linux-x64.tar.gz';
    }
    return null;
  }
}
