// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/linux_bundle.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/s_comm_updates.dart';
import 'package:fluffychat/s_comm/s_comm_version.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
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

  /// The file's SHA-256 in hex, when GitHub says.
  final String? sha256;

  const SCommRelease(this.version, this.downloadUrl, this.size, [this.sha256]);
}

/// What the banner says, and its button.
class _Offer {
  final String version;
  final String text;

  /// Null while there's nothing to press: the update is on its way.
  final String? actionLabel;
  final Future<void> Function()? onAction;

  const _Offer(this.version, this.text, [this.actionLabel, this.onAction]);
}

/// Updates s-comm from its GitHub releases on Android, Windows and Linux
/// (outside Nix). A release build checks when it starts and every few hours,
/// downloads a newer release on its own, and then offers to install it:
///
/// - Android installs it over itself (SCommInstaller.kt). From Android 12
///   that needs no further questions; before, the system asks to confirm.
///   On mobile data it asks before downloading.
/// - Windows runs the installer quietly and starts s-comm again.
/// - Linux swaps the unpacked release into the app's folder straight away,
///   so the new version starts next time; Restart starts it now.
///
/// When the update can't be done in place (a Linux folder we can't write, a
/// failed download), the banner links to the download instead.
///
/// With "Get unstable updates" on ([SCommSettings.unstableUpdates]), it also
/// takes unstable builds: pre-releases of big changes nobody has tested on
/// Android yet, like 0.2.1-unstable.3. Turned off again, an unstable build
/// stays until the next release, which is newer: Android can't go back to a
/// lower version.
abstract class SCommUpdater {
  static const _checkEvery = Duration(hours: 6);
  static const _retryAfter = Duration(minutes: 30);

  /// How often to see whether a check is due: timers stop while a phone
  /// sleeps, so one of [_checkEvery] would run late.
  static const _tick = Duration(minutes: 10);

  /// Without this, a connection that goes quiet would block updates until
  /// the app restarts.
  static const _stallTimeout = Duration(seconds: 60);
  static const _dismissedKey = 'dismissed_update_version';
  static const _androidChannel = MethodChannel('top.ws42.scomm/updates');

  static Timer? _timer;
  static AppLifecycleListener? _lifecycle;
  static ScaffoldMessengerState? _messenger;
  static L10n? _l10n;
  static DateTime? _nextCheck;
  static bool _busy = false;

  /// Asked for while a check ran: look again once it's done.
  static bool _checkAgain = false;
  static Future<File?>? _downloading;

  /// What to offer; null hides the banner. There's only ever one banner, and
  /// it follows this, so it can't offer a release that a newer one replaced.
  static final _offer = ValueNotifier<_Offer?>(null);

  /// Our banner waits for a frame, or behind another banner.
  static bool _bannerQueued = false;

  static var _bundle = SCommLinuxBundle(Platform.resolvedExecutable);

  /// Linux: the version that's in the app's folder but not running yet.
  static SCommVersion? _waitingForRestart;

  static String? _testVersion;
  static SCommVersion? get _current =>
      SCommVersion.tryParse(_testVersion ?? sCommBuildVersion);

  static String? _testPlatform;
  static bool get _isAndroid => _testPlatform == null
      ? PlatformInfos.isAndroid
      : _testPlatform == 'android';
  static bool get _isWindows => _testPlatform == null
      ? PlatformInfos.isWindows
      : _testPlatform == 'windows';
  static bool get _isLinux =>
      _testPlatform == null ? PlatformInfos.isLinux : _testPlatform == 'linux';
  static String? get _assetSuffix => switch (_testPlatform) {
    null => SCommUpdates.assetSuffixForThisPlatform(),
    'android' => '.apk',
    'windows' => '-windows-x64-setup.exe',
    _ => '-linux-x64.tar.gz',
  };

  /// Whether this build updates itself: only releases do, where they can.
  static bool get supported => _current != null && _assetSuffix != null;

