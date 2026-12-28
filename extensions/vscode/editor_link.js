// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

'use strict';

const { compose, transform } = require('./text_change.js');

/**
 * The editor's side of lib/s_comm/code_editor/editor_link.dart.
 *
 * One change at a time is on its way to s-comm. What is typed meanwhile waits,
 * joined into one.
 */
class EditorLink {
  /**
   * `send` takes messages for s-comm. `open` takes the whole text, and `change`
   * a change to make in the editor. Changes made that way must not come back
   * through `edited`.
   */
  constructor({ send, open, change }) {
    this.send = send;
    this.open = open;
    this.change = change;
    this.version = 0;
    this.sent = null;
    this.waiting = null;
  }

  /** Call with each change the user makes. */
  edited(change) {
    this.waiting = this.waiting ? compose(this.waiting, change) : change;
    this.sendWaiting();
  }

  /** Call with each message from s-comm, in order. */
  received(message) {
    if (message.type === 'open') {
      this.version = 0;
      this.sent = this.waiting = null;
      this.open(message.text);
      return;
    }
    this.version = message.version;
    if (message.type === 'done') {
      this.sent = null;
      this.sendWaiting();
      return;
    }
    let change = message.change;
    if (this.sent) [change, this.sent] = transform(change, this.sent);
    if (this.waiting) [change, this.waiting] = transform(change, this.waiting);
    this.change(change);
  }

  sendWaiting() {
    if (this.sent || !this.waiting) return;
    this.sent = this.waiting;
    this.waiting = null;
    this.send({ version: this.version, change: this.sent });
  }
}

module.exports = { EditorLink };
