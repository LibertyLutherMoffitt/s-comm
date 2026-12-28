// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/s_comm_version.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// The commit a Nix build was made from (nix/package.nix). Empty elsewhere.
const String sCommNixRev = String.fromEnvironment('SCOMM_NIX_REV');

/// How far a Nix build is behind the branch its flake follows.
class SCommNixUpdateCount {
  /// Built from a release tag, so following `stable`: newer releases.
  /// Otherwise following `s-comm`: newer commits.
  final bool releases;
  final int count;
  final String url;

  const SCommNixUpdateCount({
    required this.releases,
    required this.count,
    required this.url,
  });

  String get description => releases
      ? '$count newer s-comm release${count == 1 ? '' : 's'}. '
            'Update your flake input to get ${count == 1 ? 'it' : 'them'}.'
      : '$count new commit${count == 1 ? '' : 's'} on the s-comm branch. '
            'Update your flake input to get ${count == 1 ? 'it' : 'them'}.';
}

/// Nix manages s-comm's package, so instead of updating itself a Nix build
/// counts what it's missing: newer releases when it was built from a release
/// (the `stable` branch), newer commits when built from `s-comm`.
abstract class SCommNixUpdates {
  static const _checkEvery = Duration(hours: 6);
  static const _api =
      'https://api.github.com/repos/LibertyLutherMoffitt/s-comm';

  static final ValueNotifier<SCommNixUpdateCount?> count = ValueNotifier(null);
  static Timer? _timer;

  static bool get enabled =>
      sCommNixRev.isNotEmpty &&
      // Not Platform.isLinux, which throws on the web (Nix builds that too).
      PlatformInfos.isLinux &&
      Platform.resolvedExecutable.startsWith('/nix/store/');

  static void start() {
    if (!enabled || _timer != null) return;
    _timer = Timer.periodic(_checkEvery, (_) => _check());
    _check();
  }

  static Future<void> _check() async {
    if (!AppSettings.checkForUpdates.value) {
      count.value = null;
      return;
    }
    try {
      count.value = await countUpdates(sCommNixRev, _getJson);
    } catch (e, s) {
      Logs().w('Unable to count s-comm updates', e, s);
    }
  }

  static Future<Object?> _getJson(String path) async {
    final response = await http.get(
      Uri.parse('$_api$path'),
      headers: {'Accept': 'application/vnd.github+json'},
    );
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode} for $path');
    }
    return jsonDecode(response.body);
  }

  /// Counts the updates since [rev], reading GitHub's API with [getJson]
  /// (a path below the repository, or null for a 404).
  static Future<SCommNixUpdateCount?> countUpdates(
    String rev,
    Future<Object?> Function(String path) getJson,
  ) async {
    // Every unstable build adds a tag, so there can be more than one page.
    final pages = <Map<String, Object?>>[];
    for (var page = 1; page <= 10; page++) {
      final tags = (await getJson('/tags?per_page=100&page=$page')) as List?;
      if (tags == null) break;
      pages.addAll(tags.cast<Map<String, Object?>>());
      if (tags.length < 100) break;
    }
    final tags = pages
        .map(
          (tag) => (
            version: SCommVersion.tryParse(tag['name'] as String),
            sha: (tag['commit'] as Map<String, Object?>)['sha'] as String,
          ),
        )
        // Unstable builds are tags on s-comm, not releases on `stable`.
        .where((tag) => tag.version != null && !tag.version!.isUnstable)
        .toList();
    final built = tags.where((tag) => tag.sha == rev).firstOrNull;
    if (built != null) {
      final newer = tags.where((tag) => tag.version! > built.version!).length;
      return SCommNixUpdateCount(
        releases: true,
        count: newer,
        url: AppConfig.changelogUrl,
      );
    }

    final compare = await getJson('/compare/$rev...s-comm');
    if (compare is! Map<String, Object?>) return null;
    // `diverged` or `behind`: not built from s-comm (a fork or local branch).
    final status = compare['status'];
    if (status != 'ahead' && status != 'identical') return null;
    return SCommNixUpdateCount(
      releases: false,
      count: compare['ahead_by'] as int,
      url: compare['html_url'] as String,
    );
  }
}

/// A small icon with the number of updates a Nix build is missing. Shows
/// nothing when it's up to date or not a Nix build.
class SCommNixUpdatesIcon extends StatelessWidget {
  const SCommNixUpdatesIcon({super.key});

  @override
  Widget build(BuildContext context) {
    if (!SCommNixUpdates.enabled) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: SCommNixUpdates.count,
      builder: (context, updates, _) {
        if (updates == null || updates.count == 0) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: IconButton(
            tooltip: updates.description,
            onPressed: () => launchUrlString(updates.url),
            icon: Badge(
              label: Text('${updates.count}'),
              child: const Icon(Icons.system_update_alt_outlined),
            ),
          ),
        );
      },
    );
  }
}
