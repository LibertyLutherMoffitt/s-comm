<!--
SPDX-FileCopyrightText: 2026-Present s-comm contributors

SPDX-License-Identifier: AGPL-3.0-or-later

GitHub shows this file in place of the root README.md, which stays
FluffyChat's so upstream merges never conflict with it.
-->

<p align="center">
  <img src="readme/banner.png" alt="s-comm: Secure [matrix] Communication" width="100%">
</p>

<p align="center">
  <a href="https://github.com/LibertyLutherMoffitt/s-comm/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/LibertyLutherMoffitt/s-comm?style=for-the-badge&labelColor=120A16&color=D6AE57&label=release"></a>
  <a href="https://github.com/LibertyLutherMoffitt/s-comm/actions/workflows/release.yaml"><img alt="Build" src="https://img.shields.io/github/actions/workflow/status/LibertyLutherMoffitt/s-comm/release.yaml?branch=s-comm&style=for-the-badge&labelColor=120A16&color=D6AE57&label=build"></a>
  <a href="#-license"><img alt="AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-D6AE57?style=for-the-badge&labelColor=120A16"></a>
  <a href="https://matrix.org"><img alt="Matrix" src="https://img.shields.io/badge/%5Bmatrix%5D-client-D6AE57?style=for-the-badge&labelColor=120A16"></a>
</p>

<p align="center">
  <b>A [matrix] client for the ws42.top homeserver.<br>
  Built for the keyboard, dark by default, trimmed in gold.</b>
</p>

<p align="center">
  <a href="#-deploy">Deploy</a> &nbsp;⬢&nbsp;
  <a href="#-capabilities">Capabilities</a> &nbsp;⬢&nbsp;
  <a href="#-chain-of-command">Branches</a> &nbsp;⬢&nbsp;
  <a href="#-build-from-source">Build</a> &nbsp;⬢&nbsp;
  <a href="../S-COMM.md">Plans</a>
</p>

<p align="center">
  <img src="readme/chat.png" alt="s-comm on Linux: the room list and a group chat with replies and reactions" width="92%">
</p>

## ⬢ Capabilities