  static Future<void> start(BuildContext context) async {
    if (!supported) return;
    _messenger = ScaffoldMessenger.of(context);
    _l10n = L10n.of(context);
    if (_timer != null) return;

    _timer = Timer.periodic(_tick, (_) => _checkIfDue());
    _lifecycle ??= AppLifecycleListener(onResume: _checkIfDue);
    if (_isLinux) await _bundle.removeOld();
    await _checkIfDue();
  }

  static Future<void> _checkIfDue() async {
    if (!AppSettings.checkForUpdates.value) return;
    final next = _nextCheck;
    if (next != null && DateTime.now().isBefore(next)) return;
    // Android freezes apps in the background, downloads included.
    final state = WidgetsBinding.instance.lifecycleState;
    if (_isAndroid && state != null && state != AppLifecycleState.resumed) {
      return;
    }
    await check();
  }

  /// Looks for a newer release and offers it. [byUser] also offers one that
  /// was put off with Later. Says how it went, or null if a check is running.
  static Future<String?> check({bool byUser = false}) async {
    final current = _current;
    final suffix = _assetSuffix;
    if (current == null || suffix == null) return null;
    if (_busy) {
      if (byUser) _checkAgain = true;
      return null;
    }
    _busy = true;
    // The audio player clears all banners, waiting ones too, so ask again.
    _bannerQueued = false;
    try {
      final release = await latestRelease(
        suffix,
        unstable: SCommSettings.unstableUpdates.value,
      );
      final now = DateTime.now();
      _nextCheck = now.add(_checkEvery);
      await AppSettings.lastUpdateCheckDate.setItem(now.toIso8601String());
      // Unstable updates may have been turned off while it ran.
      if (release == null ||
          !_wanted(release) ||
          !(release.version > current)) {
        await _deleteDownloads();
        return 's-comm $current is up to date.';
      }
      await _offerRelease(release, suffix, byUser);
      return 's-comm ${release.version} is available.';
    } catch (e, s) {
      Logs().w('Unable to check for updates', e, s);
      _nextCheck = DateTime.now().add(_retryAfter);
      return 'Unable to check for updates.';
    } finally {
      _busy = false;
      if (_checkAgain) {
        _checkAgain = false;
        unawaited(check(byUser: true));
      }
    }
  }

  /// Whether to offer [release]: an unstable build only while unstable
  /// updates are on, which can change while it downloads.
  static bool _wanted(SCommRelease release) =>
      !release.version.isUnstable || SCommSettings.unstableUpdates.value;

  /// Takes back the offer of an unstable build after unstable updates were
  /// turned off.
  static Future<void> _withdraw() async {
    final messenger = _messenger;
    if (messenger != null && messenger.mounted) {
      _hide(messenger);
    } else {
      _offer.value = null;
    }
    await _deleteDownloads();
  }

  static Future<void> _offerRelease(
    SCommRelease release,
    String suffix,
    bool byUser,
  ) async {
    final version = release.version.toString();
    final store = await SharedPreferences.getInstance();
    final dismissed = !byUser && store.getString(_dismissedKey) == version;

    if (_isLinux) {
      // Installs even when put off: it changes nothing until a restart.
      if (_waitingForRestart != release.version) {
        final file = await _tryDownload(release, suffix);
        if (!_wanted(release)) return _withdraw();
        if (file == null || !await _bundle.install(file)) {
          if (!dismissed) _show(_downloadOffer(release));
          return;
        }
        _waitingForRestart = release.version;
        await _deleteDownloads();
      }
      if (!dismissed) {
        _show(
          _Offer(
            version,
            's-comm $version is installed and starts next time.',
            'Restart now',
            _restartLinux,
          ),
        );
      }
      return;
    }

    if (dismissed) return;
    if (!await _isDownloaded(release, suffix) && await _isMetered()) {
      final megabytes = (release.size / 1000000).round();
      _show(
        _Offer(
          version,
          's-comm $version is available ($megabytes MB).',
          'Download',
          () => _downloadAndOffer(release, suffix),
        ),
      );
      return;
    }
    await _downloadAndOffer(release, suffix, quietly: !byUser);
  }

