// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/s_comm_updates.dart';
import 'package:fluffychat/s_comm/s_comm_version.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// A newer s-comm release and the file for this platform.
class SCommRelease {
  final SCommVersion version;
  final String downloadUrl;
  final int size;

  const SCommRelease(this.version, this.downloadUrl, this.size);
}

/// Updates s-comm from its GitHub releases on Android, Windows and Linux
/// (outside Nix). A release build checks every few hours, downloads a newer
/// release on its own, and then offers to install it:
///
/// - Android hands the APK to the system installer, which asks to confirm.
/// - Windows runs the installer quietly and starts s-comm again.
/// - Linux swaps the unpacked release into the app's folder straight away,
///   so the new version starts next time; Restart starts it now.
///
/// When the update can't be done in place (a Linux folder we can't write, a
/// failed download), the banner links to the download instead.
abstract class SCommUpdater {
  static const _checkEvery = Duration(hours: 6);
  static const _dismissedKey = 'dismissed_update_version';
  static const _installedKey = 'top.ws42.scomm.installed_update_version';
  static const _androidChannel = MethodChannel('top.ws42.scomm/updates');

  static Timer? _timer;
  static bool _busy = false;

  static Future<void> start(BuildContext context) async {
    if (!AppSettings.checkForUpdates.value) return;
    final assetSuffix = SCommUpdates.assetSuffixForThisPlatform();
    if (assetSuffix == null) return;
    final current = SCommVersion.tryParse(sCommBuildVersion);
    if (current == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final l10n = L10n.of(context);

    if (PlatformInfos.isLinux) unawaited(_removeOldLinuxBundle());
    Future<void> check() => _check(messenger, l10n, current, assetSuffix);
    _timer ??= Timer.periodic(_checkEvery, (_) => check());
    await check();
  }

  static Future<void> _check(
    ScaffoldMessengerState messenger,
    L10n l10n,
    SCommVersion current,
    String assetSuffix,
  ) async {
    if (_busy || !AppSettings.checkForUpdates.value) return;
    final lastCheck = DateTime.tryParse(AppSettings.lastUpdateCheckDate.value);
    if (lastCheck != null &&
        DateTime.now().difference(lastCheck) < _checkEvery) {
      return;
    }
    _busy = true;
    try {
      await AppSettings.lastUpdateCheckDate.setItem(
        DateTime.now().toIso8601String(),
      );
      final release = await latestRelease(assetSuffix);
      if (release == null || !(release.version > current)) return;
      final version = release.version.toString();
      final store = await SharedPreferences.getInstance();
      final dismissed = store.getString(_dismissedKey) == version;
      // Linux: already swapped in, and only waits for a restart.
      if (store.getString(_installedKey) == version) {
        if (!dismissed) _showRestartBanner(messenger, version);
        return;
      }

      File? file;
      try {
        file = await _download(release, assetSuffix);
      } catch (e, s) {
        Logs().w('Unable to download the s-comm update', e, s);
      }

      if (file != null && PlatformInfos.isLinux) {
        if (await _installLinux(file)) {
          await store.setString(_installedKey, version);
          if (!dismissed) _showRestartBanner(messenger, version);
          return;
        }
        file = null;
      }
      if (dismissed) return;
      if (file == null) {
        _showDownloadBanner(messenger, l10n, release);
      } else {
        _showInstallBanner(messenger, version, file);
      }
    } catch (e, s) {
      Logs().w('Unable to check for updates', e, s);
    } finally {
      _busy = false;
    }
  }

  /// The newest release on GitHub, if it has a file for this platform.
  static Future<SCommRelease?> latestRelease(String assetSuffix) async {
    final response = await http.get(
      Uri.parse(AppConfig.latestReleaseApiUrl),
      headers: {'Accept': 'application/vnd.github+json'},
    );
    if (response.statusCode != 200) return null;
    final json = jsonDecode(response.body) as Map<String, Object?>;
    final version = SCommVersion.tryParse(json['tag_name'] as String);
    if (version == null) return null;
    for (final asset in (json['assets'] as List).cast<Map<String, Object?>>()) {
      final name = asset['name'] as String;
      if (name.startsWith('s-comm-') && name.endsWith(assetSuffix)) {
        return SCommRelease(
          version,
          asset['browser_download_url'] as String,
          asset['size'] as int,
        );
      }
    }
    return null;
  }

  /// Downloads the release, or reuses an earlier complete download.
  static Future<File> _download(SCommRelease release, String suffix) async {
    final dir = Directory(
      '${(await getTemporaryDirectory()).path}/s_comm_updates',
    );
    final file = File('${dir.path}/s-comm-${release.version}$suffix');
    if (await file.exists() && await file.length() == release.size) {
      return file;
    }
    // Only the newest download is kept.
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);

    final part = File('${file.path}.part');
    final client = http.Client();
    try {
      final response = await client.send(
        http.Request('GET', Uri.parse(release.downloadUrl)),
      );
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final sink = part.openWrite();
      try {
        await response.stream.pipe(sink);
      } finally {
        await sink.close();
      }
    } finally {
      client.close();
    }
    if (await part.length() != release.size) {
      await part.delete();
      throw const FileSystemException('Incomplete download');
    }
    return part.rename(file.path);
  }

