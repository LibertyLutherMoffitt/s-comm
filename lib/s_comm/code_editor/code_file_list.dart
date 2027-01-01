// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:collection/collection.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/code_editor/code_session.dart';
import 'package:fluffychat/s_comm/code_editor/run/interpreter.dart';
import 'package:fluffychat/s_comm/code_editor/shared_project.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_modal_action_popup.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Why [path] can't be the name of a file or folder, or null if it can.
/// [files] and [folders] are those that are there already.
String? codeNameProblem(
  String path, {
  required Iterable<String> files,
  required Iterable<String> folders,
}) {
  final parts = path.split('/');
  if (parts.any((part) => part.trim().isEmpty)) return 'Enter a name';
  // Programs get these names as real files, and later people's computers do,
  // so nothing may point out of the project's folder there.
  if (parts.any((part) => part == '.' || part == '..') ||
      RegExp(r'[\\:*?"<>|\x00-\x1f\x7f]').hasMatch(path)) {
    return r'A name can’t have \ : * ? " < > | or .. in it';
  }
  if (path.length > 150) return 'This name is too long';
  final name = path.toLowerCase();
  for (final file in files) {
    final other = file.toLowerCase();
    if (other == name) return 'There is already a file with this name';
    if (isInCodeFolder(name, other)) return '$file is a file, not a folder';
  }
  if (folders.any((folder) => folder.toLowerCase() == name)) {
    return 'There is already a folder with this name';
  }
  return null;
}

/// A name without an ending gets [ending].
String completeCodeFileName(String input, {String ending = '.py'}) {
  final name = input.trim();
  return name.isEmpty || name.split('/').last.contains('.')
      ? name
      : '$name$ending';
}

String _nameOf(String path) => path.split('/').last;

String _inFolder(String folder, String name) =>
    folder.isEmpty ? name : '$folder/$name';

/// Asks for a name, which is checked with [folder] in front of it, and returns
/// both together.
Future<String?> _askForName(
  BuildContext context,
  CodeSession session, {
  required String title,
  required String okLabel,
  String folder = '',
  String? initialText,
  String? message,
  String? hintText,
  String Function(String input)? complete,

  /// Whether a file or folder is the one that is renamed, or in it.
  bool Function(String path)? isSame,
}) async {
  String pathOf(String input) =>
      _inFolder(folder, complete?.call(input) ?? input.trim());
  final files = session.project.files.values;
  final folders = session.project.folders;
  final input = await showTextInputDialog(
    context: context,
    title: title,
    message: message,
    hintText: hintText,
    initialText: initialText,
    okLabel: okLabel,
    autocorrect: false,
    validator: (input) => codeNameProblem(
      pathOf(input),
      files: files.where((path) => isSame?.call(path) != true),
      folders: folders.where((path) => isSame?.call(path) != true),
    ),
  );
  return input == null ? null : pathOf(input);
}

Future<void> addCodeFile(
  BuildContext context,
  CodeSession session, {
  String folder = '',
}) async {
  // Whoever writes Lua means another Lua file.
  final open = session.project.files[session.openFile] ?? '';
  final ending = (Interpreter.of(open) ?? Interpreter.python).ending;
  final path = await _askForName(
    context,
    session,
    folder: folder,
    title: folder.isEmpty ? 'New file' : 'New file in $folder',
    hintText: 'main$ending',
    okLabel: 'Create',
    complete: (input) => completeCodeFileName(input, ending: ending),
  );
  if (path != null) session.addFile(path);
}

Future<void> _addFolder(
  BuildContext context,
  CodeSession session, {
  String folder = '',
}) async {
  final path = await _askForName(
    context,
    session,
    folder: folder,
    title: folder.isEmpty ? 'New folder' : 'New folder in $folder',
    okLabel: 'Create',
  );
  if (path != null) session.addFolder(path);
}

/// The project's files in their folders, and who is in which.
class CodeFileList extends StatelessWidget {
  const CodeFileList({super.key, required this.session, this.onOpened});