  static Future<void> _downloadAndOffer(
    SCommRelease release,
    String suffix, {
    bool quietly = false,
  }) async {
    final version = release.version.toString();
    if (!quietly) _show(_Offer(version, 'Downloading s-comm $version…'));
    final file = await _tryDownload(release, suffix);
    if (!_wanted(release)) return _withdraw();
    _show(
      file == null
          ? _downloadOffer(release)
          : _Offer(
              version,
              's-comm $version is ready to install.',
              _isWindows ? 'Restart and update' : 'Install',
              () => _install(version, file),
            ),
    );
  }

  static _Offer _downloadOffer(SCommRelease release) {
    final version = release.version.toString();
    return _Offer(
      version,
      _l10n?.updateAvailable(version) ?? 's-comm $version is available.',
      _l10n?.download ?? 'Download',
      () => launchUrlString(release.downloadUrl),
    );
  }

  /// Whether the connection is paid for by the megabyte. Only Android says.
  static Future<bool> _isMetered() async {
    if (!_isAndroid) return false;
    try {
      return await _androidChannel.invokeMethod<bool>('isMetered') ?? false;
    } catch (e, s) {
      Logs().w('Unable to tell whether the connection is metered', e, s);
      return true;
    }
  }

  /// Every release, unstable builds included, newest first.
  static final _releasesApiUrl = AppConfig.latestReleaseApiUrl.replaceFirst(
    RegExp(r'/latest$'),
    '',
  );

