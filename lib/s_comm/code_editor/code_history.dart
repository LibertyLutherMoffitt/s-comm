// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/code_editor/code_editor.dart';
import 'package:fluffychat/s_comm/code_editor/code_saves.dart';
import 'package:fluffychat/s_comm/code_editor/code_session.dart';
import 'package:fluffychat/s_comm/code_editor/code_typing.dart';
import 'package:fluffychat/s_comm/code_editor/shared_project.dart';
import 'package:fluffychat/s_comm/code_editor/shared_text_controller.dart';
import 'package:fluffychat/utils/date_time_extension.dart';
import 'package:fluffychat/utils/localized_exception_extension.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Everything that was saved, the newest first.
class CodeHistory extends StatefulWidget {
  const CodeHistory({super.key, required this.saves, required this.session});

  final CodeSaves saves;
  final CodeSession session;

  @override
  State<CodeHistory> createState() => _CodeHistoryState();
}

class _CodeHistoryState extends State<CodeHistory> {
  final List<CodeSave?> _saves = [];
  String? _next;
  Object? _error;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final page = await widget.saves.list(from: _next);
      if (!mounted) return;
      _saves.addAll(page.saves);
      _next = page.next;
    } catch (e) {
      _error = e;
    }
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _open(CodeSave save) async {
    final result = await showFutureLoadingDialog(
      context: context,
      future: () async => SharedProject.open(await widget.saves.download(save)),
    );
    final project = result.asValue?.value;
    if (project == null) return;
    if (!mounted) {
      project.dispose();
      return;
    }
    final restored = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _SavedProject(
          project: project,
          title: 'Saved ${save.time.localizedTime(context)}',
          session: widget.session,
        ),
      ),
    );
    project.dispose();
    if (restored == true && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Saved versions')),
    body: ListView(
      children: [
        for (final save in _saves)
          if (save == null)
            const ListTile(
              leading: Icon(Icons.lock_outlined),
              title: Text('Saved before this device could read the chat'),
            )
          else
            ListTile(
              leading: const Icon(Icons.history_outlined),
              title: Text(
                '${widget.session.describe(save.senderId).name}, '
                '${save.time.localizedTime(context)}',
              ),
              subtitle: save.changed.isEmpty
                  ? null
                  : Text(
                      save.changed.join(', '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: () => _open(save),
            ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(error.toLocalizedString(context)),
          ),
        if (_isLoading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator.adaptive()),
          )
        else if (_error != null || _next != null)
          TextButton(
            onPressed: _load,
            child: Text(_error != null ? 'Try again' : 'Show older ones'),
          )
        else if (_saves.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('Nothing was saved yet.', textAlign: TextAlign.center),
          ),
      ],
    ),
  );
}

/// The files of a save, to read and to bring back.
class _SavedProject extends StatefulWidget {
  const _SavedProject({
    required this.project,
    required this.title,
    required this.session,
  });

  final SharedProject project;
  final String title;
  final CodeSession session;

  @override
  State<_SavedProject> createState() => _SavedProjectState();
}

class _SavedProjectState extends State<_SavedProject> {
  late final Map<String, String> _files = widget.project.files;
  SharedTextController? _controller;

  @override
  void initState() {
    super.initState();
    final open = widget.session.openFile;
    _show(_files.containsKey(open) ? open : _files.keys.firstOrNull);
  }

  void _show(String? file) {
    _controller?.dispose();
    _controller = file == null
        ? null
        : SharedTextController(
            widget.project,
            file,
            language: codeLanguageOf(_files[file]!),
            toOthers: (_) {},
          );
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: controller == null
          ? const Center(child: Text('There were no files.'))
          : SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: DropdownButton<String>(
                      isExpanded: true,
                      value: controller.file,
                      items: [
                        for (final MapEntry(:key, :value) in _files.entries)
                          DropdownMenuItem(
                            value: key,
                            child: Text(value, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (file) => setState(() => _show(file)),
                    ),
                  ),
                  Expanded(
                    child: CodeEditor(
                      key: ValueKey(controller.file),
                      controller: controller,
                      readOnly: true,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: FilledButton(
                      onPressed: () {
                        widget.session.restoreFile(
                          controller.file,
                          _files[controller.file]!,
                          controller.text,
                        );
                        Navigator.of(context).pop(true);
                      },
                      child: const Text('Bring this file back'),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
