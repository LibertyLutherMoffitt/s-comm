// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:material_ui/material_ui.dart';

/// The switch to send live messages, and how to write one.
class SCommLiveSettings extends StatelessWidget {
  const SCommLiveSettings({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SCommSwitchListTile(
        setting: SCommSettings.sendLiveMessages,
        title: 'Send live messages',
        subtitle:
            'Messages written as code, whose text changes with their '
            'reactions and replies. Everyone with s-comm sees the result, '
            'also with this off. Other apps show the code.',
      ),
      ListTile(
        title: const Text('How to write live messages'),
        trailing: const Icon(Icons.chevron_right_outlined),
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Live messages'),
            content: const SingleChildScrollView(
              child: SelectableText(
                _help,
                style: TextStyle(fontFamily: 'JetBrainsMono', fontSize: 12),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(MaterialLocalizations.of(context).closeButtonLabel),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

const _help = r'''
<s-comm code>
if #message.reactions > 3 then
  message.content = "nice, lots of reactions!"
else
  message.content = "come on, somebody react!"
end
</s-comm code>

The whole message has to be between those two tags. Set message.content, or return the text. Markdown, $LaTeX$, links and :emoji: work in it, and pictures that are on Matrix: ![200x100](mxc://...). If the code is wrong or fails, the message is shown as you wrote it.

It runs again when somebody reacts or replies, and when the message it replies to or the room changes.

message
  .reactions   list of reactions, oldest first
  .replies     list of messages that reply to it
  .thread      list of messages in its thread
  .reply_to    the message it replies to, or nil
  and what every message has

Every message has
  .content     its text ("" if deleted or secure)
  .sender.id, .sender.name, .sender.avatar
  .picture     its address, or nil (also if encrypted)
  .time        in seconds since 1970
  .type        such as "m.text" or "m.image"
  .reactions
  .edited, .edits (how many)
  .deleted, .secure (Go Secure), .id

Every reaction has
  .key         the emoji
  .shortcode   the name of a custom emoji, or nil
  .sender, .time

room
  .name, .topic, .alias ("" if it has none), .id
  .avatar      address of its picture, or nil
  .members     how many people are in it
  .encrypted, .public
  .pinned      list of the IDs of pinned messages

Functions
  count(reactions, "👍")  how many of one emoji
  people(list)           who sent them, each once
  top(reactions)         the most used emoji, and
                         how often

Also Lua 5.3's string, table and math functions, but no goto, files, network or clock. math.random gives everyone the same numbers.

Vote:
  return "Pizza " .. count(message.reactions, "🍕")
    .. " : " .. count(message.reactions, "🍔") .. " Burger"

Wait for half the room:
  local n = #people(message.reactions)
  if n * 2 >= room.members then return "Decided!" end
  return n .. " of " .. room.members .. " have voted"

Average of the numbers people reply with:
  local sum, n = 0, 0
  for _, reply in ipairs(message.replies) do
    local x = tonumber(reply.content)
    if x then sum, n = sum + x, n + 1 end
  end
  if n == 0 then return "Reply with a number" end
  return "Average: " .. sum / n
''';