s-comm is a fork of [FluffyChat](https://github.com/krille-chan/fluffychat), rebuilt
for people who live at a desk: every end-to-end-encrypted chat, space and call that
FluffyChat has, plus the following.

<table>
<tr>
<td width="50%" valign="top">

**⌨️ Command from the keyboard**
- A vim mode in the style of [iamb](https://github.com/ulyssa/iamb): normal and visual
  mode in the composer, motions, operators, text objects and registers
- `j`/`k` and `Enter` in the room list, `-` back to it
- Alt+Up/Down through rooms, Alt+Shift+Up/Down through spaces
- Drafts survive switching rooms
- Send later: right-click or long-press the send button, or Alt+S
- Search with filters, also in encrypted rooms: `from:alice has:image in:general
  after:7d`. Ctrl+F for this room, Ctrl+Shift+F for all of them

</td>
<td width="50%" valign="top">

**🍉 Emoji, fast**
- `:shortcode:` completion for 1,900+ emoji; Tab cycles, Enter takes it
- `+:fire:` reacts to the last message without touching the mouse
- Pin quick reactions straight from the emoji picker with a right-click
- Hover a reaction to see who reacted
- The ws42 emoji pack is on from the start

</td>
</tr>
<tr>
<td valign="top">

**🎨 Your colours, everywhere**
- Presets: ws42, Discord, Signal, Telegram, Google Messages, Terminal (iamb), AMOLED
- Rune letters, with any of them
- Any main, background and accent colour
- Bubble shapes, message layouts, avatar shapes and sizes
- JetBrains Mono with ligatures and full colour emoji, bundled
- Look and chat settings follow you to every s-comm app you sign in to

</td>
<td valign="top">

**🛰️ Built for ws42.top**
- Android notifications through ws42's own push gateway, with the message text
- Notification hooks: small Lua scripts of your own that rewrite or hide notifications
- Password sign-in beside single sign-on
- Calls with fullscreen and a volume slider for each person
- Updates itself on Android, Windows and Linux; on NixOS an icon counts what's new
- No extra title bar on tiling Wayland compositors

</td>
</tr>
</table>

<table>
<tr>
<td width="50%"><img src="readme/emoji.png" alt="Typing +:fir shows a compact list of matching emoji"></td>
<td width="50%"><img src="readme/looks.png" alt="The style settings: colour presets, s-comm looks and the font"></td>
</tr>
<tr>
<td align="center"><sub><code>+:fir</code> → Tab → Enter: a 🔥 on the last message</sub></td>
<td align="center"><sub>Presets, any colour, and the font</sub></td>
</tr>
</table>

<p align="center">
  <img src="readme/login.webp" alt="The sign-in screen: a see-through dark card over the ws42 watermelon painting" width="62%"><br>
  <sub>Signing in over the ws42 watermelon</sub>
</p>

## ⬢ Deploy

Grab the newest build from **[the latest release](https://github.com/LibertyLutherMoffitt/s-comm/releases/latest)**.
After that, s-comm keeps itself up to date. Turn on **Settings > Get unstable updates**
to also get unstable builds: big changes, before anyone has tested them on Android.

| Platform | File | Notes |
| --- | --- | --- |
| **Android** | `s-comm-<version>.apk` | Allow installs from your browser once. Updates take one tap. |
| **Windows** | `s-comm-<version>-windows-x64-setup.exe` | Installs for your user, no admin needed. A `.zip` is there too. |
| **Linux** | `s-comm-<version>-linux-x64.tar.gz` (or `arm64`) | Unpack into its own folder and run `s-comm`. |
| **Web** | `s-comm-<version>-web.tar.gz` | Serve the folder as the site root. |
| **NixOS** | the flake | See below. |

### NixOS

```nix
# flake.nix
inputs.s-comm.url = "github:LibertyLutherMoffitt/s-comm/stable";
# Leave s-comm's nixpkgs alone: it needs a newer Flutter than most pins.

# in your configuration
environment.systemPackages = [ inputs.s-comm.packages.${pkgs.system}.default ];
```

Or try it first: `nix run github:LibertyLutherMoffitt/s-comm/stable`

Nix builds don't update themselves. A small icon at the bottom of the space rail
counts the releases (or, on the `s-comm` branch, the commits) you don't have yet.

## ⬢ Chain of command

| Branch | Holds | Follow it for |
| --- | --- | --- |
| **`stable`** | Releases only. Moves to each one on its own. | Only what was tested and built |
| **`s-comm`** | Every change as it lands | The newest features, and the newest bugs |
| **`main`** | An untouched copy of upstream FluffyChat | Merging upstream in |

## ⬢ Build from source

You need [Flutter](https://flutter.dev) and [Rust](https://www.rust-lang.org/tools/install),
or just Nix.

```sh
git clone https://github.com/LibertyLutherMoffitt/s-comm.git
cd s-comm
flutter run                # or: nix develop, then flutter run
nix build .#s-comm-linux   # the Linux app, the way NixOS gets it
```

For the web, run `./scripts/prepare-web.sh` once first, or `nix build .#s-comm-web`.

Pushing a `vX.Y.Z` tag builds every platform, publishes the release and moves `stable`.
So does merging a PR labelled `release`, and one labelled `unstable` publishes an
unstable pre-release instead ([S-COMM.md](../S-COMM.md) says when).
s-comm's own code lives in `lib/s_comm/`; FluffyChat's files only get small hooks
marked `// s-comm:`, so the weekly upstream merge stays painless.
[S-COMM.md](../S-COMM.md) has the plans and the reasons behind them.

## ⬢ License

s-comm is a modified version of [FluffyChat](https://github.com/krille-chan/fluffychat)
by Christian Kußowski and contributors, and like it is licensed under the
[GNU AGPL 3.0 or later](../LICENSE). The bundled fonts are
[JetBrains Mono](https://www.jetbrains.com/lp/mono/) and
[Noto Color Emoji](https://github.com/googlefonts/noto-emoji), both under the
SIL Open Font License. See [PRIVACY.md](../PRIVACY.md) for what s-comm stores and sends.

<p align="center"><sub>⬢ ⬢ ⬢</sub></p>