  /// The newest release on GitHub that has a file for this platform, or with
  /// [unstable] the newest release or unstable build. Throws when GitHub
  /// can't be reached.
  static Future<SCommRelease?> latestRelease(
    String assetSuffix, {
    bool unstable = false,
  }) async {
    final response = await http
        .get(
          Uri.parse(
            unstable
                ? '$_releasesApiUrl?per_page=30'
                : AppConfig.latestReleaseApiUrl,
          ),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(_stallTimeout);
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}');
    }
    final json = jsonDecode(response.body);
    if (!unstable) {
      return _releaseOf(json as Map<String, Object?>, assetSuffix);
    }
    SCommRelease? newest;
    for (final entry in (json as List).cast<Map<String, Object?>>()) {
      if (entry['draft'] == true) continue;
      final release = _releaseOf(entry, assetSuffix);
      if (release == null) continue;
      if (newest == null || release.version > newest.version) newest = release;
    }
    return newest;
  }

  static SCommRelease? _releaseOf(
    Map<String, Object?> json,
    String assetSuffix,
  ) {
    final version = SCommVersion.tryParse(json['tag_name'] as String);
    if (version == null) return null;
    for (final asset in (json['assets'] as List).cast<Map<String, Object?>>()) {
      final name = asset['name'] as String;
      if (name.startsWith('s-comm-') && name.endsWith(assetSuffix)) {
        final digest = asset['digest'];
        return SCommRelease(
          version,
          asset['browser_download_url'] as String,
          asset['size'] as int,
          digest is String && digest.startsWith('sha256:')
              ? digest.substring('sha256:'.length).toLowerCase()
              : null,
        );
      }
    }
    return null;
  }

  /// Turns unstable updates on or off. On, looks for one soon (where
  /// update checks are on). Off, takes back an unstable build that's waiting
  /// to be installed; on Linux it's in the app's folder already, and starts
  /// next time.
  static Future<void> setUnstableUpdates(bool on) async {
    await SCommSettings.unstableUpdates.setItem(on);
    _nextCheck = null;
    if (on) {
      if (AppSettings.checkForUpdates.value) unawaited(check(byUser: true));
      return;
    }
    final offered = SCommVersion.tryParse(_offer.value?.version ?? '');
    if (offered == null || !offered.isUnstable) return;
    // A download that's still running is dropped when it ends.
    if (_downloading == null && !_isLinux) return _withdraw();
    final messenger = _messenger;
    if (messenger != null && messenger.mounted) {
      _hide(messenger);
    } else {
      _offer.value = null;
    }
  }

  /// In the app's own cache (Android's cacheDir, ~/.cache on Linux). Never the
  /// temporary folder: on Linux that's /tmp, where anybody on the computer
  /// could put a file for s-comm to install.
  static Future<Directory> _downloads() async => Directory(
    '${(await getApplicationCacheDirectory()).path}/s_comm_updates',
  );

  static Future<void> _deleteDownloads() async {
    try {
      final dir = await _downloads();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e, s) {
      Logs().w('Unable to delete old updates', e, s);
    }
  }

  static Future<File> _fileOf(SCommRelease release, String suffix) async =>
      File('${(await _downloads()).path}/s-comm-${release.version}$suffix');

  /// Checked again each time, as the file may have waited there for days.
  static Future<bool> _isDownloaded(SCommRelease release, String suffix) async {
    final file = await _fileOf(release, suffix);
    return await file.exists() &&
        await file.length() == release.size &&
        await _hasDigest(file, release.sha256);
  }

  /// One at a time: a check and the banner's button could otherwise write the
  /// same file at once. The second one then finds the file complete.
  static Future<File?> _tryDownload(SCommRelease release, String suffix) async {
    while (_downloading != null) {
      await _downloading;
    }
    final downloading = _downloading = _downloadWithRetries(release, suffix);
    try {
      return await downloading;
    } finally {
      _downloading = null;
    }
  }

  static Future<File?> _downloadWithRetries(
    SCommRelease release,
    String suffix,
  ) async {
    // A second try goes on where the first one stopped.
    for (var attempt = 1; ; attempt++) {
      try {
        return await download(release, suffix);
      } catch (e, s) {
        Logs().w('Unable to download the s-comm update', e, s);
        if (attempt == 3) {
          _nextCheck = DateTime.now().add(_retryAfter);
          return null;
        }
      }
    }
  }

  /// Downloads the release, goes on with an interrupted download, or reuses
  /// a complete one.
  @visibleForTesting
  static Future<File> download(SCommRelease release, String suffix) async {
    final file = await _fileOf(release, suffix);
    if (await _isDownloaded(release, suffix)) return file;

    final part = File('${file.path}.part');
    var offset = await part.exists() ? await part.length() : 0;
    if (offset == 0 || offset > release.size) {
      // Only the newest download is kept.
      await _deleteDownloads();
      await file.parent.create(recursive: true);
      offset = 0;
    }

    if (offset < release.size) {
      final client = http.Client();
      try {
        final request = http.Request('GET', Uri.parse(release.downloadUrl));
        if (offset > 0) request.headers['Range'] = 'bytes=$offset-';
        final response = await client.send(request).timeout(_stallTimeout);
        if (response.statusCode != 200 && response.statusCode != 206) {
          throw HttpException('HTTP ${response.statusCode}');
        }
        // 200: the server sends all of it again.
        final sink = part.openWrite(
          mode: response.statusCode == 206
              ? FileMode.writeOnlyAppend
              : FileMode.writeOnly,
        );
        try {
          await sink.addStream(response.stream.timeout(_stallTimeout));
        } finally {
          await sink.close();
        }
      } finally {
        client.close();
      }
    }

    final length = await part.length();
    if (length < release.size) {
      throw const FileSystemException('Incomplete download');
    }
    if (length > release.size || !await _hasDigest(part, release.sha256)) {
      await part.delete();
      throw const FileSystemException('Damaged download');
    }
    return part.rename(file.path);
  }

  static Future<bool> _hasDigest(File file, String? expected) async =>
      // In its own isolate, as the APK would keep the app busy for a while.
      expected == null || await compute(_sha256Of, file.path) == expected;

  static Future<String> _sha256Of(String path) async =>
      (await sha256.bind(File(path).openRead()).first).toString();

  static Future<void> _install(String version, File file) async {
    // The system may clear the cache while the banner waits.
    if (!await file.exists()) {
      _nextCheck = null;
      throw FileSystemException('The update is gone', file.path);
    }
    if (_isAndroid) {
      _show(
        _Offer(version, 'Installing s-comm $version. It closes when done.'),
      );
      try {
        // Doesn't return when it works: Android ends the app to replace it.
        await _androidChannel.invokeMethod('installApk', {'path': file.path});
      } on PlatformException catch (e) {
        if (e.code != 'aborted') rethrow;
      }
      // The system is asking, or the user said no there: leave the button.
      _show(
        _Offer(
          version,
          's-comm $version is ready to install.',
          'Install',
          () => _install(version, file),
        ),
      );
    } else if (_isWindows) {
      // Inno Setup closes s-comm, updates it and, when run quietly, starts
      // it again (see windows/installer.iss).
      await Process.start(file.path, [
        '/SILENT',
        '/SUPPRESSMSGBOXES',
        '/NORESTART',
        '/CLOSEAPPLICATIONS',
      ], mode: ProcessStartMode.detached);
      exit(0);
    }
  }

  static Future<void> _restartLinux() async {
    await _bundle.startAfter(pid);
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

  static void _show(_Offer offer) {
    _offer.value = offer;
    final messenger = _messenger;
    if (messenger == null || !messenger.mounted) return;
    if (_BannerText.shown > 0 || _bannerQueued) return;
    _bannerQueued = true;
    messenger.showMaterialBanner(
      MaterialBanner(
        leading: const Icon(Icons.system_update_outlined),
        content: _BannerText(_offer),
        actions: [
          _BannerButton(_offer, (_) => 'Later', _putOff),
          _BannerButton(_offer, (offer) => offer.actionLabel!, _act),
        ],
      ),
    );
  }

  static Future<void> _putOff(
    ScaffoldMessengerState messenger,
    _Offer offer,
  ) async {
    _hide(messenger);
    final store = await SharedPreferences.getInstance();
    await store.setString(_dismissedKey, offer.version);
  }

  static Future<void> _act(
    ScaffoldMessengerState messenger,
    _Offer offer,
  ) async {
    // Without its buttons, so it can't be pressed twice.
    final pressed = _offer.value = _Offer(offer.version, offer.text);
    try {
      await offer.onAction!();
      // Unless the action has something new to say.
      if (_offer.value == pressed) _hide(messenger);
    } catch (e, s) {
      Logs().w('Unable to install the s-comm update', e, s);
      _hide(messenger);
      await launchUrlString(AppConfig.changelogUrl);
    }
  }

  static void _hide(ScaffoldMessengerState messenger) {
    _offer.value = null;
    // Not one of the audio player's, when it took our banner's place.
    if (_BannerText.shown > 0) messenger.removeCurrentMaterialBanner();
  }

  /// Forgets everything, as if the app had just started.
  @visibleForTesting
  static void resetForTest({
    SCommLinuxBundle? bundle,
    String? version,
    String? platform,
  }) {
    _testPlatform = platform;
    _timer?.cancel();
    _timer = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    _messenger = null;
    _nextCheck = null;
    _busy = false;
    _checkAgain = false;
    _downloading = null;
    _bannerQueued = false;
    _offer.value = null;
    _waitingForRestart = null;
    if (bundle != null) _bundle = bundle;
    _testVersion = version;
  }
}