  final CodeSession session;
  final VoidCallback? onOpened;

  Future<void> _renameFile(
    BuildContext context,
    String file,
    String path,
  ) async {
    final name = _nameOf(path);
    final newPath = await _askForName(
      context,
      session,
      folder: codeFolderOf(path),
      title: 'Rename $name',
      initialText: name,
      okLabel: 'Rename',
      complete: (input) => completeCodeFileName(
        input,
        ending: (Interpreter.of(name) ?? Interpreter.python).ending,
      ),
      isSame: (other) => other == path,
    );
    if (newPath != null && newPath != path) session.renameFile(file, newPath);
  }

  Future<void> _renameFolder(BuildContext context, String folder) async {
    final name = _nameOf(folder);
    final newPath = await _askForName(
      context,
      session,
      folder: codeFolderOf(folder),
      title: 'Rename $name',
      initialText: name,
      okLabel: 'Rename',
      isSame: (other) => other == folder || isInCodeFolder(other, folder),
    );
    if (newPath != null && newPath != folder) {
      session.renameFolder(folder, newPath);
    }
  }

  /// Asks for a folder, and returns [path] in it.
  Future<String?> _askWhereTo(
    BuildContext context,
    String path, {
    bool isFolder = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final SharedProject(:files, :folders) = session.project;
    final choices = ['', ...folders.sorted(compareAsciiLowerCaseNatural)].where(
      (folder) =>
          folder != codeFolderOf(path) &&
          !(isFolder && (folder == path || isInCodeFolder(folder, path))),
    );
    final name = _nameOf(path);
    final folder = await showModalActionPopup<String>(
      context: context,
      title: choices.isEmpty ? 'There is no other folder' : 'Move $name to',
      actions: [
        for (final folder in choices)
          AdaptiveModalAction(
            value: folder,
            label: folder.isEmpty ? 'The top, in no folder' : folder,
            icon: const Icon(Icons.folder_outlined),
          ),
      ],
    );
    if (folder == null) return null;
    final newPath = _inFolder(folder, name);
    final problem = codeNameProblem(
      newPath,
      files: files.values,
      folders: folders,
    );
    if (problem == null) return newPath;
    messenger.showSnackBar(SnackBar(content: Text('Not moved: $problem')));
    return null;
  }

  Future<void> _moveFile(BuildContext context, String file, String path) async {
    final newPath = await _askWhereTo(context, path);
    if (newPath != null) session.renameFile(file, newPath);
  }

  Future<void> _moveFolder(BuildContext context, String folder) async {
    final newPath = await _askWhereTo(context, folder, isFolder: true);
    if (newPath != null) session.renameFolder(folder, newPath);
  }

  Future<bool> _confirmDelete(BuildContext context, String what) async =>
      await showOkCancelAlertDialog(
        context: context,
        title: 'Delete $what?',
        message:
            'It’s deleted for everyone here. What was saved before can be '
            'brought back from the history, file by file.',
        okLabel: L10n.of(context).delete,
        isDestructive: true,
      ) ==
      OkCancelResult.ok;

  Future<void> _deleteFile(
    BuildContext context,
    String file,
    String path,
  ) async {
    if (await _confirmDelete(context, _nameOf(path))) session.deleteFile(file);
  }

  Future<void> _deleteFolder(BuildContext context, String folder) async {
    final count = session.project.files.values
        .where((path) => isInCodeFolder(path, folder))
        .length;
    final what = switch (count) {
      0 => 'the empty folder ${_nameOf(folder)}',
      1 => '${_nameOf(folder)} and the file in it',
      _ => '${_nameOf(folder)} and the $count files in it',
    };
    if (await _confirmDelete(context, what)) session.deleteFolder(folder);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final files = session.project.files.entries.groupListsBy(
        (entry) => codeFolderOf(entry.value),
      );
      final folders = session.project.folders
          .sorted(compareAsciiLowerCaseNatural)
          .groupListsBy(codeFolderOf);

      final entries = <Widget>[];
      void add(String parent, int depth) {
        for (final folder in folders[parent] ?? const <String>[]) {
          final isOpen = !session.closedFolders.contains(folder);
          entries.add(
            _Entry(
              key: ValueKey('folder $folder'),
              depth: depth,
              icon: isOpen ? Icons.folder_open_outlined : Icons.folder_outlined,
              name: _nameOf(folder),
              // Those further in are only shown when it's open.
              people: isOpen
                  ? const {}
                  : _peopleIn([
                      for (final file in files.entries)
                        if (file.key == folder ||
                            isInCodeFolder(file.key, folder))
                          for (final entry in file.value) entry.key,
                    ]),
              onTap: () => session.toggleFolder(folder),
              menuTooltip: 'Change this folder',
              menu: {
                'New file': () => addCodeFile(context, session, folder: folder),
                'New folder': () =>
                    _addFolder(context, session, folder: folder),
                'Rename': () => _renameFolder(context, folder),
                'Move': () => _moveFolder(context, folder),
                L10n.of(context).delete: () => _deleteFolder(context, folder),
              },
            ),
          );
          if (isOpen) add(folder, depth + 1);
        }
        for (final MapEntry(key: file, value: path)
            in files[parent] ?? const <MapEntry<String, String>>[]) {
          entries.add(
            _Entry(
              key: ValueKey(file),
              depth: depth,
              icon: Icons.description_outlined,
              name: _nameOf(path),
              people: _peopleIn([file]),
              selected: file == session.openFile,
              onTap: () {
                session.open(file);
                onOpened?.call();
              },
              menuTooltip: 'Change this file',
              menu: {
                'Rename': () => _renameFile(context, file, path),
                'Move': () => _moveFile(context, file, path),
                L10n.of(context).delete: () => _deleteFile(context, file, path),
              },
            ),
          );
        }
      }

      add('', 0);

      return ListView(
        children: [
          ...entries,
          ListTile(
            dense: true,
            leading: const Icon(Icons.add_outlined),
            title: const Text('New file'),
            onTap: () => addCodeFile(context, session),
          ),
          ListTile(
            dense: true,
            leading: const Icon(Icons.create_new_folder_outlined),
            title: const Text('New folder'),
            onTap: () => _addFolder(context, session),
          ),
        ],
      );
    },
  );

