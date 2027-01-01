# Muninn's core, with s-comm's changes

Encrypted chat over Bluetooth that passes messages on from phone to phone.
Copied from [Muninn](https://github.com/libertyLutherMoffitt/muninn), version 0.10.0
(commit `3dc2ea6`, wire protocol 2), `android/core`. MIT, © 2026 Joshua Hammer, see
[LICENSE](LICENSE). What s-comm does with it is in
[S-COMM.md](../../S-COMM.md#7-muninn-over-bluetooth-android).

It's a copy and not a dependency, as s-comm needs changes that Muninn doesn't have.
Each is marked `s-comm:` in the code. The bytes on the air are the same, so
`WireVectorsTest` must keep passing.

- **Friends from Matrix** (`Mesh.friends`, `setFriends`, `pinFriend`, `moveFriend`): only
  people whose keys came through Matrix can write to us, and only what s-comm's chats
  show (no groups, files, games or linked devices). Other packets get no answer, so they
  come again later, once the key is there.
- **No takeover by Bluetooth address.** Muninn moves a chat, with its unsent messages, to
  a new key that shows up at the same address. Addresses are easily copied, so for
  friends only Matrix can say so.
- **Our own messages can't come back as theirs.** The encryption is the same in both
  directions, so a relay could turn a packet around. What isn't addressed to us is
  dropped.
- **Less often while alone.** After 10 minutes without anybody, known phones are tried
  every 5 minutes instead of every minute, and the loops run slower. `Node.poke()` ends
  that. Strangers' phones, which only pass things on, are only called again as
  `Node.mayRedial` says.

Left out: `Links`, `GameHost`, `SimNode` and `SimTransport`.

To take a newer Muninn, copy the files again, redo the changes above and update the
commit here. Run the tests with `./gradlew :muninn:test` in `android/` (after a first
`flutter build apk`, which makes `gradlew`).