class _BannerText extends StatefulWidget {
  /// How many are on screen: none while the banner waits behind another one.
  static int shown = 0;

  final ValueListenable<_Offer?> offer;

  const _BannerText(this.offer);

  @override
  State<_BannerText> createState() => _BannerTextState();
}

class _BannerTextState extends State<_BannerText> {
  @override
  void initState() {
    super.initState();
    _BannerText.shown++;
    SCommUpdater._bannerQueued = false;
    // It waited behind another banner, and was answered elsewhere since.
    if (widget.offer.value == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).removeCurrentMaterialBanner();
      });
    }
  }

  @override
  void dispose() {
    _BannerText.shown--;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.offer,
    builder: (_, offer, _) => Text(offer?.text ?? ''),
  );
}

class _BannerButton extends StatelessWidget {
  final ValueListenable<_Offer?> offer;
  final String Function(_Offer) label;
  final void Function(ScaffoldMessengerState, _Offer) onPressed;

  const _BannerButton(this.offer, this.label, this.onPressed);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: offer,
    builder: (context, offer, _) {
      if (offer == null || offer.actionLabel == null) {
        return const SizedBox.shrink();
      }
      return TextButton(
        onPressed: () => onPressed(ScaffoldMessenger.of(context), offer),
        child: Text(label(offer)),
      );
    },
  );
}

