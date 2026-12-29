// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/services.dart';

final _item = RegExp(r'^(\s*)(?:([-*+] )(?:\[[ xX]\] )?|(\d{1,9})([.)]) )');

/// Goes on with the list the cursor is in on a new line: the same bullet, an
/// empty checkbox or the next number. Null when it isn't in an item with
/// something in it.
TextEditingValue? sCommNextListItem(TextEditingValue value) {
  final selection = value.selection;
  if (!selection.isValid || !selection.isCollapsed) return null;
  final before = value.text.substring(0, selection.start);
  final line = before.substring(before.lastIndexOf('\n') + 1);
  final match = _item.firstMatch(line);
  if (match == null || match.end == line.length) return null;
  final number = match[3];
  final next = number != null
      ? '${match[1]}${int.parse(number) + 1}${match[4]} '
      : '${match[1]}${match[2]}${match[0]!.contains('[') ? '[ ] ' : ''}';
  return TextEditingValue(
    text: '$before\n$next${value.text.substring(selection.start)}',
    selection: TextSelection.collapsed(offset: before.length + 1 + next.length),
  );
}
