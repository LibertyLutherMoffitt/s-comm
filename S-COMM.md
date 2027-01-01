# s-comm: plan and decisions

s-comm is our fork of [FluffyChat](https://github.com/krille-chan/fluffychat) for the
ws42.top Matrix homeserver. This file collects what we want to build, how feasible
each piece looks, and the decisions and recommendations reached so far. It's meant to
be read before starting work, and kept up to date as things get decided.

Started 2026-12-16 as a plan. Most of it is built by now: [Status](#status) says what is,
and the feature list has the details and the reasons.

---

## Scope

- **Platforms:** Android, web, Windows, Linux.
- **Not Apple.** iOS and macOS users stay on FluffyChat. Everything s-comm sends must
  stay standard Matrix so they keep seeing it properly. Pure novelties like Go Secure
  are the exception.
- **Approach:** a long-running fork, worked on by three people using Claude. It's a
  multi-month project.

---

## Status

Done in the "s-comm feature batch" PR: rebrand (Android, web, Windows),
s-comm CI builds and tag releases, update check against our releases,
readable encrypted push notifications plus a lock-screen setting, password
login beside SSO, ws42 login background, reactions sorted by count, quick
reactions in account data, the #general:ws42.top emoji pack by default, emoji
search/recents/favourites, :shortcode: and +:shortcode:, right-click menus,
calmer select mode, keybinds and a vim mode (iamb-style), themes (presets,
colours, AMOLED, bubble shapes, layouts, avatar shape/outline/size, Linux
system font), sharper avatars, call fullscreen and per-person volume, Sygnal
payload fixes, in-app video playback on desktop and web, dark and brass by default (not
the system's colour; Settings > Style still offers that one)
(sign-in always dark, on a see-through card), and look and chat settings
shared between your s-comm apps through account data
(`top.ws42.scomm.settings`; device-only settings listed in
lib/s_comm/settings_sync.dart).

**Scheduled messages: done** (`lib/s_comm/scheduled_send.dart`). Right-click or
long-press the send button, or Alt+S. They stay on the device that wrote them and
it sends them, so the server isn't involved: Android sets an exact alarm that
starts s-comm in the background; on web and desktop s-comm has to be open, or
they go out when it is next opened. Text only (also replies and threads).
`USE_EXACT_ALARM` is restricted on Google Play, should we ever ship there.
In a Go Secure bubble they are sealed when sent, and only ever go to people who
were in the bubble they were written in: if it's gone, they wait for you.

Also done: Go Secure (item 8, lib/s_comm/go_secure/).

Search with filters, like Discord's (lib/s_comm/search/): `from:`,
`mentions:`, `has:`, `in:`, `before:`/`during:`/`after:`, `filename:`, `ext:`
and `is:`, quotes, and `-` to leave something out. In one room, a space or
everywhere. It reads and decrypts the history on the device, since the server
can't search encrypted rooms, so going far back takes a while. Not used: the
server's own search, which would be faster in unencrypted rooms.

UX batch (2026-12-23): right-click
without select mode, Escape scrolls to the newest message and closes
Ctrl+K, Android back closes the image viewer, double-tap zoom and an image
menu, videos playing in the chat (and starting sooner), names beside
messages, an icon-coloured default look, reaction size, reply and chat-list
thumbnails, pictures in Android notifications, bigger emoji-only messages,
spell checking with iamb's `z=`, sender-made link previews (MSC4095, not for links
that look like they work once or hold a secret, as the preview would use them), the
key-check dialog off by default, quieter file sending, read markers in
DMs, and a whole-width chat setting.

Done since: notification hooks (see [6b](#6b-notification-hooks-custom-transforms)).

Second bug batch (after v0.2.0): Settings > s-comm > Check for updates (installs a
waiting update too); Android's back swipe closes a picture or dialog before
it leaves the chat (`SCommMaterialPage`, lib/s_comm/page_route.dart); pushes
keep the app awake while they are handled (lib/s_comm/push_awake.dart), and
a notification that could only say "New message" shows the real message
once its key arrives (lib/s_comm/late_decryption.dart).

Also done: a browser for your rhysfuller.com Feed ([6d](#6d-feed-articles)) and a bar for
the games in a chat ([6c](#6c-game-cards)).

Third bug batch (after v0.2.1): Translate in the right-click menu, and a Translate
that says why nothing can translate here instead of hiding (on desktop and web there's
no translator on the device, and encrypted chats only use the server once allowed); a
tap beside a message picks or unpicks it in select mode; Alt+Up/Down (and vim's
gt/gT) scroll the room list to the room they open (`SCommRoomList.reveal`); "Show
rooms in spaces like chats" (Settings > s-comm > Chat list,
lib/s_comm/space_rooms_as_chats.dart); line breaks in plain text and simple bot HTML,
which FluffyChat's HTML renderer ran together (lib/s_comm/line_breaks.dart); "Copy
image" on pictures (lib/s_comm/copy_image.dart; Linux has its own clipboard channel in
linux/my_application.cc, as the pasteboard plugin only reads pictures there); main
space emoji packs everywhere ([6m](#6m-main-space-emoji)); and GIFs
([6n](#6n-gifs)).

"Everything app" batch, each part off until it's turned on, and not tested on a phone
yet: a page with all your games and Android Home screen widgets
([6h](#6h-your-games-and-the-home-screen)), cards ([6i](#6i-cards)), and events and
reminders ([6j](#6j-events-and-reminders)).

Fourth bug batch (items 18-23): at most five quick reactions, sorted by dragging
them in the emoji picker's row (`SCommQuickReactions.max`); custom emojis in the
emoji picker (`lib/s_comm/custom_emoji.dart`): a row of the room's packs, found by a
search too, typed into a message as `:shortcode:`, and usable as reactions and quick
reactions (their `mxc:` address, as a reaction with a sticker already was); Exit
s-comm in the account and settings menu, which also quits the tray (desktop) or the
app (Android); `/rain` with any emoji, also ones newer than the picker's, and 🟣 rain
plays Gojo's Hollow Purple instead; spoilers written `|| like this ||`, and pinned
messages and thread summaries that hide spoilers as the chat list does; the small
call window can be dragged anywhere (`lib/s_comm/call_window.dart`); and "Show rooms
in spaces like chats" with rows of their own height, as the space's list squeezed
the chat list's item into its 40 pixel rows.

The emoji picker also has the 296 emojis up to Unicode 16 that emoji_picker_flutter's
set leaves out (🟣, 🩷, the people without a gender and more), each in its place, in
`lib/s_comm/emoji_additions.dart`, which `scripts/s-comm-emoji-additions.py` writes
from emojibase-data (see the script for how to run it again; newer emojis wait for
`assets/fonts/emoji/NotoColorEmoji.ttf` to draw them). `sCommEmojiSet` is that set,
and `sCommPickerConfig` gives the picker it, no tab of recent emojis (s-comm's own
row is the one that counts) and more columns in a wide window.

Also done, not tested on a phone yet: timed mutes ([6o](#6o-timed-mutes)),
nicknames ([6p](#6p-nicknames)), photo albums ([6q](#6q-photo-albums)), the storage
page ([6r](#6r-storage)), the picture editor's tools ([6s](#6s-picture-editor)) and
wallpapers per chat ([6t](#6t-wallpapers-per-chat)).

Chat over Bluetooth with Muninn ([7](#7-muninn-over-bluetooth-android)) is built for
Android, off by default, and wasn't on a real phone yet.

Still open: auto-translating whole rooms, Muninn on Linux and Windows.

**Settings:** everything s-comm adds is in Settings > s-comm
(`lib/s_comm/s_comm_settings_page.dart`), in sections that open with a tap. Put new
s-comm settings there, not on FluffyChat's pages. Only Look is in two places: it's also
in Change your style, as the same widget (`SCommLookSettings`).

Keep s-comm code in lib/s_comm/ and keep edits to upstream files to small,
commented hooks (`// s-comm:`), so merging FluffyChat stays easy. To put something
around one of FluffyChat's widgets, write an extension and add a call after it
(`.withSCommCallError(error)`), so its code isn't indented anew. What s-comm adds to
writing and sending in a chat is in `SCommComposer` (`lib/s_comm/composer.dart`).

## Feature list

Roughly in the order we plan to build them. Feasibility assumes the current FluffyChat
codebase.

### 1. Foundations (do first)

- **Rename and rebrand to s-comm.** See [Naming](#naming-and-identifiers).
- **Builds:** CI that produces a signed Android APK, Windows and Linux builds, and the
  web build.
- **Android push notifications.** See [Push notifications](#push-notifications-android).
  Include showing decrypted message text in notifications (see
  [Show the actual message](#show-the-actual-message-not--new-message-in-fluffychat)).
  Without this, the Android app gets no notifications while it's in the background, so
  it can't come later.

### 2. Quick wins (easy)

- **Offer password login alongside SSO.** FluffyChat's
  `lib/utils/sign_in_flows/check_homeserver.dart` jumps straight to SSO whenever the
  homeserver advertises `m.login.sso`, and only shows the username/password form when
  it doesn't. ws42.top advertises both (rhysfuller.com SSO and passwords). Not
  everyone on ws42.top has a rhysfuller.com account, though everyone who has one has
  their `matrix_username` set. So the login screen should show the SSO button(s)
  *and* the password form, like Element does.
- **ws42 login background.** Use `ws42.png`, the watermelon picture behind Element
  Web's login on ws42.top, as the background of s-comm's login screen.
  - Source: `modules/style/wallpapers/ws42.png` in the NixOS config repo (PNG,
    1536×1024, 2.3 MB). Element serves it at `https://ws42.top/custom/welcome-bg`.
  - Add it under `assets/` and declare it in `pubspec.yaml`. Convert it to WebP or a
    good-quality JPEG first; 2.3 MB is heavy for the web build.
  - Keep it in s-comm's own branding code, so upstream merges don't conflict.
- **Sort reactions by count.**
- **Customizable default (quick) reactions.** Store the list in Matrix *account data*
  so it follows you to every device.
- **Built-in syndicate emoji pack.** FluffyChat already supports MSC2545 image packs.
  - Put the pack in a ws42.top room as room state and mark it as a global pack. Every
    FluffyChat user gets it then, with no code at all.
  - s-comm then only needs to turn that pack on by default.
  - Don't bake the images into the app, or every new emoji needs an app release.
- **Element Call UI** fullscreen options (stream too), and individual sound control on the stream
  - per-participant volume, scaled by percentage
- **Better in-app/browser video playback.** Today it's missing or low quality.
- **Emoji picker:** search emojis, a recent emojis row, and favorited emojis.
- **desktop/web** for friendly right click functionality instead of hold left click
  - also the select messages mode much more intentional to inter, because it's visually annoying on web/desktop
- **encryption silliness and confusion**: 
  - when I first send a message in a encrypted room with multiple room with multiple recipients on this client
    it says my message is encrypted and can only be read by person x, despite everyone in the room being able to actually read it
  - Done: the dialog lists the people whose encryption key this device hasn't sent to
    before, and now says so. Only the English, Norwegian and German texts are updated.

### 3. Keybinds (desktop/web), medium

- Flutter has proper keyboard shortcut support.
- Easy ones: jump to room, reply, react, edit last message.
- Full vim/iamb-style navigation is harder, because Flutter's focus handling fights you.

### 4. Graphical overhaul with themes (more than 2), easy to medium

- Flutter's theming makes adding themes simple.
- The real cost is merges. A broad visual overhaul touches many files, so every
  FluffyChat update conflicts with it. Keep theme code in **our own files**, and change
  upstream's widgets as little as possible.
- **Custom theme ideas:**
  - Customizable themes: main color, background color, and one or two accent colors,
    with a couple of presets chosen by Claude.
  - Message bubble shapes: square, none (more like Discord), round, hexagonal, and
    other options.
  - Message layout: all messages on the left; alternating (with my messages on the
    right or the left); all on the right; all centered.
  - AMOLED mode: everything the darkest possible black except the text, no profile
    pictures.
  - Rune letters: a switch of its own (`SCommLook.runes`) that stays with any preset. The
    AMOLED Runic preset brings runes as its font instead, and they leave with it.
  - Profile pictures on or off.
  - Presets that make the app look generally like other apps: Discord, Signal,
    Google Messages, etc.
- **Use the system font on Linux.** Flutter on Linux ignores the system font setting.
  It asks for Roboto, then falls back through Ubuntu, Cantarell, DejaVu Sans and others,
  so systems without those fonts end up in DejaVu Sans. Fix: at startup, look up the
  system's default sans font (fontconfig or GTK's `gtk-font-name`) and set it as the
  theme's `fontFamily`. Android and Windows already default to the system font.
  Optionally add a font setting.
- **Sharper avatars on Linux.** FluffyChat's Linux builds draw with Flutter's Impeller
  renderer in OpenGL mode. Avatar circles come out with jagged edges, and shrunken
  photos look grainy. The server isn't the cause: Synapse serves proper thumbnails at
  320px and up. Options:
  - Decode avatars at their on-screen size with `cacheWidth` or `ResizeImage`. The
    decoder then does high-quality downscaling, which removes most of the grain.
  - Draw the avatars already clipped round, or turn on multisampling in the Linux
    runner if Flutter allows it.
  - Keep Flutter up to date; Impeller on Linux is still improving.
  - Impeller can't be switched off in release builds; both the engine-switch
    environment variable and `--enable-impeller=false` are ignored.

### 5. Translation (like Microsoft Teams), done; auto-translate still open

Makes practicing Norwegian (Bokmål) and Esperanto easier. It translates between Norwegian
Bokmål, Latin, Esperanto, German and English, only when asked: received messages (one or
several) and your own draft before sending.

**Where the code is:** `lib/s_comm/translation/`, with small hooks in `chat_view.dart`,
`chat_input_row.dart`, `events/message.dart` and `matrix.dart`
(sign-out), and strings in `lib/l10n/` (en, nb, de, eo, la). Tests: `test/s_comm_translation_*_test.dart`.

**Engines** (`TranslationEngine`; `TranslationService` uses the first ready one and falls
back to the next):

1. **The phone:** Android 12+'s `TranslationManager`, through `TranslatorChannel.kt`. The
   text stays on the phone. A system service from the phone maker does the work, and many
   phones have none. The user downloads languages in the phone's settings; asking for one
   that isn't there is refused.
2. **A server:** [LibreTranslate](https://github.com/LibreTranslate/LibreTranslate)'s API, on
   every platform. It has no Latin, and goes through English for pairs without it.
   - The default is `https://rhysfuller.com/translate`, for anyone with an account there
     (docs/translate.md in that repo). Clear the address in Settings → s-comm to use none.
   - It answers 401 and says where to sign in. The app opens the browser once per device
     (OAuth code with PKCE) and then renews its access by itself. The server gets no text
     before that. Settings → s-comm has a sign-out, and logging out of the last Matrix
     account signs out here too (and of the games and the Feed).
   - None by default on the web: the site has to allow the web app's `auth.html` address
     first.

"Translate with" in Settings → s-comm turns the order around.

**Encrypted rooms don't use the server** unless the user allows it ("Use the server in
encrypted rooms", off by default), because it can read the text. That covers language
detection too, which otherwise asks the phone (`TextClassifier`, Android 10+) and then the
server.

**Go Secure never uses the server**, whatever that setting says: not while a bubble is on, not
when its key is lost or somebody else just ended it, and not while a sealed message is being
edited. Go Secure messages themselves can't be translated.

When a pair isn't ready, the dialog says why and offers what helps: a download, the sign-in,
or allowing the server. If no engine has the pair, a received message can go to the phone's
translator app (`ACTION_TRANSLATE`), with a warning in encrypted rooms.

**Seen on a Pixel 9 (Android 17):** its service offers Norwegian (as `no`), German and
English, but not Latin or Esperanto. Detection got all five languages right.

**Later:** auto-translate a whole room; an LLM engine, the likeliest way to get Latin.
Translate is in the right-click menu since the third bug batch.

### 6. Calls: always use Element Call, medium (mostly done already)

- **FluffyChat already has Element-compatible calls.** Since 2.10, its calls use
  MatrixRTC, the same system as Element Call, on LiveKit. They work with Element users
  and with our LiveKit server.
- **Why our calls still fall back to Jitsi:** Element Classic (the old Android/iOS app)
  never got Element Call, so any group call started from Classic is a Jitsi call.
  Element Web on ws42.top is already set to Element Call only. The real fix is getting
  people off Element Classic.
- **For s-comm:** make sure it always uses MatrixRTC calls, never Jitsi widgets, and
  that the call button shows in every room where it should.
- **Server side** (done 2026-12-16): ws42.top advertises its call setup in two ways:
  - MatrixRTC transports at `/_matrix/client/v1/rtc/transports`;
  - the legacy `org.matrix.msc4143.rtc_foci` entry in `.well-known`.

  lk-jwt-service runs as a Synapse application service, and Synapse forwards token
  requests at `/rtc/livekit/*` to it.
- **Calls with Element Call** (fixed 2026-12-31, `lib/s_comm/rtc_interop.dart`):
  Element Call 0.30 (in Element 1.12.38) differs from what FluffyChat expected, and
  s-comm now follows it:
  - its membership names the SFU itself (`{"type":"livekit","url":"wss://…"}`), not a
    JWT service, so s-comm joined with an empty service URL and failed. s-comm now
    takes its own homeserver's transports first;
  - it publishes through the homeserver (`/_matrix/client/v1/rtc/livekit/get_token`),
    where its LiveKit identity is a hash (`sha256(["@user", "member id"])`, unpadded
    base64), not `@user:server:DEVICE`. Keys and tiles are looked up under every
    identity a member can have. s-comm itself still takes its token from `/sfu/get`
    where the homeserver has a JWT service, so that it is `@user:server:DEVICE`,
    which every client finds; it falls back to `get_token`. Its membership names
    both the SFU (first, so Element connects there only once) and the service;
  - its key events have `media_key` and `member_id` and no `session`, which s-comm
    failed to read, so it never had Element's keys;
  - it only rings for a notification that refers to the caller's membership event
    (`m.relates_to`), with `slot_id`;
  - a voice call is `"audio"`, not `"voice"`;
  - it encrypts only in encrypted rooms; s-comm encrypted every call;
  - each member publishes on its own homeserver's SFU and listens on the others'.
    s-comm now also listens on the SFUs of those from other homeservers
    (`lib/s_comm/call_remote_sfus.dart`).
  Not done: Matrix 2.0 sticky memberships (Element Call's `matrix_2_0` mode, off by
  default and needing sticky events on the homeserver), Element Call's reactions
  (`io.element.call.reaction`), and key index 255, which libwebrtc can't hold
  (Element Call counts to 255; s-comm wraps at 254).
- **Calls don't end by themselves** (2026-12-31): a two-person call stays open when
  the other one drops out, so they can rejoin. Only a declined ring ends it.
- **Switching between full screen and the small window** (fixed 2026-12-31,
  `lib/s_comm/call_window.dart`): the two built different widget trees, so the
  call page was unmounted, which left the call and joined it again (drops on Dec 30,
  from #34). One tree now, with a regression test. A call's leaving is also awaited
  by the next join, so an old connection or leave can't land after it.
- **Screen sharing on Windows:** flutter_webrtc shares nothing there without a chosen
  screen or window, so s-comm shows LiveKit's picker, then asks about sound: a
  window's app only, or every sound but s-comm's for a screen.
- **Screen sharing on Linux (Nix build):** two patches to flutter_webrtc in `nix/`.
  - `flutter_webrtc-wayland-single-portal.patch`: one portal picker under Wayland
    instead of two. It also has to settle libwebrtc's kept answer to "does PipeWire
    work?" first: making the screen list while faking X11 once poisoned that answer
    and crashed every share under Jay with Xwayland (fixed 2026-12-30).
  - `flutter_webrtc-app-audio.patch`: screen share with the sound of one app. Before
    the portal, s-comm asks which app's sound to send (the last pick comes first),
    and records only that app's playback streams through libpulse, so the call's own
    sound isn't echoed back. An app that runs another (java, python, wine) is named
    by what it runs, like "Minecraft". "Every sound" takes all apps but s-comm.
    `S_COMM_APP_AUDIO_DEBUG=1` prints its level each second.
    Other builds share without sound. The portal doesn't say which app owns the
    window you picked, so the app is asked for.

### 6b. Notification hooks (custom transforms)

- Let the user add custom hooks: given a notification s-comm is about to show, run a
  user script that transforms it, and show the script's output instead of the
  original. Example:

  ```
  Input:
  Sintfoap: personally, I believe there's a simple solution to the homeless problem

  Output:
  Sender: Sintfoap
  WC: 11
  Random word: Homeless
  ```
- Feasible because s-comm builds its notifications itself after fetching and
  decrypting the event (see Push notifications), so the hook runs on the device and
  message text never leaves it.
- **Done (2026-12-23)**, in `lib/s_comm/notification_hooks/`, set up in Settings →
  s-comm → Notifications → Notification hooks. Decisions:
  - **Language:** Lua 5.3, run by `lua_dardo_plus`. It's pure Dart, so it works the
    same on every platform and in Android's background isolate. Its string patterns
    aren't Lua's, so we have our own (`lua_pattern.dart`). It has no `goto`.
  - **What a hook can do:** change `notification.title`, `sender` and `body`, return a
    text to show instead, or return `false` to hide the notification.
  - **Pictures:** Android notifications show the picture itself only while no hook
    changed the text, so a hook that hides what was sent hides the picture too.
  - **Several hooks** run in order, each on the result of the one before.
  - **Sandbox:** no files, network, modules or `load`. A script is stopped after
    500,000 steps or half a second, whichever comes first.
  - **A hook that fails is skipped**, and the notification is shown without it.
  - **Synced** with the other s-comm settings, so homeserver admins can read them.
    Account data isn't end-to-end encrypted, so whoever runs the server could also
    add or change a hook. Each device therefore only runs scripts that were written
    or allowed on it. What's allowed is stored on the device, by the script's exact
    text. The server can still remove, reorder or switch your allowed hooks.
- Hooks don't touch incoming call screens on phones, or the generic notification shown
  when a push can't be loaded at all.
- `lua_dardo_plus` is pinned to an exact version, because the sandbox extends one of its
  internal classes. Check `test/s_comm_notification_hooks_test.dart` when updating it.

### 6c. Game cards

- A rhysfuller.com game link shows as a card with the board, whose turn it is and a
  Play button (`lib/s_comm/game_cards/`). The message stays a plain link, so
  FluffyChat and Element users see that.
- **Live boards:** 3D, Infinite and Quantum Tic-Tac-Toe, Acquire, Hnefatafl and
  Senet, whose state the site shows to anyone. A card on screen asks again every 10 seconds, slowing to
  every 2 minutes while nobody moves.
- **No board yet:** Power Grid, Valhalla, Strait, Diplomacy and Ravenletters, whose state the site only gives signed-in players, and MMM. Their
  cards have the name and a Play button. A board needs a public read-only endpoint
  on the site, like `/api/hnef/<id>/public/`.
- **Played in the app:** the three Tic-Tac-Toe games, Acquire, Hnefatafl and Senet. Play
  on a card opens the board over the chat, and "Start a game" in the composer's + menu (under S-Comm Extras) makes a game and sends its
  link. People on other apps, or with cards off, play the same game in the browser.
  - The site has no accounts for Tic-Tac-Toe. A seat is a secret kept on the device
    that took it (`game_seats.dart`), so a game can't move to another device.
  - Quantum Tic-Tac-Toe has no rules on the server. `quantum_ttt.dart` copies the ones
    in the site's `qttt_game.html`, so a change there has to be made here too.
  - Acquire, Hnefatafl and Senet use your rhysfuller.com account. You sign in once in
    the browser (OAuth with PKCE, `site_account.dart`) and get a token with the site's
    `play` and `feed` scopes, which only open these games and your Feed's articles (6d).
    The web version can't sign in, so it opens the browser. The site says which moves are
    legal, so s-comm has no rules for them.
  - Sign-ins (this one and the translation server's) are kept in the system's keyring. A
    Linux desktop without one (no Secret Service, as on a bare NixOS) keeps them
    unencrypted in the app's settings instead (`sign_in_storage.dart`). A keyring that is
    only locked still gives an error.
  - Senet's special squares have the site's symbols (`senet_house.dart`), and a piece on
    one wears it too.
- **Who is who** (`game_people.dart`, `site_link.dart`): people can link their Matrix ID to
  their rhysfuller.com account. Then the games show their Matrix names, and you start a
  game by picking people from the chat. s-comm offers to link yours, and never does it by
  itself.
  - The site gives a hash of each player's linked name, and s-comm compares it with the
    chat's members. So the site doesn't learn who is in a chat, except the ones you pick
    as opponents, and nobody learns a stranger's Matrix ID.
  - The site doesn't check that a Matrix ID is really yours.
- **Still played in the browser:** the other games. The ones with accounts need the site
  to let the `play` scope into their API, and a board here. MMM needs no account, but its
  battle rules only exist in the site's JavaScript.
- A switch in Settings → s-comm turns cards off, since loading one shows the site
  your IP address.
- **Games bar** (`game_bar.dart`): a game link scrolls away, so a bar floats at the top of
  a chat until its game is over. It has a light on it when it's your turn. One game
  opens with a tap, and several open a menu, yours first. The X takes a game off the bar
  on this device only.
  - The device remembers the games it has seen in each chat (`games_in_chat.dart`), from
    links up to 30 days old, and follows the newest five. It asks the site every 10 to 40
    seconds while the chat is open, so a chat that isn't open doesn't show a light.
  - In group chats it leaves out games between other people that you can't join.
  - In Acquire, Hnefatafl and Senet it only knows your turn when you're signed in.

### 6d. Feed articles

- **The Feed browser** (`lib/s_comm/feed/`) is off until you turn on Feed in
  Settings → s-comm. Then it's in the rail with your spaces and in the menu behind your profile
  picture. It has your ranked articles, Trending, Read later, a search, and filters for
  unread and category. Articles open in the app, where you can star them, save them for
  later or send them to a chat. Reading one marks it read.
  - It uses the same sign-in as Acquire, with the site's `feed` scope. The site has to
    let that scope do more than list articles. Until it does, articles show their summary and
    a button for the browser, and the rest says it isn't available yet.
  - Pictures have their own switch, off by default: they come from each article's own
    site, which would see your IP address.
  - Weights, modes, keywords and sources stay on the site.

- "Share an article" in the composer's + menu (under S-Comm Extras) lists your rhysfuller.com Feed, with a
  search, and sends the article you pick (`lib/s_comm/feed_share/`). It uses the same
  sign-in as Acquire, so the web version doesn't have it.
- The message is the title, linked to the site's own share page
  (`/feed/share/<id>/`), which works without an account. The card under it is an
  ordinary sender-made link preview, so there is nothing special to receive.
- From the site: the Feed's share button opens the phone's share sheet, with s-comm in
  it. Links shared into s-comm from any app get a preview too.

### 6e. Wordle and Quotes

- rhysfuller.com's two daily games (`lib/s_comm/daily_games/`). Each has its own switch in
  Settings → s-comm, off at first. Then it's in the rail with your spaces and in the menu
  behind your profile picture, like the Feed.
- They use the same sign-in as Acquire, through the site's `/api/play/wordle/` and
  `/api/play/quotes/`. It's the same round you'd play on the site or with the Matrix bot,
  and it counts for the same streaks.
- A guess says which day it's for, so the site can refuse one that came after midnight.
  When an answer gets lost, s-comm asks how the round stands before you can guess again.
- Wordle's Hint button is the site's solver, filled in with your guesses: it lists the
  words that still fit, and tapping one types it.
- **Results in a chat** (`daily_result.dart`): "Compare in a chat" on a finished round
  sends how you did. The newest message about a round shows a card with everyone's, the
  best first. It has Wordle's colours but no letters, and for Quotes the number of tries
  but not the names.
  - It only knows the results sent to that chat, among the messages loaded. The site has
    everyone's (`/api/wordle/results/`, `/api/quotes/results/`), but not under
    `/api/play/`, where the app's sign-in works.
  - Other apps show the usual coloured squares. In a Go Secure bubble it's sealed text
    without the card. Anyone could send a made-up result.

### 6f. Formatting and message effects

- **Markdown** (`lib/s_comm/formatting/markdown.dart`): typed text goes through
  `sCommMarkdown`, the SDK's Markdown with its mistakes fixed (`<` and blank lines in code,
  double line breaks, formulas over several lines, prices taken for formulas). Messages
  without formatting keep their line breaks. Enter in a list starts the next item at the
  cursor.
- **LaTeX** (`maths.dart`): `$x^2$` in a line, and `$$...$$` on lines of its own. Sent as
  `data-mx-maths`, as the Matrix spec says, with the source as code for apps that can't
  draw it. Drawn by `flutter_math_fork`, without a browser or the network. What isn't
  valid LaTeX is shown as code. `\( \)` and `\[ \]` work too, as chatbots write them.
  - **Copy LaTeX** is in the message's right-click menu, for the formula under the mouse or
    else all of them, and in the ⋮ menu of a selected message.
- **Timestamps** (`timestamps.dart`): `<t:1798914600:R>` as on Discord, with its letters
  (`t T d D f F R`), or "Insert a time" in the composer's + menu (under S-Comm Extras). Everyone sees it in their
  own time zone, and `R` ("in 3 hours") keeps up. On by default since 2026-12-30;
  Settings → s-comm → Messages turns it off.
  - The + stays beside the message field while there's text in it, so a time can go in the
    middle, but not in a reply or an edit, where FluffyChat hides it.
  - The message's HTML has `<time datetime>` with the time in UTC inside, which is what other
    apps show. The plain text keeps what was typed, so it can be edited, and that's what
    Element's notifications show. Typed in another app, s-comm still draws it.
- **Preview** (`composer_preview.dart`): above the message field while the message has
  formatting, with what's wrong with a formula. Settings → s-comm → Messages turns it off.
- **Previews** (`plain_preview.dart`): the chat list, notifications, search results and the
  thread button show a message without its formatting. The SDK's `removeMarkdown` would read
  the text as Markdown once more and mangle "$5/$6" and `<int>`, so use `sCommPlain` instead.
- **Code** (`languages.dart`, `language_words.dart`): blocks are coloured by the `highlight`
  package, and our own languages (Domain, cRust, Weave) by a small tokenizer, as that
  package's grammars can't look at what's around a word. The words are copied from the
  languages' repositories, so new builtins have to be added here. Every block has a button
  that copies it.
- **Effects** (`lib/s_comm/message_effects.dart`): `/confetti`, `/snow`,
  `/explosion` and `/rain :emoji:`, with or without a message. They send an ordinary message with the emoji in it and
  `top.ws42.scomm.effect`. An effect plays once, over the open chat, for messages that
  just came in or were unread when you opened it (up to two days old).
  - Settings → s-comm → Messages turns them off, and so does the system's switch for
    animations.
  - `/rain` takes any emoji, also a custom one, whose `mxc:` address then goes into
    `top.ws42.scomm.effect_drop`. A word that is no emoji rains 💧 and keeps the
    word. Raining 🟣 plays Hollow Purple: Blue and Red meet and the purple mass
    tears up through the chat (`SCommHollowPurple`, 6.5 seconds).
  - In a Go Secure bubble only the emoji is sent, sealed.

### 6g. Shared code (a test, off by default)

Files that everyone in an encrypted chat can edit at once, in
`lib/s_comm/code_editor/`. Switch it on under About > Advanced configurations >
Shared code (test); it's then in the chat's menu. It's the first step
towards code rooms: chats for working on a project together.

- **Merging:** `SharedProject` on [crdt_lf](https://pub.dev/packages/crdt_lf): one
  document with the files' names and a text for each file, so everything has one
  version and syncs at once. Undo only takes back your own edits.
- **Folders** are in the files' names (`game/snake.py`). One that was made by hand, or lost
  its last file, also has an entry of its own (`game/`), so it stays when it's empty. The
  list makes, renames, moves and deletes them.
- **Saving:** `CodeSaves`. Save, Ctrl+S, or the last one closing the page sends an event
  that points to an encrypted, zipped file with the whole project and its history. Saves are related (`top.ws42.scomm.code.save`) to the
  event that made the room, so the server lists them without going through the chat.
  Saves made apart are merged. Nothing is saved when the app is killed before that.
- **Saves are silent** (decided 2027-01-01). The server counts every encrypted message as
  unread and wakes phones for it, as it can't see that it's only a notice. So a save has an
  event type of its own, `top.ws42.scomm.code.save`, with what it says encrypted as in a
  message. No push rule matches that, and the chat doesn't show it; "Saved versions" does.
  s-comm from before that (unstable.17) doesn't see these saves. Its own, which were
  messages, are still read.
- **Who joins later** can't read earlier saves, like the chat's messages, until somebody
  saves again or has the files open at the same time.
- **Python first** (`code_typing.dart`): a name without an ending gets `.py`, new lines
  go in after a `:`, Tab and Backspace go in steps of four spaces, Ctrl+/ makes comments.
  Other languages get colours by the file's ending.
- **Running Python and Lua** (`run/`): Run or Ctrl+Enter runs the open file with the
  project's other files. It runs for whoever pressed it, and only they see what it prints.
  They are the official Python 3.14 (`assets/python/build.sh`, 6 MB) and Lua 5.4
  (`assets/lua/build.sh`, 0.1 MB) compiled to WebAssembly, run by Wasmtime, or by the
  browser on the web. Another language takes an entry in `Interpreter` and its files.
- **The sandbox:** code from others runs without asking, because it can't get at
  anything: it sees a temporary folder with the project and the standard library, and has
  no network, other programs or access to s-comm. It gets at most 512 MB of memory and
  writes at most 100 MB, and Stop ends it whatever it does. On the web it's in a worker,
  and WebAssembly can't reach JavaScript's `fetch` or storage (Pyodide can, so we don't
  use it).
- **Lua** finds `game/board.lua` with `require("game.board")`. It has no `io.popen`, other
  programs, temporary files, or modules written in C. Live messages have a smaller Lua of
  their own, in Dart. In a browser it takes Chrome 137, Firefox 131 or Safari 18.4.
- **What Python can't do there:** threads, sockets, pip packages, `zlib`, windows
  (`tkinter`, `pygame`). Files it writes are gone afterwards. 32 bit phones and Android 7
  have no Run button. `hook/build.dart` fetches Wasmtime, and `nix/wasmtime.nix` for Nix.
- **Sending:** `CodeConnection` has a LiveKit room of its own beside a call's, by
  asking lk-jwt-service's `/get_token` for another slot. On Android it keeps LiveKit
  from touching the phone's sound, which belongs to the call.
- **Encryption:** every device has its own AES-GCM key, sent to the others' devices
  as an encrypted to-device message, and a new one once somebody leaves the room. The
  server sees who has the file open and how much they send.
- **Not there yet:** seeing each other's output, search, trimming the history (every save has all of it),
  and people on other homeservers, whose LiveKit is another one.
- **Tests against a real homeserver:** see the top of `test/s_comm_code_saves_test.dart`.
- **For VS Code:** its side of the link, with tests, is in commit `dabafbd`
  (`extensions/vscode/`, `editor_link.dart`), taken out until something uses it.

### 6h. Your games and the Home screen

- **The Games page** (`lib/s_comm/games_page/`) lists your games that go on, those waiting
  for you first. It has its own switch in Settings → s-comm → rhysfuller.com, off at first.
  Then it's in the rail with your spaces, with a light when it's your turn, and in the menu
  behind your profile picture. A tap opens the board.
  - The games come from the links this device saw in chats, the Tic-Tac-Toe seats it has,
    and, once you're signed in, your account's Acquire, Hnefatafl and Senet games on the
    site (`/api/<game>/games/`).
  - Only games whose state the app can read. For Power Grid, Diplomacy and the others the
    site has to let the `play` scope in, and best of all into `/api/games/your-turn/`, which
    has every game in one answer.
- **Home screen widgets** (Android, `home_widgets.dart`, `SCommHomeWidgets.kt`): a list of
  your games, with today's Wordle and Quotes if those are on, and a small one with how many
  games wait for you.
  - They have the wallpaper's colours on Android 12 and later, and purple before that, and
    follow the phone's light or dark mode.
  - Unless the switch is on, s-comm disables them when it starts, which takes them out of
    Android's list of widgets. So they are in it between installing s-comm and first opening
    it. The manifest can't have them disabled: Android 11 never offers a widget that is
    disabled there, even once it's enabled. The switch isn't synced.
  - Android runs a job about every half hour while there is a widget and the phone is
    online. It starts s-comm in the background like a push does. Android may wait longer
    while the phone isn't used. They are also redrawn whenever s-comm loads your games.

### 6i. Cards

- A message that starts with `<card>` is drawn as a card (`lib/s_comm/cards/`). It's for
  bots mostly. The tags are in [CARDS.md](CARDS.md). On by default since 2026-12-30;
  Settings → s-comm → Messages turns it off.
- The parser is our own and lenient: only known tags count, so nothing in a message can
  bring in other HTML. Pictures are `mxc:` only, links `http(s)` only, and buttons ask.
- With cards on, a card you send gets an HTML version beside it for other apps.

### 6j. Events and reminders

- **Events** (`lib/s_comm/events/`): "Create an event" in the composer's + menu (under S-Comm Extras) sends an
  ordinary message with what, when and where, and `top.ws42.scomm.event` for the card. On
  by default since 2026-12-30; Settings → s-comm → Messages turns it off.
  - People answer with a reaction, ✅, ❔ or ❌, so it works from every app. Matrix doesn't
    encrypt reactions, so the homeservers see who answered what to which message, but not
    what it says.
  - Whoever sent it can change it. In a Go Secure bubble it's sealed text without the card.
- **Reminders** for events, for any message ("Remind me" in its menu), and ones you write
  yourself, with "New reminder" on the Events page. They stay on the
  device, as account data isn't encrypted.
  - Android: an alarm of the system (`AlarmManager`) shows the notification, without
    starting s-comm, also after a restart. For an event there's also an alarm in the clock
    app, for the coming day (all that app takes), and adding it to the calendar app. Both
    open filled in, so s-comm needs no access to the calendar.
  - Desktop and web: only while s-comm runs. What was missed shows at the next start. If the
    browser blocks notifications, a dialog in s-comm shows it instead, and setting one says so.
  - One set before an event moves along when the event does, and goes when it's deleted, as
    soon as this device hears of it: s-comm has to have synced since.
- **The Events page** has what's coming up in all chats, and your reminders. It only knows
  events this device came across (`known_events.dart`), since the server can't look for
  them in encrypted chats.

### 6k. Live messages

Messages written as Lua code, whose text changes with what happens around them, in
`lib/s_comm/live_messages/`:

```
<s-comm code>
if #message.reactions > 3 then
  message.content = "nice, lots of reactions!"
else
  message.content = "come on, somebody react!"
end
</s-comm code>
```

- **When it's live:** the whole message is between the tags, and the code is valid Lua that
  uses only our library, Lua's `string`, `table` and `math`, and names it defines. If not,
  or if it fails when it runs, the message is shown as it was written.
- **What it sees:** the message's reactions, replies and thread, and the message it replies
  to with its edits and reactions. Also the room: name, topic, alias, number of members,
  pinned messages, and whether it's encrypted or public, but not who is in it, as each app
  knows only some of them. It runs again when one of these changes, and only then.
  Everything there is to use is listed under Settings → s-comm → Messages → How to write
  live messages (`live_settings.dart`).
- **Sending** is off until you turn on "Send live messages" there. It adds
  `top.ws42.scomm.live` to the message, and without that the code never runs, so nobody
  sends one by accident. Every s-comm runs live messages by itself. The message field's
  preview shows the result, or what's wrong.
- **Nothing says that a message is live** (decided 2026-12-30): it looks like any other.
  Notifications, replies, pins and the chat list show the result too, worked out from what
  they know: what the chat last showed, or else as if nobody had reacted yet.
- **Other apps** show the code.
- **Other people's code runs without asking**, unlike notification hooks, so it has the
  hooks' sandbox with less time (50,000 steps), no clock, and no way to know who is
  looking. It isn't told what Go Secure messages say, and none can be sent in a bubble.
- **Links and pictures** work like in any message (decided 2026-12-30). The code can put
  what people wrote into a link, whose site gets it when somebody opens it. Pictures are
  only `mxc:` ones, but they load by themselves, so the homeserver in a made-up address
  can be sent something that way too.
- **The same for everyone**, as far as possible: random numbers follow from the message's
  ID, and numbers are written the same on the web. Only what each app has loaded counts,
  so someone reading far back can see another result.

### 6l. S-Comm Extras

- The composer's + menu has location, polls, times, events, games and articles in a submenu,
  "S-Comm Extras" (`lib/s_comm/extras_menu.dart`), so it stays short. It opens as a second
  popup in the same place, as cascading menus don't fit on phones.

### 6m. Main space emoji

- The emoji packs of the rooms in your main space (each joined space that has
  `#general:ws42.top` in it, its subspaces included) are on in every chat
  (`lib/s_comm/space_emote_packs.dart`). Switch: Settings > s-comm > Messages, on by
  default, synced between devices so two of them don't fight.
- **Decision:** s-comm turns them on in the account's `im.ponies.emote_rooms`, as
  Settings > Emotes does, instead of only showing them in s-comm's picker. Then
  everything that reads packs works with no further hooks (the picker, `:shortcode:`,
  stickers, and the SDK turning `:code:` into an image when sending), and FluffyChat on
  the same account has them too. Treating them as global in the picker only would have
  meant a hook in each of those, one of them inside the Matrix SDK.
- `top.ws42.scomm.space_emote_packs` remembers which packs s-comm turned on. Only those
  are taken back when the switch goes off or a room leaves the space, and a pack the
  user turned off in Settings > Emotes stays off. With no main space found (not loaded
  yet, or left), nothing is changed.
- Only rooms you're in count: the pack is room state, which the device doesn't have
  for other rooms.

### 6n. GIFs

- A GIFs tab beside Emojis and Stickers (`lib/s_comm/gifs/`), from
  [Klipy](https://klipy.com), what Discord and WhatsApp moved to when Google shut down
  the Tenor API in 2026. Switch: Settings > s-comm > Messages.
- **Everything goes through minimus:** `https://ws42.top/_scomm/gifs`
  (`modules/services/gif-proxy.nix` and `gif-proxy.py` in malleum/nixos). The Klipy key
  stays there, so it isn't in the app for anyone to take out, and Klipy only ever sees
  minimus, never a user's IP address. The pictures in the picker come through it too
  (signed addresses, so it's no open proxy). Searches are never logged.
- **Who may search:** ws42.top accounts. s-comm sends a Matrix OpenID token
  (`/openid/request_token`), and the server asks Synapse whose it is. Such a token can't
  act as the user.
- **Sending:** the GIF is downloaded through minimus, uploaded to the homeserver
  (encrypted in encrypted chats) and sent as an ordinary `m.image` with `image/gif`, so
  every client shows it. It has no thumbnail on purpose: clients show a still thumbnail
  in its place, and it wouldn't move.
- **Favourites:** the star on a GIF, or "Add to favourite GIFs" in a GIF message's
  right-click menu. They're in account data (`top.ws42.scomm.gif_favorites`, up to
  120), so they follow the account. Each is the GIF already on the homeserver,
  unencrypted, so a favourite never touches Klipy: in an unencrypted chat the message
  just points at it, in an encrypted one s-comm makes an encrypted copy from the
  homeserver's. Account data isn't end-to-end encrypted, so the homeserver's admins
  can see the list.
- The Klipy key goes in malleum/nixos `modules/secrets/klipy.yaml` as `api_key` (see
  the module). A new key is in testing mode, 100 requests an hour for everyone
  together; Klipy's Partner Panel gives production access.
- Not done: Klipy's share-count endpoint (it ranks GIFs by use), stickers and clips
  from Klipy, and a content rating filter.

### 6o. Timed mutes

- "Mute chat" asks for how long: for good, 1 or 8 hours, until 8:00, or any time
  (`lib/s_comm/timed_mute.dart`). Mentions still notify, as with any mute here. The menu
  says when a mute ends.
- **Decision:** it's Matrix's own push rule, so it counts in every app on the account. The
  other way, s-comm keeping quiet by itself, would end on time without help, but Element
  would go on notifying, and Android gives less priority to an app that is woken and shows
  nothing.
- The server can't end a push rule, so the time is in the room's account data
  (`top.ws42.scomm.muted_until`), and whichever s-comm gets there first takes the rule
  away. It uses the timer and Android alarm of scheduled messages. A mute set on a desktop
  that is then closed lasts until some s-comm that has synced since is there to end it.
- "Mute" in a notification mutes for good, as before.
- Unmuted in another app and muted there again before the time is up: s-comm still ends it.

### 6p. Nicknames

- Your own name for someone, which only you see (`lib/s_comm/nicknames.dart`): "Nickname"
  in a member's menu, or the pencil in their profile, which also shows their own name.
- They're in account data (`top.ws42.scomm.nicknames`), so they follow the account, and
  the homeserver's admins could read them. The dialog says so.
- **Never sent:** only what is drawn on the device uses `sCommName` and
  `sCommDisplayname`. Mentions, forwarded messages and live messages keep the SDK's
  `calcDisplayname`. A place that was missed therefore shows the real name, and doesn't
  leak the nickname. Use the s-comm ones for anything new that is only shown.
- Search, `@` and Ctrl+K find people by either name.
- Their own name stays in texts the Matrix SDK writes ("Robert joined the chat"), and when
  checking someone's keys, where it matters who they really are.

### 6q. Photo albums

- Pictures sent together show as one grid (`lib/s_comm/photo_album.dart`), of nine at
  most, with "+3" on the last. Off in Settings > s-comm > Messages.
- **Each picture is still its own message**, so other apps show them one below the other.
  They carry the same ID under `top.ws42.scomm.album`. The caption goes on the first one
  only, where FluffyChat repeats it on each.
- Pictures without that ID, from other apps, are an album if the same person sent them
  within a minute of each other with nothing in between. GIFs aren't, unless they were
  sent together.
- Spoilers, replies and pictures with a thread stay out of the grid, as it has no place
  for what belongs to them.
- **The timeline keeps every message.** The oldest picture draws the album and the others
  have no height, because jumping to a message goes by its place in the list.
- Tap, long press and right-click are for the picture that was pressed. Reactions to the
  first picture are below the album, the others' are on the picture.
- "Pictures and videos" in a chat's menu opens the search's pictures tab, which
  FluffyChat has by month.

### 6r. Storage

- Settings > s-comm > Storage (`lib/s_comm/storage/`): how much each chat's downloaded
  pictures and files take up on the device, for all accounts, and buttons to delete them.
  Not on the web, where the browser has the files.
- Only copies are deleted. They're downloaded again when they're needed, as long as the
  homeserver has them.
- **Files that wait to be sent are never listed or deleted.** The Matrix SDK has them in
  the same folder, and there is no other copy.
- The SDK doesn't record which chat a file is from. s-comm works out the file names from
  the messages on the device. The rest is "Everything else": profile pictures, emojis,
  and files whose message is no longer on the device. If the SDK changes how it names
  files, all of them end up there, and `test/s_comm_storage_test.dart` fails.

### 6s. Picture editor

- FluffyChat's editor (the pencil in the send dialog) crops, rotates, mirrors and draws.
  s-comm adds arrows, boxes, filled boxes, hiding and text
  (`lib/s_comm/picture_editor/`). They're strokes that draw something else, so undo,
  crop and rotate work for them too.
- **Hiding uses coarse pixels, not a blur**, which can sometimes be undone: at most 12
  across. For something short that must stay secret, like a password, a filled box is
  the safe choice.
- Text can be tapped to change it, dragged, and resized with two fingers or the slider.
  It is never in rune letters, which others couldn't read.
- **Edited photos are saved as JPEGs.** FluffyChat saves a PNG, several times as big. A
  PNG (screenshots) or anything transparent stays a PNG.

### 6t. Wallpapers per chat

- "Wallpaper" in a chat's menu (`lib/s_comm/wallpaper.dart`), over the one for all chats
  in FluffyChat's settings. Only you see it.
- It's in the room's account data (`top.ws42.scomm.wallpaper`), so it follows the
  account. The picture is shrunk to 1920 pixels and uploaded encrypted.
- **The key is encrypted with the chat backup's key.** Account data is readable by the
  homeserver, so a plain key there would protect nothing. Every verified device has the
  backup's key. Without a chat backup, the menu entry explains that one is needed, and
  after a reset of the recovery key wallpapers have to be set again.
- Matrix has no dependable way to delete an upload, so replaced pictures can stay on the
  homeserver.

### 7. Muninn over Bluetooth (Android)

Chat with friends in Bluetooth range without internet, as on a plane, with the core of
[Muninn](https://github.com/libertyLutherMoffitt/muninn): encrypted chat over Bluetooth
Classic (RFCOMM), where phones pass messages on for each other. Called **Nearby** in the
app. Version 1 is for Android 12 and newer, and **was never on a real phone**: see "Not
tested" below.

**Off unless it's switched on**, in two steps, neither synced:

1. Settings > s-comm > "Nearby (Bluetooth)". Off by default. Only this asks for Android's
   permission and sends anything to friends.
2. The radio, on the Nearby page, for 1, 4 or 8 hours. It goes off by itself (an exact
   alarm, as timers stand still while a phone sleeps), isn't back after a restart of the
   phone, and stops at a low battery (15%, can be changed) unless the phone is charging.
   Meanwhile a notification shows the time left and a "Turn off" button. While the radio
   is off, messages wait on the phone.

There is no "keep on until I turn it off". That was planned, but only once somebody has
measured what it costs.

**How it's built**

- `android/muninn/` is a copy of Muninn's Kotlin core at a pinned commit, with changes
  that are listed in its [README](android/muninn/README.md). Never port it to Dart: a
  third implementation would drift.
- `SCommNearby.kt` is the channel, the mesh and the foreground service
  (`connectedDevice`). The mesh is also open without the service, to read and write chats,
  which uses no Bluetooth. `SCommNearbyRadio.kt` is Muninn's transport, and
  `SCommNearbyStorage.kt` its database, with the texts and the secret key encrypted by a
  key that the Android Keystore protects. Who wrote to whom and when isn't encrypted
  there.
- `lib/s_comm/nearby/` is the rest: `nearby.dart` (keys through Matrix, notifications),
  `nearby_friends.dart` (whose key is whose), and the pages.

**Who is who.** Keys go through Matrix in encrypted to-device messages
(`top.ws42.scomm.nearby`), only between people with a direct chat, and only to devices that
may get message keys (`encryptToDevice`). `kind` is:

- `ask`: "do you have this on?", sent to all friends when it's turned on. No key in it.
- `card`: Muninn ID, public key, when it was turned on, and the phone's Bluetooth address
  once it knows that (Android hides it; the first phone it connects to tells it). The
  answer to `ask`, and to a `card` from somebody who doesn't have ours.
- `off`: it was turned off.

The phone where somebody turned it on last is the one that counts, so one phone each. A
friend's chat and waiting messages only move to a new key if it came this way. Nobody can
send a card with the ID of another friend. It's for one account, as the same ID for two
would show that they are the same person's.

**Meeting for the first time.** Phones that never connected have to find each other: "Meet
for the first time" on both makes them visible and search for 5 minutes. After that they
call each other directly, and nothing ever searches by itself.

**Its chats are separate** from the Matrix chat with the same person and never uploaded.
Text, replies, reactions, delivered and read marks (read marks follow FluffyChat's
setting). Notifications use nicknames, hooks (`room_id` is `nearby/@user:server`), the lock
screen setting, and a muted direct chat is muted here too. Go Secure doesn't work here.

**What it doesn't hide.** Messages are end-to-end encrypted, but there is no forward
secrecy: who gets a phone's secret key can read what was recorded before. Phones that pass
messages on see which IDs write to each other, and when.

**Not tested:** anything with real Bluetooth. Before this counts as done, on two phones:
first contact; writing with the screens off for an hour; walking apart and back without
lost or doubled messages; the end on time with a locked phone; Muninn's own app on the same
phone (both listen for the same Bluetooth service, so maybe only one works at a time); and
the battery over 4 hours, alone and connected.

**Later:** "keep on" if the battery allows, groups, pictures, first contact by NFC. Linux
and Windows can run the Python core as `muninn --api`, but it first needs a command to add
a friend's key. Not possible on the web: browsers can't use Bluetooth Classic.

### 8. "Go Secure" (done)

Started as a joke about Enigma. It looks like Enigma, but the encryption is real.

- **Trigger:** a plain message, *not* a slash command. That's funnier, because everyone
  sees the dramatic announcement:

  > Go secure @alice @bob

  In a direct chat, `Go secure` is enough.
- **What happens:** the message starts a thread, and only that thread is secure. The
  chat around it stays as it was. s-comm makes a random key and sends it, Olm-encrypted,
  to the devices of everyone mentioned, plus your own. That is the bubble. A chat can
  have several, each with its own people.
- **Inside another one:** `Go secure` in a secure thread starts a new thread off that
  one, with its own key. Without names it's for the same people. Closing it takes you
  back to the thread around it. Matrix refuses a thread inside a thread, so the new
  one's first message is an ordinary message in the chat that names its parent. s-comm
  shows it inside the parent, and other apps show it in the chat.
- **From then on:** text sent in the thread by anyone in the bubble goes out as groups
  of five letters. Element and FluffyChat friends see those letters. s-comm shows them
  too, until you **hold to reveal** (or tap, or always; see Settings > s-comm).
- **Off switch:** `Go insecure`, from anyone in the bubble, on any client. In a thread it
  ends that bubble and the ones started inside it. In the chat itself it ends every
  bubble you're in. It burns the keys, so the messages can't be read again.
- **No slips:** after somebody else (or your other device) ends a bubble, nothing
  you write goes out until you confirm it, also after a restart; notification
  replies wait as a draft. Until then, and in a bubble, what you write isn't sent to
  the translation server, and no link previews are made for it. An edit of a sealed message stays sealed with the same
  key, and is refused once that key is burned.
- **Drafts:** a secure thread has its own draft, so closing it can't leave a secret in
  the chat's composer. A reply from a notification goes to the thread the message was in,
  or waits as a draft. In a secure thread this device has no key for, s-comm asks before
  it sends anything.
- **Before threads** (until 2026-12) a bubble covered the whole chat. Its messages can
  still be read, but one that was on is off after the update. s-comm from before the
  change doesn't understand the threads, so everyone in a bubble needs the update.
- **Cipher:** AES-256-GCM with a new nonce for each message, bound to the room, bubble
  and sender, padded so the length says little, and written as base 26. Unlike Enigma
  that covers spaces, punctuation and emoji, and changed messages don't open. We also
  tried a real Enigma I: without a plugboard, one guessed word broke it in 41 ms.
- **Message format:** `60 = KVZ QRT =` (letters, key group, start position), like a
  wartime signal, then the letters. The content also has
  `top.ws42.scomm.go_secure: {"signal": <bubble id>}`.
- **What it doesn't hide:** who writes, when, who is mentioned, and roughly how long
  a message is. Files, captions, reactions, stickers, polls and locations are sent as
  usual, and the app says so.
- **What it can't promise:** burning removes the keys from s-comm devices that get the
  news. It can't undo screenshots or a modified app, and a device that stays offline
  keeps its key until it's back. There is no ratchet: whoever gets hold of a bubble's
  key before it's burned can read the whole bubble. New devices don't get old keys.
- **Matrix encryption** still applies underneath, and does the heavy lifting. In rooms
  without it, Go Secure is the only protection.
- **A serious variant worth keeping:** a "blur messages in this room until I hold to
  reveal" display mode, which protects against someone glancing at your screen.
  Matrix's standard spoiler tag also lets other clients hide spoiler text.

### Priority order

1. Foundations: rename, CI and builds, push notifications.
2. Reaction sorting, quick reactions, emoji pack.
3. Keybinds.
4. Themes and the graphical overhaul, including the system font and avatar quality.
5. Translation.
6. Muninn: Android first (built, not tested on phones), then desktop.
7. Go Secure. (Done.)

(Element Call is mostly already there; see item 6 above.)

---

## Repository and branching

- **Upstream:** [krille-chan/fluffychat](https://github.com/krille-chan/fluffychat).
  It's the original repository, AGPL-3.0, with default branch `main`. The old GitLab
  home (`gitlab.com/famedly/fluffychat`) is legacy; ignore it.
- **Our fork:** this repo, with remote `upstream` pointing to krille-chan/fluffychat.
- **Branches:**
  - `main` is an **exact mirror of upstream**. Never commit to it, so GitHub's
    "Sync fork" always just works.
  - `s-comm` is our work branch, and should be the GitHub default branch. It's the
    unstable channel.
  - `stable` only ever points at the latest s-comm release tag. The release workflow
    fast-forwards it on each release; never commit to it by hand. NixOS users who
    want releases instead of every commit point their flake at it
    (`github:LibertyLutherMoffitt/s-comm/stable`).
  - Merge **upstream's release tags** into `s-comm` every week or two, not upstream's
    `main`, so we only take tested releases. A 2.12.0 release candidate already
    exists; base on 2.12.0 once it ships.
  - Nothing goes back upstream: we don't prepare PRs or issues for FluffyChat.
- **Keep the internal Dart package name `fluffychat`.** Renaming it changes the import
  line at the top of nearly every file, and every upstream merge then conflicts. Users
  never see it.
- **Don't fork the Matrix library** (famedly's matrix-dart-sdk, the `matrix` Dart
  package) unless we have to. A one-line `pubspec.yaml` override can point at a fork
  temporarily.
- **GitHub Actions:** GitHub disables Actions in new forks by default. Before turning
  them on, delete or rewrite upstream's workflows that build and publish FluffyChat's
  own releases, then add our own build workflows.
- **Code review:** three people producing changes with Claude can create a lot of code
  quickly. Use small PRs, each reviewed by a second person.
- **Licence:** s-comm must stay AGPL-3.0, with its source public, which a public GitHub
  fork already is.

---

## Releases and updates

A release is a GitHub release on a version tag. Our release workflow builds every
platform's package and attaches them to it, and moves the `stable` branch to the tag.
No app stores.

**Version numbers: done.** s-comm has its own, starting at 0.1.0, separate from
FluffyChat's (each part 99 or less).
`pubspec.yaml` keeps upstream's version so upstream merges don't conflict, and the
About dialog says which FluffyChat version the build is based on.
`scripts/s-comm-version.sh` turns the tag into the build flags: Android's versionCode
is 1MMmmppUU (0.2.1 is 100020199, its unstable build 3 is 100020103), above every dev
build and the releases up to 0.2.0, and it refuses a tag that is FluffyChat's own, in
case one comes along with an upstream merge.

**Releases: done** (`.github/workflows/release.yaml`). Three ways, each releasing
`s-comm` as it is: Actions > Release > Run workflow (patch, minor or major); pushing a
tag like `v0.3.0`; or merging a PR with the label `release` (the next patch version;
`release:minor` and `release:major` for the others). Each is tested, built for every
platform, published as the release that every app updates to, and `stable` moves to
it. Merges without a label release nothing.

- **For Claude sessions:** sessions can't push tags or run workflows, but they can
  merge, so the label is how they release. Add `release` only when the user asks for
  a release, and merge only on their yes. A label added to an already merged PR
  releases with the next merge.

- **Merges during a release** wait, and come out together in the next run. That also
  goes for a tag pushed or a run started by hand meanwhile: if a later merge pushes it
  out of the queue (it shows as cancelled), run it again.
- **A failed run** makes no tag and no release. Run it again.
- **A bad release:** fix it and release again; apps never go back to a lower version.
  Deleting the release stops more apps from getting it.

**Unstable builds: done.** A pre-release like `v0.2.1-unstable.3` (unstable build 3 on
the way to 0.2.1), made from `s-comm` as it is. Only apps with Settings > s-comm > Get unstable
updates on take it (off by default, per device); `stable` doesn't move. A release
counts as newer than all of its unstable builds, so everyone gets it. Turned off
again, an app keeps its unstable build until the next release, since Android can't
go back to a lower version. `scripts/next-release.sh unstable` picks the number; up to
98 per version (versionCode has two digits for it), then make a release.

- **When:** a notable change was merged, and nobody tested it on Android while it
  was a PR. Otherwise the usual way is a release, and a quick patch release if a bug
  turns up.
- **How:** give the PR the label `unstable`; merging it then publishes the build
  (merges since the last release or unstable build count, but only app changes).
  Or Actions > Release > Run workflow > `unstable`, at any time.
- **For Claude sessions:** when your PR is a notable change that hasn't been tested on
  an Android phone, add the label `unstable` to it and say so in the PR and to the
  user. Don't add it to small fixes, or to changes someone tested on Android.

**Previews of a pull request: done** (`.github/workflows/preview.yaml`). A PR with the
label `preview` gets builds for every platform before it's merged, as the pre-release
`preview-pr-<number>`. They are an app of their own, "s-comm test", which installs
beside s-comm and has its own login. The tag isn't a version, so no app updates to
one. Each push replaces the builds, and closing the PR deletes them. For Claude
sessions: add the label when the user asks for builds of a branch.

**In-app updates: done** (`lib/s_comm/updater.dart`). Release builds on Android,
Windows and Linux (outside Nix) check GitHub at start and every 6 hours, download a
newer release on their own and offer to install it. A download that breaks off goes on
where it stopped, and is checked against GitHub's SHA-256.

- **Android** (`SCommInstaller.kt`): Install updates the app without the system asking,
  from Android 12 and once the user has allowed s-comm to install apps. Android closes
  the app for it, so a notification opens it again. Android may still ask, e.g. for a
  second update within 30 seconds; before Android 12 it always does. The APK is over
  200 MB, so on mobile data s-comm asks before downloading.
- **Windows** runs the installer quietly, which starts s-comm again.
- **Linux** swaps the new files into the app's folder at once (only if the folder holds
  nothing but the app), so it starts next time, with a Restart button for now.
  CI builds it on Ubuntu 24.04 on purpose: a build only starts on systems with a glibc
  as new as the one it was built with, and one from 26.04 didn't start on 24.04.

Settings → s-comm and About have a "Check for updates" button, and Settings → s-comm the "Get unstable
updates" switch. `checkForUpdates` under About > Advanced configurations turns the
automatic checks off.

**NixOS: done** (`lib/s_comm/nix_updates.dart`): the flake passes the commit it was
built from, and an icon at the bottom of the space rail counts newer releases (a build from a release tag, i.e. `stable`) or newer commits
on `s-comm`.

**Title bar (Linux): done.** On Wayland compositors that draw their own title bars
(KDE, sway, Jay, ...), s-comm leaves the title bar to them, so a tiling compositor
with title bars off shows none. GNOME keeps the header bar.

The original plan:

- **Windows, web, Linux (non-NixOS):** update automatically from GitHub releases.
  FluffyChat already has a Windows-only check (`lib/utils/show_update_snackbar.dart`)
  that we can extend. It currently points at **upstream's** releases
  (`AppConfig.latestReleaseApiUrl`), so it would tell s-comm users to install
  FluffyChat: point it at our repo and our asset names. Compare versions properly, not
  just "different", and use `/releases/latest` so pre-release tags aren't offered.
- **NixOS:** no self-update, because Nix manages the package. Show a small icon
  somewhere with the number of releases newer than the running version, so users can
  update their flake if they want. Users on the `s-comm` branch are tracking unstable
  and can ignore it.
- **Android:** self-update from GitHub releases. The app downloads the APK and hands it
  to the system installer. The user allows "install unknown apps" for s-comm once, then
  confirms each update with a tap.
  - Needs the `REQUEST_INSTALL_PACKAGES` permission. Play policy restricts it, so if we
    ever ship on Play, keep the updater in a GitHub-only build flavor.
  - **The signing key is critical.** Every update must be signed with the same key. If
    it's lost, everyone must uninstall and reinstall, and we can't register the package
    with Google (below). Keep a backup outside GitHub.
  - Anyone who can tag a release or edit workflows can push code to every phone, so
    protect `s-comm`, `stable` and tags, and require reviews.
  - [Obtainium](https://github.com/ImranR98/Obtainium) can install from our GitHub
    releases with no code, as a fallback until the updater exists.
- **Android developer verification:** Google now requires apps on certified Android
  devices to come from a registered package name, even when sideloaded, or they can't
  be installed *or updated*. Enforcement started 2026-09-30 in Brazil, Indonesia,
  Singapore and Thailand only; Google says "2027 and beyond" for everywhere else, with
  no US date yet.
  - **Plan:** set up a free **limited distribution account** once it starts applying
    in the US. It needs no government ID or fee (a Google account with 2-Step
    Verification, a Google payments profile and a contact email), and covers up to 50
    devices. Each device is authorised once through a QR code or link the user accepts.
    It can be upgraded to a full account ($25, government ID) if we outgrow 50.
  - Registration: register the package name, add the signing key's SHA-256
    fingerprint, then prove ownership by uploading an APK signed with that key with a
    file the console provides. Do this after the switch to s-comm's own application ID
    (see Naming and identifiers).
  - Unregistered phones can still install through the "advanced flow" (developer mode
    plus a one-time 24-hour wait) or adb.
  - Details: [Google's developer verification pages](https://developer.android.com/developer-verification).

---

## Naming and identifiers

Display "s-comm" (all lowercase, hyphenated) everywhere users see the name: app name,
window title, launcher label, website, exe name. A few internal identifiers can't
contain a hyphen:

| Where | Rule | Use |
|---|---|---|
| Dart package name (`pubspec.yaml`) | lowercase and underscores only | keep `fluffychat` (see above) |
| Android application ID / namespace | no hyphens | e.g. `top.ws42.scomm` |
| Linux application ID (Wayland app ID and `.desktop` file) | hyphens allowed but discouraged | e.g. `top.ws42.SComm` |
| Firebase / push app ID | must match the Android application ID | follows from that |
| Login redirect URI scheme | hyphens are fine | e.g. `s-comm://`, which must differ from FluffyChat's |

The Linux binary, the Windows exe, the web app and the display name all accept
`s-comm` exactly.

**Why the redirect scheme matters:** with single sign-on (such as rhysfuller.com
login), the app opens a browser to log in. The browser then returns to the app through
a link like `im.fluffychat://login?loginToken=…`. The OS opens whichever app claimed
that scheme. If s-comm reused FluffyChat's scheme, the phone wouldn't know which app to
open, and could finish your login in the wrong one.

Give s-comm its **own Android application ID** too, so it installs alongside FluffyChat.

---

## Push notifications (Android)

### Why Android needs a push gateway

Android doesn't let apps keep a connection open in the background, so the app can't
just listen to the homeserver. Instead:

1. Synapse sees a message for you and checks your push rules.
2. Synapse sends a small HTTPS request to the app's **push gateway**.
3. The gateway asks **Firebase Cloud Messaging (FCM)** to wake the app, as a
   high-priority message.
4. The app wakes, fetches the event from ws42.top, decrypts it, and shows the
   notification.

Google only accepts wake-up requests from whoever holds the Firebase credentials for
that specific app ID. FluffyChat's gateway can't wake s-comm, so we need our own.
Web and desktop don't need any of this.

### Plan

- **Sygnal on our server plus FCM.** You need:
  - a free Firebase project for s-comm;
  - its service-account key, kept in sops;
  - Sygnal behind nginx on ws42.top;
  - the gateway URL built into s-comm.

### Status (2026-12-21)

- **Server: done, live after `nh os switch` on minimus.** nixpkgs has no Sygnal, so
  malleum/nixos builds it (`modules/services/sygnal.nix`, tag `sygnal` on minimus).
  It answers at `https://ws42.top/_matrix/push/v1/notify` for app IDs
  `top.ws42.scomm.*`, FCM v1, with the service-account key in
  `modules/secrets/sygnal.yaml` (edit with `sops`).
  - **Fix to deploy (2026-12-23):** the gateway answered, but every push to Firebase
    hung (Sygnal 0.17.0 on Python 3.14 never sent its TLS writes). Patched in
    `sygnal.nix`; needs another `nh os switch` on minimus. The app needs no change.
- **App: done.** The Android application ID and namespace are `top.ws42.scomm`
  (Kotlin sources under `android/app/src/main/kotlin/top/ws42/scomm/`), and the
  Firebase project is `fir-comm-3d306`, whose `android/app/google-services.json` is
  committed (it's app config, not a secret). `pushNotificationsGatewayUrl` defaults
  to our gateway, and pushers register as `top.ws42.scomm.<device ID>` in
  `event_id_only` format. The SSO redirect scheme is `s-comm:/login`.
- **FCM is still added at build time**, as upstream does: run
  `scripts/add-firebase-messaging.sh` before `flutter build apk`. Committing its
  result would fail upstream's "no Firebase in pubspec.lock" CI check.
- **App icon: done.** s-comm's own (a black-rind watermelon slice in a gold
  hexagon, thirteen beams, three hexagon stars set on them), drawn and rendered
  for Android, web, Windows and Linux by `assets/s-comm/logo/build_icons.py`.
  The drafts are in the history of the `branding` branch (commit fa72f59).
- **Not done yet:** iOS/macOS keep `im.fluffychat.app` and FluffyChat's icon.

Note on the redirect scheme: Matrix servers that use MAS (native OIDC, e.g.
matrix.org) want a native app's redirect scheme to be the reversed host of its
`client_uri` (here the `website` setting, our GitHub page). ws42.top uses
Synapse's own SSO, which doesn't care. If s-comm should ever log in to a MAS server,
switch to `top.ws42.scomm.auth` together with a ws42.top website.

### Firebase setup (once)

1. Done: Firebase project `fir-comm-3d306` with Android app `top.ws42.scomm`.
2. Done: the service-account key is in sops (`modules/secrets/sygnal.yaml` in
   malleum/nixos, key `fcm_service_account`).
3. Done: `google-services.json` is in `android/app/`. If Firebase ever reissues it,
   replace that file.

### Show the actual message, not "💬 New message in FluffyChat"

Element X notifications show the message text; vanilla FluffyChat's often only say
"💬 New message in FluffyChat / Open app to read messages". The cause is in
`lib/utils/notifications/push_helper.dart`. On a push, FluffyChat fetches the event
once (`getEventByPushNotification`) and falls back to the generic text when:

1. **The event is still encrypted** (`event.type == EventTypes.Encrypted`). This is
   the common case in encrypted rooms: the Megolm room key often reaches the device
   moments *after* the push, and FluffyChat doesn't wait for it.
2. **Anything throws or exceeds the 30 s budget** (network, Android throttling the
   background work).

Fix in s-comm (Element X does the equivalent):

1. If the event is still encrypted, do a short one-shot sync (~5 s) so newly arrived
   to-device room keys are processed, then retry decryption.
2. If it's still undecryptable, fetch that single session key from the user's
   server-side key backup (the Matrix SDK's key manager can load one key) and retry.
3. Only then fall back to a generic notification, and still show the room name.

Keep **lock-screen content visibility** a separate user setting. FluffyChat's `main`
now hides notification content on the lock screen by default (commit 50c2876d9).
That's a privacy choice, unrelated to the decryption problem above.

Diagnose on a phone: a message in an *unencrypted* room (e.g. the ws42 Minecraft
room) should show its text in FluffyChat. If it does and encrypted ones don't, it's
case 1. Users can reduce case 2 by setting the app's Android battery usage to
"Unrestricted".

### Expected behaviour with Sygnal

- **Speed:** usually 1–3 s from send to notification. The Synapse → Sygnal hop is local
  and takes milliseconds; most of the time is FCM delivery plus the app fetching and
  decrypting.
- **Which messages notify you:** decided by Synapse and the user's push rules, same as
  today.
- **Reliability:** FCM goes through Play Services, so it survives aggressive battery
  savers.
  - s-comm must **always show a notification when woken by a high-priority push**.
    Otherwise Android lowers the app's priority. FluffyChat already does this.
  - Phones without Google Play Services (e.g. GrapheneOS without sandboxed Play) need
    UnifiedPush.
- **Cleanup:** when someone uninstalls, FCM reports the token as dead, Sygnal tells
  Synapse, and Synapse drops that pusher.
- **Server cost:** negligible.
  - Memory: one small Python process, probably a few tens of MB.
  - CPU: zero while idle, milliseconds per push.
  - Storage: none; Sygnal keeps no database.
  - Network: a few hundred bytes per push.
- **Privacy:** use the "event ID only" push format, so Google never sees message
  content or sender names; the phone fetches the content from ws42.top itself. Running
  Sygnal ourselves also takes the third-party gateway out of the path.
- Element and FluffyChat users keep using their own apps' gateways; ours only serves
  s-comm.

---

## Log in with rhysfuller.com (server-side, benefits every client)

**Status (2026-12-17):** live on ws42.top. Every existing account belongs either to
someone with a rhysfuller.com account (whose `matrix_username` is set) or to someone
without one. The second group keeps using passwords, so clients must keep offering
password login (see Quick wins).

- **Scopes:** `matrix_username` is only sent with the **`linked_accounts`** scope, so
  Synapse requests `openid profile email linked_accounts`.
- **Username mapping:** `matrix_username` (as `x`, `@x` or `@x:ws42.top`) links to the
  existing account. Without one, the suggested name gets a `new-` prefix, so it can
  never match, and so take over, an existing account. `confirm_localpart` then lets new
  users pick any free name.
- **New accounts:** open to anyone with a rhysfuller.com account.

rhysfuller.com is a full OpenID Connect provider:

- discovery document at `https://rhysfuller.com/o/.well-known/openid-configuration`;
- code flow with PKCE, RS256-signed ID tokens, `openid profile email` scopes;
- a `matrix_username` claim, as well as `preferred_username`, `name` and `email`.

malleusite already uses it.

**Plan:** add rhysfuller.com to Synapse as an OIDC provider (`oidc_providers`).

- ws42.top's login page then offers "Continue with rhysfuller.com". Element Web,
  Element Classic, FluffyChat and s-comm all support that kind of button.
- Passwords keep working alongside it.
- Element X support for this older style of login button is unverified; test it.

**Existing accounts can be linked.** Synapse stores "rhysfuller.com subject X =
@user:ws42.top", and later logins use that link. Two ways to set it up:

1. **Automatic:** link whenever `matrix_username` matches an existing account. Only
   safe if users **cannot freely edit** `matrix_username` on rhysfuller.com. Otherwise
   anyone could claim someone else's account.
2. **Manual (safest):** link each existing account once through Synapse's admin API,
   using each person's permanent rhysfuller.com `sub`.

**Before setting it up:**

- Rhys registers a ws42.top client on rhysfuller.com, with redirect URI
  `https://ws42.top/_synapse/client/oidc/callback`. That client's secret goes in sops.
- Find out how `matrix_username` is set: can users edit it, or does Rhys verify it?
- Decide who may get *new* accounts through SSO. Synapse creates accounts for SSO logins
  without needing the registration token. Restrict it, e.g. to rhysfuller.com accounts
  that have `matrix_username` set, or to an allow-list.

---

## Web hosting and domain plan

| When | s-comm | Element Web | `ws42.top` root |
|---|---|---|---|
| Now | `s-comm.ws42.top` | `ws42.top` | Element |
| Soon | `s-comm.ws42.top` | `ws42.top` **and** `element.ws42.top` | Element |
| s-comm ready | `s-comm.ws42.top` | `element.ws42.top` | **redirect → `s-comm.ws42.top`** |

FluffyChat Web at `chat.ws42.top` was dropped on 2026-12-21: users get s-comm or
Element on the web.

**Recommendation: give each client a permanent address, and make `ws42.top` a
redirect.**

- Browsers keep each site's login and encryption keys separately, per domain. Moving a
  web client to a new domain means everyone using it in a browser logs in again.
- Keep s-comm at `s-comm.ws42.top` permanently, and add `element.ws42.top` early,
  alongside `ws42.top`. Switching the default is then a one-line nginx change that's
  easy to undo, and nobody's client changes address again.
- Phone and desktop apps aren't affected by any of this. The homeserver and all API
  paths (`/_matrix`, `/.well-known`, `/_synapse`, `/_livekit`, `/_lk-jwt`) stay on
  `ws42.top` no matter which web client is served at `/`.
- Each new subdomain needs a DNS A record. The certificate is issued automatically
  (ACME).

**How bad is a move?** Measured 2026-12-16:

- About 8 of our ~13 active people use Element Web at `ws42.top` (mostly Chrome or Brave
  on Windows), so a move affects most of the group.
- But every active user has encrypted-message backup turned on, with thousands of keys
  stored. So nobody loses history: they log in again and verify the new session from
  their phone (7 of the 8 have one) or with their recovery key.

**Switch-day checklist:**

1. Weeks before: announce `element.ws42.top` and encourage bookmarking it.
2. Ask everyone to confirm they still have their recovery key or passphrase. This
   matters most for anyone who only uses a browser.
3. Switch `ws42.top` to redirect to s-comm.
4. Afterwards, clear stale sessions from people's device lists (admin API).

---

## Background: the problems that started this

- **Element X won't send in one room** for some users (an Element X Android send-queue
  bug, most likely element-x-android#4560). Affected users moved to Element Classic,
  which then causes the Jitsi problem.
- **Custom emoji** don't show consistently across Element clients.
- **Element Call sometimes falls back to Jitsi:** Element Classic (see above).
- **Read receipts** sometimes go stale (chats show as unread after being read).
- FluffyChat's desktop app was judged unpleasant to use. Web and desktop are the same
  Flutter app, which is primarily built for phones. Our UI work should target that.

## Open questions

- How is `matrix_username` set on rhysfuller.com? (Decides account linking.)
- Enigma mode: how to handle non-letters?
- Translation: Android's on-device engine first (decided). Which language pairs do our
  phones actually have? (So far only a Pixel 9 is known.)
