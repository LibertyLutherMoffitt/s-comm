// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/storage/storage_usage.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/size_string.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Settings > s-comm > Storage: which chats take up space on this device, and
/// a way to delete what was downloaded.
class SCommStoragePage extends StatefulWidget {
  /// Tests look at a folder of their own.
  @visibleForTesting
  static Future<StorageUsage> Function(List<Client> clients) measure =
      StorageUsage.measure;

  const SCommStoragePage({super.key});

  @override
  State<SCommStoragePage> createState() => _SCommStoragePageState();
}

class _SCommStoragePageState extends State<SCommStoragePage> {
  StorageUsage? _usage;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  Future<void> _measure() async {
    if (!mounted) return;
    try {
      final usage = await SCommStoragePage.measure(
        Matrix.of(context).widget.clients,
      );
      if (mounted) setState(() => _usage = usage);
    } catch (e, s) {
      Logs().w('Unable to measure the storage', e, s);
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _delete(String title, List<File> files, int bytes) async {
    final l10n = L10n.of(context);
    final answer = await showOkCancelAlertDialog(
      context: context,
      title: title,
      message:
          'This frees ${bytes.sizeString} on this device. The messages stay, '
          'and the pictures and files are downloaded again when you open '
          'them, as long as the homeserver still has them.',
      okLabel: l10n.delete,
      cancelLabel: l10n.cancel,
      isDestructive: true,
    );
    if (answer != OkCancelResult.ok || !mounted) return;
    await showFutureLoadingDialog(
      context: context,
      future: () => StorageUsage.delete(files),
    );
    await _measure();
  }

  @override
  Widget build(BuildContext context) {
    final usage = _usage;
    return Scaffold(
      appBar: AppBar(title: const Text('Storage')),
      body: usage == null
          ? Center(
              child: _error == null
                  ? const CircularProgressIndicator.adaptive()
                  : const Text('Unable to read the storage of this device'),
            )
          : MaxWidthBody(
              child: _UsageList(usage: usage, onDelete: _delete),
            ),
    );
  }
}

typedef _Delete = void Function(String question, List<File> files, int bytes);

class _UsageList extends StatelessWidget {
  final StorageUsage usage;
  final _Delete onDelete;

  const _UsageList({required this.usage, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final locals = MatrixLocals(L10n.of(context));
    final other = usage.other;
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.perm_media_outlined),
          title: const Text('Downloaded pictures and files'),
          subtitle: Text(usage.downloadedBytes.sizeString),
          trailing: usage.downloads.isEmpty
              ? null
              : TextButton(
                  onPressed: () => onDelete(
                    'Delete all downloads?',
                    usage.downloads,
                    usage.downloadedBytes,
                  ),
                  child: const Text('Delete all'),
                ),
        ),
        ListTile(
          leading: const Icon(Icons.storage_outlined),
          title: const Text('Messages and keys'),
          subtitle: Text(
            '${usage.databaseBytes.sizeString}. s-comm needs these, so they '
            "can't be deleted here.",
          ),
        ),
        Divider(color: Theme.of(context).dividerColor),
        if (usage.downloads.isEmpty)
          const ListTile(title: Text('Nothing downloaded on this device')),
        for (final chat in usage.chats)
          if (chat.room case final room?)
            _FilesTile(
              leading: Avatar(
                mxContent: room.avatar,
                name: room.sCommDisplayname(locals),
                client: room.client,
              ),
              name: room.sCommDisplayname(locals),
              stored: chat,
              onDelete: onDelete,
              question:
                  'Delete the downloads from ${room.sCommDisplayname(locals)}?',
            ),
        if (other.files.isNotEmpty)
          _FilesTile(
            leading: const CircleAvatar(child: Icon(Icons.more_horiz)),
            name: 'Everything else',
            detail:
                'Profile pictures, emojis, and files whose message is no '
                'longer on this device',
            stored: other,
            onDelete: onDelete,
            question: 'Delete everything else?',
          ),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Downloads are also deleted by themselves 30 days after they '
            'were saved.',
          ),
        ),
      ],
    );
  }
}

class _FilesTile extends StatelessWidget {
  final Widget leading;
  final String name;
  final String? detail;
  final StoredFiles stored;
  final String question;
  final _Delete onDelete;

  const _FilesTile({
    required this.leading,
    required this.name,
    this.detail,
    required this.stored,
    required this.question,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final StoredFiles(:files, :bytes) = stored;
    return ListTile(
      leading: leading,
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${bytes.sizeString}, ${files.length} '
        '${files.length == 1 ? 'file' : 'files'}'
        '${detail == null ? '' : '\n$detail'}',
      ),
      trailing: IconButton(
        tooltip: question,
        icon: const Icon(Icons.delete_outlined),
        onPressed: () => onDelete(question, files, bytes),
      ),
    );
  }
}
