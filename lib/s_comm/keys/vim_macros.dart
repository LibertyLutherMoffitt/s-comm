// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/s_comm_settings.dart';

/// The default vim-mode macros, taken from malleum's iamb config
/// (malleum/nixos, modules/programs/iamb.nix) minus the room-specific joins.
/// One per line: `keys = what they type`, as in iamb's `[macros.normal]`.
const defaultVimMacros = r'''
- = :chats<Enter>
g- = :rooms<Enter>
g_ = :spaces<Enter>
_ = :dms<Enter>
g<Enter> = :reply<Enter>
ge = :edit<Enter>
gr = :react 
gu = :unreact<Enter>
gx = :open<Enter>
gX = :download<Enter>
<C-c> = :cancel!<Enter>
<Space>p = "+p
<Space>P = "+P
<Space>y = "+y
<Space>Y = "+y$
<Space>d = "_d
<Space>D = "_D
=1 = :react 100<Enter>
=a = :react saluting_face<Enter>
=b = :react man_facepalming<Enter>
=c = :react purple_circle<Enter>
=d = :react thumbsdown<Enter>
=e = :react eyes<Enter>
=f = :react fire<Enter>
=g = :react rainbow_flag<Enter>
=h = :react heart<Enter>
=i = :react point_up_2<Enter>
=j = :react joy<Enter>
=k = :react ok<Enter>
=l = :react skull<Enter>
=m = :react melting_face<Enter>
=n = :react nerd_face<Enter>
=o = :react ok_hand<Enter>
=p = :react pensive<Enter>
=r = :react woman_shrugging<Enter>
=s = :react snowflake<Enter>
=t = :react thinking<Enter>
=u = :react thumbsup<Enter>
=w = :react watermelon<Enter>
=x = :react! 🫪<Enter>
=y = :react tada<Enter>
''';

/// The number typed as [digits] before a vim command, at most [max]: nobody
/// means millions, and the app would hang doing it that often.
int parseVimCount(String digits, {int max = 999}) {
  // Too many digits for an int is more than [max] too.
  final count = int.tryParse(digits) ?? max;
  return count > max ? max : count;
}

/// Splits `g<Enter>` into `g`, `<Enter>`. Special keys are normalised, so
/// `<C-C>` and `<c-c>` are the same key.
List<String> parseKeys(String keys) {
  final tokens = <String>[];
  final chars = keys.runes.map(String.fromCharCode).toList();
  var i = 0;
  while (i < chars.length) {
    if (chars[i] == '<') {
      final end = chars.indexOf('>', i);
      if (end > i + 1) {
        tokens.add(normaliseKey(chars.sublist(i, end + 1).join()));
        i = end + 1;
        continue;
      }
    }
    tokens.add(chars[i]);
    i++;
  }
  return tokens;
}

String normaliseKey(String key) {
  if (!key.startsWith('<') || !key.endsWith('>') || key.length < 3) {
    return key;
  }
  final inner = key.substring(1, key.length - 1);
  final lower = inner.toLowerCase();
  const names = {
    'enter': 'Enter',
    'cr': 'Enter',
    'return': 'Enter',
    'esc': 'Esc',
    'space': 'Space',
    'tab': 'Tab',
    'bs': 'BS',
    'up': 'Up',
    'down': 'Down',
    'left': 'Left',
    'right': 'Right',
  };
  final named = names[lower];
  if (named != null) return '<$named>';
  final mod = RegExp(r'^([cmas])-(.+)$').firstMatch(lower);
  if (mod != null) {
    final rest = mod.group(2)!;
    final restKey = rest.length == 1 ? rest : normaliseKey('<$rest>');
    return '<${mod.group(1)!.toUpperCase()}-$restKey>';
  }
  return key;
}

/// The user's macros: [defaultVimMacros] unless they've changed them in
/// Settings > s-comm > Keyboard.
Map<String, String> loadVimMacros() => parseVimMacros(
  SCommSettings.vimMacros.value.isEmpty
      ? defaultVimMacros
      : SCommSettings.vimMacros.value,
);

Map<String, String> parseVimMacros(String text) {
  final macros = <String, String>{};
  for (final line in text.split('\n')) {
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
    final sep = line.indexOf(' = ');
    if (sep <= 0) continue;
    final lhs = line.substring(0, sep).trim();
    // Keep a trailing space on the right: `gr = :react ` waits for input.
    final rhs = line.substring(sep + 3);
    macros[lhs] = rhs;
  }
  return macros;
}

/// A few emoji shortcodes, for `:react <shortcode>`. Anything else is looked
/// up in the emoji picker's names.
const emojiShortcodes = {
  '100': '💯',
  '+1': '👍',
  '-1': '👎',
  'thumbsup': '👍',
  'thumbsdown': '👎',
  'saluting_face': '🫡',
  'man_facepalming': '🤦‍♂️',
  'woman_facepalming': '🤦‍♀️',
  'facepalm': '🤦',
  'purple_circle': '🟣',
  'eyes': '👀',
  'fire': '🔥',
  'rainbow_flag': '🏳️‍🌈',
  'heart': '❤️',
  'point_up_2': '👆',
  'point_up': '☝️',
  'joy': '😂',
  'ok': '🆗',
  'skull': '💀',
  'melting_face': '🫠',
  'nerd_face': '🤓',
  'ok_hand': '👌',
  'pensive': '😔',
  'woman_shrugging': '🤷‍♀️',
  'man_shrugging': '🤷‍♂️',
  'shrug': '🤷',
  'snowflake': '❄️',
  'thinking': '🤔',
  'watermelon': '🍉',
  'tada': '🎉',
  'smile': '😄',
  'laughing': '😆',
  'cry': '😢',
  'sob': '😭',
  'open_mouth': '😮',
  'clap': '👏',
  'pray': '🙏',
  'wave': '👋',
  'rocket': '🚀',
  'star': '⭐',
  'check': '✅',
  'white_check_mark': '✅',
  'x': '❌',
  'warning': '⚠️',
  'sparkles': '✨',
  'heart_eyes': '😍',
  'sweat_smile': '😅',
  'rofl': '🤣',
  'upside_down_face': '🙃',
  'wink': '😉',
  'neutral_face': '😐',
  'grimacing': '😬',
  'rage': '😡',
  'muscle': '💪',
  'raised_hands': '🙌',
};
