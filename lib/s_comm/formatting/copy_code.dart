// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/utils/code_highlight_theme.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A block of code with a button next to it that copies all of it.
class SCommCopyCode extends StatefulWidget {
  final String code;
  final Widget child;

  const SCommCopyCode({super.key, required this.code, required this.child});

  @override
  State<SCommCopyCode> createState() => _SCommCopyCodeState();
}

class _SCommCopyCodeState extends State<SCommCopyCode> {
  Timer? _copied;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    _copied?.cancel();
    setState(() {
      _copied = Timer(
        const Duration(seconds: 2),
        () => setState(() => _copied = null),
      );
    });
  }

  @override
  void dispose() {
    _copied?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(child: widget.child),
        IconButton(
          onPressed: _copy,
          tooltip: _copied == null ? l10n.copy : l10n.copiedToClipboard,
          icon: Icon(_copied == null ? Icons.copy_outlined : Icons.check),
          iconSize: 16,
          color: hightlightTextColor,
          padding: const EdgeInsets.all(6),
          constraints: const BoxConstraints(),
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }
}
