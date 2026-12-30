# s-comm privacy policy

Last updated: 22 December 2026

s-comm is a Matrix chat app. This page says what data leaves your device when
you use it, and where it goes.

## What s-comm itself collects

Nothing. s-comm has no analytics, no ads, no crash reporting that sends
itself, and no s-comm account. The people who make s-comm can't see your
messages or your contacts.

## Your Matrix homeserver

Your account, messages, files and contacts are stored on the Matrix
homeserver you sign in to, such as ws42.top. That server's own privacy policy
covers what it keeps. In encrypted chats, the server only stores the
encrypted messages and can't read them.

With Go Secure on, text is also encrypted with a key that only the devices of
the people you named have. The server, and everyone else in the chat, can
still see who writes and when, and who is mentioned.

s-comm keeps your look and chat settings (theme, colours, message style,
typing and read receipt choices, favourite emojis, vim mode and macros) in
your account data on that homeserver, so all your s-comm apps match. Account
data isn't end-to-end encrypted, so the server's admins can read it. Nothing
secret goes there: push tokens, encryption choices, sign-in details and what
your lock screen shows stay on each device.

## Push notifications

- **Android with Google Play services:** when a message arrives, your
  homeserver sends a short notice through the ws42.top push gateway (Sygnal)
  and Google Firebase Cloud Messaging to your phone. The notice holds only
  the message and room IDs, your unread count and which s-comm account it is
  for, never the message text. Google sees that a notice was sent to your
  device. s-comm then fetches the message from your homeserver itself.
- **Without Google:** s-comm uses UnifiedPush through the distributor you
  choose, which sees the same kind of notice.
- **Desktop and web:** notifications are made on your device.

## Update check

Release builds for Android, Windows and Linux (outside Nix) ask GitHub once
in a while whether a newer s-comm release exists. GitHub sees your IP address
when this happens.

## Translation

Nothing is translated until you ask for it. On Android, your phone's own
translation service is asked first if it has the languages, and the text stays
on your phone. Its language detection is used too.

Otherwise s-comm can use a translation server, by default
rhysfuller.com/translate (none in the web version). When you open the
translate window in an unencrypted chat, s-comm contacts that server, which
sees your IP address. It gets the text you translate only after you sign in
there with a rhysfuller.com account. It can read that text, but doesn't store
or log it. The sign-in stays on your device until you sign out in Settings >
s-comm, remove the server, log out of your last chat account, or end it in your
rhysfuller.com account.

Text from encrypted chats goes to the server only if you turn that on in
Settings > s-comm. There you can also pick another server, or none.

If nothing can translate a message, s-comm can hand it to a translator app on
your phone, if you agree. That app may send it online.

## Other services you choose to use

Links you open, maps you open from a shared location (OpenStreetMap), and
pictures or files from other Matrix servers are loaded from those services,
which see your IP address.

## Games on rhysfuller.com

A message that is only a link to a game there shows as a card, and loading
the card shows rhysfuller.com your IP address. You can turn game cards off in
Settings > s-comm. When you start or join a Tic-Tac-Toe game, the name you
choose is visible to anyone with its link. Acquire uses your rhysfuller.com
account, and asks you to sign in first. That sign-in stays on your device
until you sign out in the game's menu.

The Games page and the widgets for Android's Home screen are off until you turn
them on. They ask rhysfuller.com how your games stand, with your account if you're
signed in: the page while s-comm is open, and a widget about twice an hour.

"Share an article" uses the same account and sign-in to show your Feed and
search it. Nothing is asked before you open it, and the articles' own sites
are not contacted until you open or send one.

## Events and reminders

An event is an ordinary message, encrypted when the chat is. The answers to it are
reactions, which Matrix doesn't encrypt, so homeservers see them. Reminders stay on
your device. An alarm or calendar entry goes to your phone's clock or calendar app
when you ask for it, and that app may sync it.

## On your device

Your session, encryption keys (also those of Go Secure), settings and cached messages are stored on
your device. App logs stay on your device unless you share them yourself.

## Questions

Open an issue at https://github.com/LibertyLutherMoffitt/s-comm/issues.
