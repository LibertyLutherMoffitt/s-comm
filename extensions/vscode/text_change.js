// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

'use strict';

// A change to a whole text, from its start to its end: a positive number keeps
// that many UTF-16 units, a negative one removes them, and a string is put in.
//
// lib/s_comm/code_editor/text_change.dart has the same functions, and the two
// have to agree on every case.

function add(change, part) {
  if (part === 0 || part === '') return;
  const last = change[change.length - 1];
  const joins =
    typeof part === 'string'
      ? typeof last === 'string'
      : typeof last === 'number' && part < 0 === last < 0;
  if (joins) change[change.length - 1] = last + part;
  else change.push(part);
}

/** `edits` are {start, end, text}, apart from each other, all for the same text. */
function changeOf(edits, length) {
  const change = [];
  let at = 0;
  for (const edit of [...edits].sort((a, b) => a.start - b.start)) {
    add(change, edit.start - at);
    add(change, edit.text);
    add(change, edit.start - edit.end);
    at = edit.end;
  }
  add(change, length - at);
  return change;
}

/** The change as {start, end, text}, all for the text before it. */
function editsOf(change) {
  const edits = [];
  let at = 0;
  let edit = null;
  for (const part of change) {
    if (typeof part === 'number' && part > 0) {
      at += part;
      edit = null;
      continue;
    }
    if (!edit) edits.push((edit = { start: at, end: at, text: '' }));
    if (typeof part === 'string') edit.text += part;
    else edit.end = at -= part;
  }
  return edits;
}

function apply(text, change) {
  let result = '';
  let at = 0;
  for (const part of change) {
    if (typeof part === 'string') result += part;
    else if (part > 0) result += text.slice(at, (at += part));
    else at -= part;
  }
  return result;
}

class Parts {
  constructor(change) {
    this.change = change;
    this.index = 0;
    this.used = 0;
  }
  get done() {
    return this.index >= this.change.length;
  }
  get text() {
    const part = this.change[this.index];
    return typeof part === 'string' ? part.slice(this.used) : null;
  }
  get keeps() {
    return this.change[this.index] > 0;
  }
  get length() {
    const part = this.change[this.index];
    return (typeof part === 'string' ? part.length : Math.abs(part)) - this.used;
  }
  skip(count) {
    this.used += count;
    if (this.length === 0) {
      this.index++;
      this.used = 0;
    }
  }
}

/**
 * What both changes become when the other one was made before them. Where both
 * put something in at the same place, that of `first` comes first.
 */
function transform(first, second) {
  const firstAfter = [];
  const secondAfter = [];
  const a = new Parts(first);
  const b = new Parts(second);
  while (!a.done || !b.done) {
    if (a.text !== null) {
      add(firstAfter, a.text);
      add(secondAfter, a.length);
      a.skip(a.length);
      continue;
    }
    if (b.text !== null) {
      add(firstAfter, b.length);
      add(secondAfter, b.text);
      b.skip(b.length);
      continue;
    }
    if (a.done || b.done) throw new Error('The changes are for different texts');
    const length = Math.min(a.length, b.length);
    if (a.keeps && b.keeps) {
      add(firstAfter, length);
      add(secondAfter, length);
    } else if (b.keeps) {
      add(firstAfter, -length);
    } else if (a.keeps) {
      add(secondAfter, -length);
    }
    a.skip(length);
    b.skip(length);
  }
  return [firstAfter, secondAfter];
}

/** One change that does `first` and then `second`. */
function compose(first, second) {
  const both = [];
  const a = new Parts(first);
  const b = new Parts(second);
  while (!a.done || !b.done) {
    if (!a.done && a.text === null && !a.keeps) {
      add(both, -a.length);
      a.skip(a.length);
      continue;
    }
    if (b.text !== null) {
      add(both, b.text);
      b.skip(b.length);
      continue;
    }
    if (a.done || b.done) throw new Error('The changes do not follow each other');
    const length = Math.min(a.length, b.length);
    if (a.text !== null) {
      if (b.keeps) add(both, a.text.slice(0, length));
    } else {
      add(both, b.keeps ? length : -length);
    }
    a.skip(length);
    b.skip(length);
  }
  return both;
}

module.exports = { apply, changeOf, compose, editsOf, transform };
