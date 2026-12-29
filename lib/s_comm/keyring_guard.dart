// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/system_l10n.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Keeps the database when the Linux keyring, which has its key, fails.
///
/// FluffyChat goes on without a key then, can't read the encrypted database,
/// and deletes it: you're signed out and lose this device's message keys, only
/// because the keyring wasn't running or was locked.
abstract class SCommKeyringGuard {
  static Future<void>? _asking;

  /// Shows a page until the user wants to try again, if [error] from the
  /// keyring would cost them a database. Otherwise returns false at once.
  static Future<bool> tryAgain(Object error) async {
    if (kIsWeb || !PlatformInfos.isLinux) return false;
    final database = encryptedDatabase(await getApplicationSupportDirectory());
    if (database == null) return false;
    // Every account reads the key at the same time: ask once for all.
    await (_asking ??= _ask(error, database).whenComplete(() {
      _asking = null;
    }));
    return true;
  }

  static Future<void> _ask(Object error, File database) async {
    final l10n = await sCommSystemL10n();
    final pressed = Completer<void>();
    runApp(
      SCommKeyringPage(
        l10n: l10n,
        error: error.toString(),
        path: database.path,
        onTryAgain: () {
          if (!pressed.isCompleted) pressed.complete();
        },
      ),
    );
    await pressed.future;
  }

  /// An encrypted database in [directory], if there is one. SQLCipher encrypts
  /// the header too, which is the same text in every other SQLite file.
  @visibleForTesting
  static File? encryptedDatabase(Directory directory) {
    if (!directory.existsSync()) return null;
    final header = ascii.encode('SQLite format 3\u0000');
    for (final file in directory.listSync().whereType<File>()) {
      if (!file.path.endsWith('.sqlite')) continue;
      final reader = file.openSync();
      try {
        final start = reader.readSync(header.length);
        if (start.isNotEmpty && !listEquals(start, header)) return file;
      } finally {
        reader.closeSync();
      }
    }
    return null;
  }
}

/// Stands in for the app, which can't start yet.
class SCommKeyringPage extends StatelessWidget {
  final L10n l10n;
  final String error;
  final String path;
  final VoidCallback onTryAgain;

  const SCommKeyringPage({
    required this.l10n,
    required this.error,
    required this.path,
    required this.onTryAgain,
    super.key,
  });

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.light(),
    darkTheme: ThemeData.dark(),
    home: Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                const Icon(Icons.key_off_outlined, size: 48),
                Text(
                  l10n.keyringUnavailableTitle,
                  style: const TextStyle(fontSize: 22),
                  textAlign: TextAlign.center,
                ),
                Text(l10n.keyringUnavailableBody),
                SelectableText(l10n.keyringUnavailableStartOver(path)),
                SelectableText(error, style: const TextStyle(fontSize: 12)),
                FilledButton(
                  autofocus: true,
                  onPressed: onTryAgain,
                  child: Text(l10n.tryAgain),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
