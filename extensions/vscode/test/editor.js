// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

'use strict';

// An editor with no window, driven by test/s_comm_code_editor_test.dart.

const readline = require('node:readline');
const { EditorLink } = require('../editor_link.js');
const { apply, changeOf, editsOf } = require('../text_change.js');

let text = '';
let sent = [];
const link = new EditorLink({
  send: (message) => sent.push(message),
  open: (whole) => (text = whole),
  // As VS Code gets it: edits that are all for the text before the change.
  change: (change) => (text = apply(text, changeOf(editsOf(change), text.length))),
});

readline.createInterface({ input: process.stdin }).on('line', (line) => {
  const step = JSON.parse(line);
  if (step.message) link.received(step.message);
  if (step.type) {
    const inEmoji = (at) => /[\uDC00-\uDFFF]/.test(text[at] ?? '');
    let start = Math.floor(step.type[0] * (text.length + 1));
    let end = Math.min(text.length, start + Math.max(0, Math.floor(step.type[1] * 16) - 9));
    if (inEmoji(start)) start--;
    if (inEmoji(end)) end++;
    const change = changeOf([{ start, end, text: step.text }], text.length);
    text = apply(text, change);
    link.edited(change);
  }
  console.log(JSON.stringify({ sent, text }));
  sent = [];
});
