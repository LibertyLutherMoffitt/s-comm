// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/s_comm/code_editor/code_connection.dart';
import 'package:fluffychat/s_comm/code_editor/code_editor.dart';
import 'package:fluffychat/s_comm/code_editor/code_file_list.dart';
import 'package:fluffychat/s_comm/code_editor/code_history.dart';
import 'package:fluffychat/s_comm/code_editor/code_saves.dart';
import 'package:fluffychat/s_comm/code_editor/code_session.dart';
import 'package:fluffychat/s_comm/code_editor/run/code_program.dart';
import 'package:fluffychat/s_comm/code_editor/run/interpreter.dart';
import 'package:fluffychat/s_comm/code_editor/run/output_panel.dart';
import 'package:fluffychat/s_comm/code_editor/run/run_code.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// The files of a chat, which everyone in it can edit at once.
class CodePage extends StatefulWidget {
  const CodePage({super.key, required this.roomId});

  final String roomId;

  @override
  State<CodePage> createState() => _CodePageState();
}

class _CodePageState extends State<CodePage> {
  CodeConnection? _connection;
  CodeSaves? _saves;
  Object? _error;
  CodeProgram? _program;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_connection != null) return;
    final client = Matrix.of(context).client;
    final room = client.getRoomById(RoomId(widget.roomId));
    if (room == null || !_canShareCode(room)) return;
    final saves = _saves = CodeSaves.of(room);
    final connection = _connection = CodeConnection(room, saves.project);
    saves.onMerge = connection.session.mergeSaved;
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      await _saves!.load();
    } catch (e, s) {
      Logs().w('Unable to load the saved code', e, s);
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _saves!.save();
    } catch (e, s) {
      Logs().w('Unable to save the shared code', e, s);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Not saved: ${e.toLocalizedString(context)}')),
      );
    }
  }

  /// Runs the open file, here only. The others don't see what it prints.
  void _run() {
    final session = _connection?.session;
    final name = session == null ? null : _programIn(session);
    if (name != null) _start(name);
  }

  /// The name of the open file, if it can run.
  static String? _programIn(CodeSession session) {
    final name = session.project.files[session.controller?.file];
    return canRunCode && name != null && Interpreter.of(name) != null
        ? name
        : null;
  }

  void _start(String name) {
    final interpreter = Interpreter.of(name);
    if (interpreter == null) return;
    final project = _connection!.session.project;
    _program?.dispose();
    setState(() {
      _program = CodeProgram(
        interpreter: interpreter,
        name: name,
        folders: project.folders,
        files: {
          for (final MapEntry(key: file, value: name) in project.files.entries)
            name: project.textOf(file),
        },
      );
    });
  }

  void _closeProgram() {
    _program?.dispose();
    setState(() => _program = null);
  }

  @override
  void dispose() {
    _program?.dispose();
    final connection = _connection;
    final saves = _saves;
    if (connection != null && saves != null) {
      // Whoever is still there saves it later.
      final isLast = connection.session.others.isEmpty;
      saves.onMerge = null;
      unawaited(connection.dispose());
      if (isLast && saves.isLoaded && saves.hasUnsaved) {
        // After the page is gone, which listens to it.
        Future(saves.save).catchError((Object e, StackTrace s) {
          Logs().w('Unable to save the shared code', e, s);
        });
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connection = _connection;
    final saves = _saves;
    final leading = BackButton(
      onPressed: () => context.go('/rooms/${widget.roomId}'),
    );
    if (connection == null || saves == null) {
      return Scaffold(
        appBar: AppBar(leading: leading, title: const Text('Shared code')),
        body: const _Message(
          'Shared code only works in encrypted chats that you are in.',
        ),
      );
    }
    final session = connection.session;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _run,
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([session, connection.isConnected, saves]),
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            leading: leading,
            title: Column(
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
            actions: [
              if (_programIn(session) case final name?)
                IconButton(
                  tooltip: 'Run $name',
                  icon: const Icon(Icons.play_arrow_outlined),
                  onPressed: () => _start(name),
                ),
              // Phones have no keys for these.
              IconButton(
                tooltip: 'Undo',
                icon: const Icon(Icons.undo_outlined),
                onPressed: session.controller?.undo,
              ),
              IconButton(
                tooltip: 'Redo',
                icon: const Icon(Icons.redo_outlined),
                onPressed: session.controller?.redo,
              ),
              IconButton(
                tooltip: 'Saved versions',
                icon: const Icon(Icons.history_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CodeHistory(saves: saves, session: session),
                  ),
                ),
              ),
              IconButton(
                tooltip: saves.hasUnsaved
                    ? 'Save for everyone'
                    : 'Everything is saved',
                icon: Badge(
                  isLabelVisible: saves.hasUnsaved,
                  child: const Icon(Icons.save_outlined),
                ),
                onPressed: saves.isSaving || !saves.hasUnsaved ? null : _save,
              ),
            ],
          ),
          body: SafeArea(
            child: _Files(
              saves: saves,
              session: session,
              error: _error,
              onRetry: _load,
              output: switch (_program) {
                null => null,
                final program => OutputPanel(
                  program: program,
                  onRunAgain: () => _start(program.name),
                  onClose: _closeProgram,
                ),
              },
            ),
          ),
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

/// The list of files and the one that is open.
class _Files extends StatelessWidget {
  const _Files({
    required this.saves,
    required this.session,
    required this.error,
    required this.onRetry,
    required this.output,
  });

  final CodeSaves saves;
  final CodeSession session;

  /// Why the saves couldn't be loaded.
  final Object? error;
  final VoidCallback onRetry;

  /// Of the program that runs.
  final Widget? output;

  @override
  Widget build(BuildContext context) {
    if (!saves.isLoaded) {
      final error = this.error;
      if (error == null) {
        return const Center(child: CircularProgressIndicator.adaptive());
      }
      return _Message(
        'The saved files could not be loaded.\n'
        '${error.toLocalizedString(context)}',
        action: FilledButton(
          onPressed: onRetry,
          child: const Text('Try again'),
        ),
      );
    }
    final controller = session.controller;
    final editor = controller == null
        ? _Message(
            saves.hasUnreadable
                ? 'The files were saved before you could read this chat. Ask '
                      'someone who has them to open the shared code, and they '
                      'show up here.'
                : 'There are no files yet.',
            action: FilledButton(
              onPressed: () => addCodeFile(context, session),
              child: const Text('New file'),
            ),
          )
        : CodeEditor(key: ValueKey(controller.file), controller: controller);
    return LayoutBuilder(
      builder: (context, constraints) {
        final output = this.output;
        // With a phone's keyboard open there is only room for one.
        final editorAndOutput = output == null
            ? editor
            : constraints.maxHeight < 420
            ? output
            : Column(
                children: [
                  Expanded(flex: 3, child: editor),
                  const Divider(height: 1),
                  Expanded(flex: 2, child: output),
                ],
              );
        if (constraints.maxWidth >= 640) {
          return Row(
            children: [
              SizedBox(width: 220, child: CodeFileList(session: session)),
              const VerticalDivider(width: 1),
              Expanded(child: editorAndOutput),
            ],
          );
        }
        return Column(
          children: [
            if (controller != null)
              ListTile(
                dense: true,
                title: Text(
                  session.project.files[controller.file] ?? '',
                  maxLines: 1,
                  overflow: .ellipsis,
                ),
                trailing: const Icon(Icons.expand_more_outlined),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (context) => CodeFileList(
                    session: session,
                    onOpened: Navigator.of(context).pop,
                  ),
                ),
              ),
            Expanded(child: editorAndOutput),
          ],
        );
      },
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: .min,
        spacing: 16,
        children: [
          Text(text, textAlign: TextAlign.center),
          ?action,
        ],
      ),
    ),
  );
}

bool _canShareCode(Room room) => room.membership == .join && room.encrypted;

/// Opens the shared files from a chat's menu.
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
