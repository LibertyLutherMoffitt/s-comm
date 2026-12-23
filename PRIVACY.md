# s-comm privacy policy

Last updated: 21 December 2026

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

## Other services you choose to use

Links you open, maps you open from a shared location (OpenStreetMap), and
pictures or files from other Matrix servers are loaded from those services,
which see your IP address.

## On your device

Your session, encryption keys (also those of Go Secure), settings and cached messages are stored on
your device. App logs stay on your device unless you share them yourself.

## Questions

Open an issue at https://github.com/LibertyLutherMoffitt/s-comm/issues.
