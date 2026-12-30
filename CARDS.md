# Cards

A message that starts with `<card>` is drawn as a card in s-comm. Bots can send one with
nothing but `m.room.message`, and so can you, by typing it.

The person reading can turn them off in **Settings > s-comm > Messages > Cards**. They, and
people on other apps, see the text, or the `formatted_body` if the message has one.

```xml
<card color="#d01d38" icon="🍉">
  <title>Build 412 failed</title>
  <subtitle>s-comm, on main</subtitle>
  <text>**Two** tests failed, see `log.txt`.</text>
  <field name="Branch">main</field>
  <progress value="318" max="320">Tests</progress>
  <time at="2027-01-02T03:04:00Z">Next run</time>
  <divider/>
  <button href="https://example.org/builds/412">Open the log</button>
  <button send="!retry 412">Try again</button>
  <footer>From CI</footer>
</card>
Text after the card is shown under it.
```

## Tags

| Tag | What it shows |
|---|---|
| `<card color icon>` | The card. `color` is `#rrggbb`, for the edge and accents. `icon` is an emoji. Both are optional. |
| `<title>`, `<subtitle>` | One line each, at the top. The title is also the message's preview and notification. |
| `<text>` | Text with Markdown and LaTeX, as in a message, and timestamps (`<t:1798914600:R>`) if the reader has them on. Text outside any tag works too. |
| `<footer>` | The same, small. |
| `<field name="…">value</field>` | A name with a value beside it. |
| `<image src="mxc://…" alt="…"/>` | A picture uploaded to a Matrix homeserver, not encrypted. |
| `<progress value="3" max="4">label</progress>` | A bar. `max` is 100 if left out. |
| `<time at="2027-01-02T03:04:00Z">label</time>` | A time (ISO 8601) in the reader's own time zone. Put in a zone or `Z`: without one, it's read as the reader's time. |
| `<divider/>` | A line. |
| `<button href="https://…">label</button>` | Opens a web page. |
| `<button send="…">label</button>` | Sends that text to the chat as whoever presses it. |

## Rules

- The message's `body` has to start with `<card>` (spaces and new lines before it are fine).
- Write `&lt;`, `&gt;`, `&amp;` and `&quot;` where the text would look like a tag or end an
  attribute.
- Anything that isn't a tag from the list is text, and a tag that isn't closed ends with
  the card. A card with nothing in it is shown as an ordinary message.
- At most 16,000 characters and 40 parts. Cards inside cards don't work.
- To change a card, for example its progress, edit the message.

## What cards can't do

They come from other people, so:

- Pictures only load from Matrix. From another site, it would see who reads the message.
- Buttons only open `http` and `https` pages, and show the address and ask first. What a
  button sends is shown and asked about too. It's always plain text, never a `/command`,
  and can't start or end Go Secure.
- In a Go Secure bubble a card is sealed text.

## For other apps

Send HTML with it, so people without s-comm don't see the tags. s-comm does that for the
cards you type while cards are on:

```json
{
  "msgtype": "m.text",
  "body": "<card><title>Build 412 failed</title></card>",
  "format": "org.matrix.custom.html",
  "formatted_body": "<strong>Build 412 failed</strong>"
}
```

`m.notice` works as well, and is the better choice for bots.