/// For the About dialog: looks for an update now, and says what it found.
class SCommCheckForUpdatesButton extends StatefulWidget {
  const SCommCheckForUpdatesButton({super.key});

  @override
  State<SCommCheckForUpdatesButton> createState() =>
      _SCommCheckForUpdatesButtonState();
}

class _SCommCheckForUpdatesButtonState
    extends State<SCommCheckForUpdatesButton> {
  static const _label = 'Check for updates';
  String _text = _label;
  bool _checking = false;

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _text = 'Checking for updates…';
    });
    final result = await SCommUpdater.check(byUser: true);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _text = result ?? 'Already checking for updates.';
    });
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: _checking ? null : _check,
    icon: const Icon(Icons.system_update_outlined),
    label: Text(_text),
  );
}

/// For Settings: looks for an update now and says what it found. When an
/// update is ready, its button installs it, as the banner's does.
class SCommUpdateTile extends StatefulWidget {
  const SCommUpdateTile({super.key});

  @override
  State<SCommUpdateTile> createState() => _SCommUpdateTileState();
}

class _SCommUpdateTileState extends State<SCommUpdateTile> {
  bool _checking = false;
  String? _result;

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _result = null;
    });
    final result = await SCommUpdater.check(byUser: true);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = result ?? 'Already checking for updates.';
    });
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SCommUpdater._offer,
    builder: (context, offer, _) {
      final actionLabel = offer?.actionLabel;
      return ListTile(
        leading: const Icon(Icons.system_update_outlined),
        title: const Text('Check for updates'),
        subtitle: Text(
          offer?.text ??
              (_checking ? 'Checking for updates…' : null) ??
              _result ??
              's-comm ${SCommUpdater._current}',
        ),
        trailing: offer != null && actionLabel != null
            ? FilledButton.tonal(
                onPressed: () =>
                    SCommUpdater._act(ScaffoldMessenger.of(context), offer),
                child: Text(actionLabel),
              )
            : _checking
            ? const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              )
            : null,
        onTap: _checking ? null : _check,
      );
    },
  );
}

/// For Settings, under [SCommUpdateTile]: whether to also get the unstable
/// builds, pre-releases of big changes. Off by default.
class SCommUnstableUpdatesTile extends StatefulWidget {
  const SCommUnstableUpdatesTile({super.key});

  @override
  State<SCommUnstableUpdatesTile> createState() =>
      _SCommUnstableUpdatesTileState();
}

class _SCommUnstableUpdatesTileState extends State<SCommUnstableUpdatesTile> {
  Future<void> _set(bool on) async {
    await SCommUpdater.setUnstableUpdates(on);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final on = SCommSettings.unstableUpdates.value;
    final current = SCommUpdater._current;
    return SwitchListTile.adaptive(
      secondary: const Icon(Icons.science_outlined),
      value: on,
      title: const Text('Get unstable updates'),
      subtitle: Text(
        !on && current != null && current.isUnstable
            ? 'This unstable build stays until the next release.'
            : "Test builds of big changes, before they're released.",
      ),
      onChanged: _set,
    );
  }
}