  /// The files of an unpacked Linux release, so we never move or delete a
  /// folder that holds anything else.
  static bool _isLinuxBundle(Directory dir) {
    final exeName = Platform.resolvedExecutable.split('/').last;
    final names = dir.listSync().map((e) => e.path.split('/').last).toSet();
    return names.contains(exeName) &&
        names.contains('data') &&
        names.difference({exeName, 'data', 'lib'}).isEmpty;
  }

  static Directory get _linuxBundle => File(Platform.resolvedExecutable).parent;

  /// Puts the downloaded release in place of the running one. The running
  /// app keeps its open files, so this is safe until it restarts.
  static Future<bool> _installLinux(File tarball) async {
    final bundle = _linuxBundle;
    if (!_isLinuxBundle(bundle)) return false;
    final staging = Directory('${bundle.path}.update');
    final old = Directory('${bundle.path}.old');
    try {
      if (await staging.exists()) await staging.delete(recursive: true);
      await staging.create();
      final tar = await Process.run('tar', [
        '-xzf',
        tarball.path,
        '-C',
        staging.path,
      ]);
      if (tar.exitCode != 0 || !_isLinuxBundle(staging)) {
        throw FileSystemException('Unexpected release files', staging.path);
      }
      if (await old.exists()) await old.delete(recursive: true);
      await bundle.rename(old.path);
      try {
        await staging.rename(bundle.path);
      } catch (_) {
        await old.rename(bundle.path);
        rethrow;
      }
      await tarball.delete();
      return true;
    } catch (e, s) {
      Logs().w('Unable to install the s-comm update', e, s);
      if (await staging.exists()) await staging.delete(recursive: true);
      return false;
    }
  }

  static Future<void> _removeOldLinuxBundle() async {
    try {
      final old = Directory('${_linuxBundle.path}.old');
      if (await old.exists() && _isLinuxBundle(old)) {
        await old.delete(recursive: true);
      }
    } catch (e, s) {
      Logs().w('Unable to remove the previous s-comm version', e, s);
    }
  }

  static Future<void> _install(File file) async {
    if (PlatformInfos.isAndroid) {
      await _androidChannel.invokeMethod('installApk', {'path': file.path});
    } else if (PlatformInfos.isWindows) {
      // Inno Setup closes s-comm, updates it and, when run quietly, starts
      // it again (see windows/installer.iss).
      await Process.start(file.path, [
        '/SILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/CLOSEAPPLICATIONS',
      ], mode: ProcessStartMode.detached);
      exit(0);
    } else if (PlatformInfos.isLinux) {
      await _restartLinux();
    }
  }

  static Future<void> _restartLinux() async {
    await Process.start(
      Platform.resolvedExecutable,
      [],
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }

  /// Shown once after an update: what's new, without FluffyChat's
  /// donation plea.
  static void showUpdatedDialog(BuildContext context, String version) {
    final l10n = L10n.of(context);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        icon: Image.asset('assets/s-comm/logo.png', height: 96),
        title: Text(l10n.updateInstalled(version)),
        actions: [
          TextButton(
            onPressed: () => launchUrlString(AppConfig.changelogUrl),
            child: Text(l10n.changelog),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.close),
          ),
        ],
      ),
    );
  }

  static MaterialBanner _banner(
    ScaffoldMessengerState messenger,
    String version,
    String text,
    String actionLabel,
    FutureOr<void> Function() onAction,
  ) => MaterialBanner(
    leading: const Icon(Icons.system_update_outlined),
    content: Text(text),
    actions: [
      TextButton(
        onPressed: () async {
          messenger.hideCurrentMaterialBanner();
          final store = await SharedPreferences.getInstance();
          await store.setString(_dismissedKey, version);
        },
        child: const Text('Later'),
      ),
      TextButton(
        onPressed: () async {
          messenger.hideCurrentMaterialBanner();
          try {
            await onAction();
          } catch (e, s) {
            Logs().w('Unable to install the s-comm update', e, s);
            await launchUrlString(AppConfig.changelogUrl);
          }
        },
        child: Text(actionLabel),
      ),
    ],
  );

  static void _showInstallBanner(
    ScaffoldMessengerState messenger,
    String version,
    File file,
  ) => messenger.showMaterialBanner(
    _banner(
      messenger,
      version,
      's-comm $version is ready to install.',
      PlatformInfos.isWindows ? 'Restart and update' : 'Install',
      () => _install(file),
    ),
  );

  static void _showRestartBanner(
    ScaffoldMessengerState messenger,
    String version,
  ) => messenger.showMaterialBanner(
    _banner(
      messenger,
      version,
      's-comm $version is installed and starts next time.',
      'Restart now',
      _restartLinux,
    ),
  );

  static void _showDownloadBanner(
    ScaffoldMessengerState messenger,
    L10n l10n,
    SCommRelease release,
  ) => messenger.showMaterialBanner(
    _banner(
      messenger,
      release.version.toString(),
      l10n.updateAvailable(release.version.toString()),
      l10n.download,
      () => launchUrlString(release.downloadUrl),
    ),
  );
}