  Set<String> _peopleIn(Iterable<String> files) => {
    for (final file in files)
      for (final other in session.othersIn(file))
        session.describe(other.userId).name,
  };
}

/// A file or folder in the list.
class _Entry extends StatelessWidget {
  const _Entry({
    required super.key,
    required this.depth,
    required this.icon,
    required this.name,
    required this.people,
    required this.onTap,
    required this.menuTooltip,
    required this.menu,
    this.selected = false,
  });

  /// In how many folders it is.
  final int depth;
  final IconData icon;
  final String name;

  /// Who is in it right now.
  final Set<String> people;
  final VoidCallback onTap;
  final String menuTooltip;
  final Map<String, VoidCallback> menu;
  final bool selected;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    selected: selected,
    // Names have to stay readable, however deep they are.
    contentPadding: EdgeInsetsDirectional.only(
      start: 12 + 14.0 * depth.clamp(0, 6),
    ),
    minLeadingWidth: 18,
    horizontalTitleGap: 8,
    leading: Icon(icon, size: 18),
    title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: people.isEmpty
        ? null
        : Text(people.join(', '), maxLines: 1, overflow: TextOverflow.ellipsis),
    onTap: onTap,
    trailing: PopupMenuButton<VoidCallback>(
      tooltip: menuTooltip,
      iconSize: 20,
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        for (final MapEntry(key: label, value: action) in menu.entries)
          PopupMenuItem(value: action, child: Text(label)),
      ],
    ),
  );
}
