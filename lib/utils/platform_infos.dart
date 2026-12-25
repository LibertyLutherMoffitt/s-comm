// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/s_comm_version.dart';
import 'package:fluffychat/s_comm/updater.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../config/app_config.dart';

abstract class PlatformInfos {
  static bool get isWeb => kIsWeb;
  static bool get isLinux => !kIsWeb && Platform.isLinux;
  static bool get isWindows => !kIsWeb && Platform.isWindows;
  static bool get isMacOS => !kIsWeb && Platform.isMacOS;
  static bool get isIOS => !kIsWeb && Platform.isIOS;
  static bool get isAndroid => !kIsWeb && Platform.isAndroid;

  static bool get isCupertinoStyle => isIOS || isMacOS;

  static bool get isMobile => isAndroid || isIOS;

  /// s-comm: also the web app in a phone's or tablet's browser, where typing
  /// means an on-screen keyboard.
  static bool get hasOnScreenKeyboard =>
      isMobile ||
      (kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS));

  /// For desktops which don't support ChachedNetworkImage yet
  static bool get isBetaDesktop => isWindows || isLinux;

  static bool get isDesktop => isLinux || isWindows || isMacOS;

  static bool get usesTouchscreen => !isMobile;

  // s-comm: Linux and Windows play videos through video_player_media_kit.
  static bool get supportsVideoPlayer => true;

  static bool get supportsCustomImageResizer =>
      PlatformInfos.isWeb || PlatformInfos.isMobile;

  /// Web could also record in theory but currently creates broken opus
  static bool get platformCanRecord => (isMobile || isMacOS);

  static bool get supportsAppLock => (isMobile || isMacOS);

  /// In a snap without the password-manager-service plug connected, any
  /// libsecret call aborts the whole process with an uncaught C++ exception.
  static final bool canUseSecureStorage = () {
    if (!isLinux || !Platform.environment.containsKey('SNAP')) return true;
    try {
      // Exit code 1 means "not connected", anything else keeps the old behavior.
      return Process.runSync('snapctl', [
            'is-connected',
            'password-manager-service',
          ]).exitCode !=
          1;
    } catch (_) {
      return true;
    }
  }();

  static String get appDisplayName =>
      '${AppSettings.applicationName.value} ${isWeb ? 'web' : Platform.operatingSystem}${kReleaseMode ? '' : 'Debug'}';

  static Future<String> getVersion() async {
    if (sCommBuildVersion.isNotEmpty) return sCommBuildVersion;
    var version = kIsWeb ? 'Web' : 'Unknown';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    return 'dev ($version)';
  }

  static Future<void> showDialog(BuildContext context) async {
    final l10n = L10n.of(context);
    final version = await PlatformInfos.getVersion();
    if (!context.mounted) return;
    showAboutDialog(
      context: context,
      children: [
        Text(l10n.versionWithNumber(version)),
        // s-comm: a dev build names its commit, with a link to it.
        if (sCommBuildVersion.isEmpty && sCommBuildCommit.isNotEmpty)
          TextButton.icon(
            onPressed: () => launchUrlString(
              '${AppConfig.sourceCodeUrl}/commit/$sCommBuildCommit',
            ),
            icon: const Icon(Icons.commit_outlined),
            label: Text(
              'Commit ${sCommBuildCommit.substring(0, sCommBuildCommit.length < 7 ? sCommBuildCommit.length : 7)}',
            ),
          ),
        if (SCommUpdater.supported) const SCommCheckForUpdatesButton(),
        // s-comm: the notice AGPL-3.0 section 5 asks for. The app icon is
        // s-comm's own (assets/s-comm/logo/), under the same licence.
        Text(
          's-comm is a modified version of $sCommBasedOn by Christian '
          'Kußowski and contributors, under the GNU AGPL 3.0 or later.',
        ),
        TextButton.icon(
          onPressed: () => launchUrlString(AppConfig.sourceCodeUrl),
          icon: const Icon(Icons.source_outlined),
          label: Text(l10n.sourceCode),
        ),
        Builder(
          builder: (innerContext) {
            return TextButton.icon(
              onPressed: () {
                context.go('/logs');
                Navigator.of(innerContext).pop();
              },
              icon: const Icon(Icons.list_outlined),
              label: Text(l10n.logs),
            );
          },
        ),
        Builder(
          builder: (innerContext) {
            return TextButton.icon(
              onPressed: () {
                context.go('/configs');
                Navigator.of(innerContext).pop();
              },
              icon: const Icon(Icons.settings_applications_outlined),
              label: Text(l10n.advancedConfigs),
            );
          },
        ),
      ],
      applicationIcon: ClipRRect(
        borderRadius: BorderRadius.circular(64),
        child: Image.asset(
          'assets/s-comm/logo.png', // s-comm: our logo
          width: 64,
          height: 64,
        ),
      ),
      applicationName: AppSettings.applicationName.value,
    );
  }
}
