#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026-Present s-comm contributors
#
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Writes lib/s_comm/emoji_additions.dart: the emojis that emoji_picker_flutter's
set leaves out, from emojibase-data, each with the emoji it goes after.

    npm pack emojibase-data && tar xzf emojibase-data-*.tgz
    python3 scripts/s-comm-emoji-additions.py package picker.json [max_version]

picker.json is the package's own English set, by category, as
scripts/emoji_set_dump_test.dart writes it. Emojis newer than max_version
(16, what assets/fonts/emoji/NotoColorEmoji.ttf draws) are left out, as
desktops would show a box for them.
"""
import json
import re
import sys

base, picker_path = sys.argv[1], sys.argv[2]
max_version = float(sys.argv[3]) if len(sys.argv) > 3 else 16
data = json.load(open(f'{base}/en/data.json'))
picker = json.load(open(picker_path))
shortcodes = {}
for source in ('cldr', 'github', 'emojibase'):
    for hexcode, codes in json.load(open(f'{base}/en/shortcodes/{source}.json')).items():
        for code in [codes] if isinstance(codes, str) else codes:
            shortcodes.setdefault(hexcode, [])
            if code not in shortcodes[hexcode]:
                shortcodes[hexcode].append(code)

# emojibase's groups, as the package's categories.
category = {0: 'SMILEYS', 1: 'SMILEYS', 3: 'ANIMALS', 4: 'FOODS', 5: 'TRAVEL',
            6: 'ACTIVITIES', 7: 'OBJECTS', 8: 'SYMBOLS', 9: 'FLAGS'}


def plain(emoji):
    return re.sub('[\U0001F3FB-\U0001F3FF\uFE0F]', '', emoji)


have = {plain(e) for emojis in picker.values() for e in emojis}
lists = {name: [plain(e) for e in emojis] for name, emojis in picker.items()}
additions = []
previous = {}
for entry in sorted(data, key=lambda e: e.get('order', 1e9)):
    group = entry.get('group')
    if group not in category or entry.get('version', 99) > max_version:
        continue
    cat = category[group]
    key = plain(entry['emoji'])
    if key in have:
        previous[cat] = entry['emoji']
        continue
    words = [entry['label'], *entry.get('tags', []),
             *(c.replace('_', ' ') for c in shortcodes.get(entry['hexcode'], []))]
    seen = []
    for word in words:
        word = word.lower().strip()
        if word and word not in seen:
            seen.append(word)
    skins = entry.get('skins') or []
    # One person, one tone: the picker puts the tone after the first code point.
    tone = bool(skins) and all(isinstance(s.get('tone'), int) for s in skins)
    additions.append((cat, previous.get(cat), entry['emoji'], ' | '.join(seen), tone))
    have.add(key)
    previous[cat] = entry['emoji']


def dart(text):
    return "'" + text.replace('\\', '\\\\').replace("'", "\\'").replace('$', '\\$') + "'"


# The written file's own header, which REUSE would otherwise read as this
# script's.
# REUSE-IgnoreStart
out = [
    '// SPDX-FileCopyrightText: 2026-Present s-comm contributors',
    '//',
    '// SPDX-License-Identifier: AGPL-3.0-or-later',
    '',
    '// Written by scripts/s-comm-emoji-additions.py from emojibase-data. Run it',
    '// again rather than editing this. The names and keywords are emojibase\'s',
    '// (https://emojibase.dev, MIT licence, Copyright (c) 2017-2019 Miles Johnson).',
    '',
    "import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';",
    '',
    "/// The emojis that emoji_picker_flutter's set leaves out, up to Unicode",
    f'/// {max_version:g}: each one\'s category, the emoji it goes after (null for',
    '/// the first) and the emoji itself.',
    'const sCommEmojiAdditions = <(Category, String?, Emoji)>[',
]
# REUSE-IgnoreEnd
for cat, after, emoji, name, tone in additions:
    skin = ', hasSkinTone: true' if tone else ''
    after_text = 'null' if after is None else dart(after)
    out.append(f'  (Category.{cat}, {after_text}, Emoji({dart(emoji)}, {dart(name)}{skin})),')
out.append('];')
open('lib/s_comm/emoji_additions.dart', 'w').write('\n'.join(out) + '\n')
print(len(additions), 'emojis')
