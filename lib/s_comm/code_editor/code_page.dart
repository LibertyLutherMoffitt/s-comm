// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/code_editor/code_connection.dart';
import 'package:fluffychat/s_comm/code_editor/code_editor.dart';
import 'package:fluffychat/s_comm/code_editor/shared_text.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// A file that everyone in a chat can edit at once. It's a test for code
/// rooms: there is one file per chat, and it isn't saved.
class CodePage extends StatefulWidget {
  const CodePage({super.key, required this.roomId});

  final String roomId;

  @override
  State<CodePage> createState() => _CodePageState();
}

class _CodePageState extends State<CodePage> {
  /// The files stay as they are until s-comm is closed.
  static final _files = Expando<Map<String, SharedText>>();

  CodeConnection? _connection;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_connection != null) return;
    final client = Matrix.of(context).client;
    final room = client.getRoomById(RoomId(widget.roomId));
    if (room == null || !_canShareCode(room)) return;
    final files = _files[client] ??= {};
    _connection = CodeConnection(
      room,
      files[room.id] ??= SharedText(),
      language: 'dart',
    );
  }

  @override
  void dispose() {
    _connection?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connection = _connection;
    final leading = BackButton(
      onPressed: () => context.go('/rooms/${widget.roomId}'),
    );
    if (connection == null) {
      return Scaffold(
        appBar: AppBar(leading: leading, title: const Text('Shared code')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Shared code only works in encrypted chats that you are in.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        leading: leading,
        title: ListenableBuilder(
          listenable: Listenable.merge([
            connection.session,
            connection.isConnected,
          ]),
          builder: (context, _) => Column(
            crossAxisAlignment: .start,
            children: [
              const Text('Shared code'),
              Text(
                _status(connection),
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 1,
                overflow: .ellipsis,
              ),
            ],
          ),
        ),
        actions: [
          // Phones have no keys for these.
          IconButton(
            tooltip: 'Undo',
            icon: const Icon(Icons.undo_outlined),
            onPressed: connection.session.controller.undo,
          ),
          IconButton(
            tooltip: 'Redo',
            icon: const Icon(Icons.redo_outlined),
            onPressed: connection.session.controller.redo,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'This is a test. The file is gone once everyone has closed '
                's-comm, so copy what you want to keep.',
              ),
            ),
            Expanded(
              child: CodeEditor(controller: connection.session.controller),
            ),
          ],
        ),
      ),
    );
  }

  static String _status(CodeConnection connection) {
    if (!connection.isConnected.value) {
      return 'Not connected. Your edits are sent later.';
    }
    final names = {
      for (final other in connection.session.others)
        connection.session.describe(other.userId).name,
    };
    return names.isEmpty ? 'Nobody else is here' : 'With ${names.join(', ')}';
  }
}

bool _canShareCode(Room room) => room.membership == .join && room.encrypted;

/// Opens the shared file from a chat's menu.
class CodeMenuEntry extends StatelessWidget {
  const CodeMenuEntry({super.key});

  @override
  Widget build(BuildContext context) => const Row(
    children: [
      Icon(Icons.code_outlined),
      SizedBox(width: 12),
      Flexible(child: Text('Shared code')),
    ],
  );
}
