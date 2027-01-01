// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/code_editor/python/python_program.dart';
import 'package:fluffychat/s_comm/look/fonts.dart';
import 'package:fluffychat/utils/code_highlight_theme.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// What a program prints, and a line to answer it.
class PythonPanel extends StatefulWidget {
  const PythonPanel({
    super.key,
    required this.program,
    required this.onRunAgain,
    required this.onClose,
  });

  final PythonProgram program;
  final VoidCallback onRunAgain;
  final VoidCallback onClose;

  @override
  State<PythonPanel> createState() => _PythonPanelState();
}

class _PythonPanelState extends State<PythonPanel> {
  static const _style = TextStyle(
    fontFamily: SCommFonts.jetBrainsMono,
    fontSize: 13,
    height: 1.4,
    color: hightlightTextColor,
  );

  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _scroll = ScrollController();
  bool _wantedInput = false;

  @override
  void initState() {
    super.initState();
    widget.program.addListener(_onChange);
  }

  @override
  void didUpdateWidget(PythonPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.program == widget.program) return;
    oldWidget.program.removeListener(_onChange);
    widget.program.addListener(_onChange);
    _input.clear();
  }

  void _onChange() {
    // Follows the output, unless someone scrolled up to read.
    final isAtEnd = !_scroll.hasClients || _scroll.position.extentAfter < 40;
    final wantsInput = widget.program.wantsInput;
    final asks = wantsInput && !_wantedInput;
    _wantedInput = wantsInput;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (asks) _inputFocus.requestFocus();
      if (isAtEnd && _scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  void _enter() {
    widget.program.enter(_input.text);
    _input.clear();
    _inputFocus.requestFocus();
  }

  @override
  void dispose() {
    widget.program.removeListener(_onChange);
    _input.dispose();
    _inputFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final program = widget.program;
    return ListenableBuilder(
      listenable: program,
      builder: (context, _) {
        final hasEnded = program.state == PythonState.ended;
        return Column(
          crossAxisAlignment: .stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${program.name}: ${switch (program.state) {
                        PythonState.loading => 'Starting Python…',
                        PythonState.running => program.wantsInput ? 'Waiting for you to type' : 'Running',
                        PythonState.ended => program.result,
                      }}',
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 2,
                      overflow: .ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy the output',
                    icon: const Icon(Icons.copy_outlined),
                    onPressed: program.text.isEmpty
                        ? null
                        : () => Clipboard.setData(
                            ClipboardData(
                              text: [
                                for (final (_, text) in program.text) text,
                              ].join(),
                            ),
                          ),
                  ),
                  if (hasEnded)
                    IconButton(
                      tooltip: 'Run again',
                      icon: const Icon(Icons.replay_outlined),
                      onPressed: widget.onRunAgain,
                    )
                  else
                    IconButton(
                      tooltip: 'Stop',
                      icon: const Icon(Icons.stop_outlined),
                      onPressed: program.stop,
                    ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_outlined),
                    onPressed: widget.onClose,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ColoredBox(
                color: atomOneBackgroundColor,
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(
                    width: double.infinity,
                    child: SelectableText.rich(
                      TextSpan(
                        style: _style,
                        children: [
                          if (program.isCut)
                            const TextSpan(
                              text: 'The beginning is not shown.\n',
                              style: TextStyle(fontStyle: FontStyle.italic),
                            ),
                          for (final (kind, text) in program.text)
                            TextSpan(
                              text: text,
                              style: switch (kind) {
                                PythonTextKind.output => null,
                                PythonTextKind.error => const TextStyle(
                                  color: Color(0xffe5757d),
                                ),
                                PythonTextKind.input => const TextStyle(
                                  color: Color(0xff98c379),
                                ),
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (program.wantsInput)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: TextField(
                  controller: _input,
                  focusNode: _inputFocus,
                  style: const TextStyle(fontFamily: SCommFonts.jetBrainsMono),
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => _enter(),
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    hintText: 'Type an answer for the program',
                    suffixIcon: IconButton(
                      tooltip: 'Enter',
                      icon: const Icon(Icons.keyboard_return_outlined),
                      onPressed: _enter,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
