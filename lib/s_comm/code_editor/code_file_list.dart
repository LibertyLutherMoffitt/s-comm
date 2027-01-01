// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/code_editor/code_session.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Why [input] can't be the name of a file, or null if it can.
String? codeFileNameProblem(String input, Iterable<String> taken) {
  final name = completeCodeFileName(input);
  final parts = name.split('/');
  if (input.trim().isEmpty || parts.any((part) => part.trim().isEmpty)) {
    return 'Enter a name, like main.py';
  }
  // Later the files also go to people's computers, so nothing may point out of
  // the project's folder there.
  if (parts.any((part) => part == '.' || part == '..') ||
      RegExp(r'[\\:*?"<>|\x00-\x1f\x7f]').hasMatch(name)) {
    return r'A name can’t have \ : * ? " < > | or .. in it';
  }
  if (name.length > 150) return 'This name is too long';
  if (taken.any((other) => other.toLowerCase() == name.toLowerCase())) {
    return 'There is already a file with this name';
  }
  return null;
}

/// A name without an ending is for a Python file.
String completeCodeFileName(String input) {
  final name = input.trim();
  return name.split('/').last.contains('.') ? name : '$name.py';
}

Future<void> addCodeFile(BuildContext context, CodeSession session) async {
  final taken = session.project.files.values;
  final name = await showTextInputDialog(
    context: context,
    title: 'New file',
    message: 'Put a folder in front of it if you like, as in game/snake.py.',
    hintText: 'main.py',
    okLabel: 'Create',
    autocorrect: false,
    validator: (input) => codeFileNameProblem(input, taken),
  );
  if (name != null) session.addFile(completeCodeFileName(name));
}

/// The project's files, and who is in which.
class CodeFileList extends StatelessWidget {
  const CodeFileList({super.key, required this.session, this.onOpened});

  final CodeSession session;
  final VoidCallback? onOpened;

  Future<void> _rename(BuildContext context, String file, String name) async {
    final others = {...session.project.files}..remove(file);
    final newName = await showTextInputDialog(
      context: context,
      title: 'Rename $name',
      initialText: name,
      okLabel: 'Rename',
      autocorrect: false,
      validator: (input) => codeFileNameProblem(input, others.values),
    );
    if (newName != null) {
      session.renameFile(file, completeCodeFileName(newName));
    }
  }

  Future<void> _delete(BuildContext context, String file, String name) async {
    final result = await showOkCancelAlertDialog(
      context: context,
      title: 'Delete $name?',
      message:
          'It’s deleted for everyone here. If it was saved before, you can '
          'get it back from the history.',
      okLabel: L10n.of(context).delete,
      isDestructive: true,
    );
    if (result == OkCancelResult.ok) session.deleteFile(file);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) => ListView(
      children: [
        for (final MapEntry(key: file, value: name)
            in session.project.files.entries)
          ListTile(
            key: ValueKey(file),
            dense: true,
            selected: file == session.openFile,
            contentPadding: const EdgeInsetsDirectional.only(start: 16),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: switch ({
              for (final other in session.othersIn(file))
                session.describe(other.userId).name,
            }) {
              final names when names.isNotEmpty => Text(
                names.join(', '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              _ => null,
            },
            onTap: () {
              session.open(file);
              onOpened?.call();
            },
            trailing: PopupMenuButton<void Function()>(
              tooltip: 'Rename or delete',
              iconSize: 20,
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => _rename(context, file, name),
                  child: const Text('Rename'),
                ),
                PopupMenuItem(
                  value: () => _delete(context, file, name),
                  child: Text(L10n.of(context).delete),
                ),
              ],
            ),
          ),
        ListTile(
          dense: true,
          leading: const Icon(Icons.add_outlined),
          title: const Text('New file'),
          onTap: () => addCodeFile(context, session),
        ),
      ],
    ),
  );
}
