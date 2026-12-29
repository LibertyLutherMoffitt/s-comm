// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/s_comm/look/look.dart';
import 'package:fluffychat/s_comm/notification_hooks/lua_sandbox.dart';
import 'package:fluffychat/s_comm/notification_hooks/notification_hook.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:material_ui/material_ui.dart';

/// Settings > s-comm > Notifications > Notification hooks.
class NotificationHooksSettings extends StatelessWidget {
  const NotificationHooksSettings({super.key});

  Future<void> _edit(BuildContext context, [NotificationHook? original]) async {
    final result = await Navigator.of(context).push<_EditorResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => NotificationHookEditor(hook: original),
      ),
    );
    if (result == null) return;
    final changed = result.hook;
    if (original != null) {
      await original.replaceWith(changed);
    } else {
      await NotificationHook.save([...NotificationHook.load(), ?changed]);
    }
    await changed?.allow();
  }

  /// Shows a script that came through the sync, and lets it run here if the user
  /// agrees.
  Future<void> _review(BuildContext context, NotificationHook hook) async {
    final allowed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Allow "${hook.name}" here?'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              const Text(
                "This script came through your account. Only allow it if it's "
                'one of yours: it can change or hide your notifications.',
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: SelectableText(hook.script, style: _codeStyle),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Allow'),
          ),
        ],
      ).withLatinLetters(),
    );
    if (allowed != true) return;
    await hook.allow();
    if (!hook.enabled) await hook.replaceEnabled(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: FluffyThemes.isColumnMode(context),
        title: const Text('Notification hooks'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context),
        icon: const Icon(Icons.add_outlined),
        label: const Text('New hook'),
      ),
      body: MaxWidthBody(
        child: ValueListenableBuilder(
          valueListenable: SCommSettings.changes,
          builder: (context, _, _) {
            final hooks = NotificationHook.load();
            return Column(
              children: [
                const ListTile(
                  leading: Icon(Icons.info_outlined),
                  subtitle: Text(
                    'Small Lua scripts that change what a notification says, '
                    'or hide it. They run on this device, from top to bottom, '
                    'each on the result of the one before. If one fails, it '
                    'is skipped.\n\n'
                    'Your hooks are shared with your other s-comm apps '
                    "through your account, where the homeserver's admins can "
                    "read them, so don't put secrets in them. Each app asks "
                    'you before it runs one from somewhere else.',
                  ),
                ),
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: hooks.length,
                  onReorderItem: (from, to) {
                    hooks.insert(to, hooks.removeAt(from));
                    NotificationHook.save(hooks);
                  },
                  itemBuilder: (context, i) => ListTile(
                    key: ValueKey(i),
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: const Icon(Icons.drag_handle_outlined),
                    ),
                    title: Text(hooks[i].name),
                    subtitle: hooks[i].isAllowed
                        ? null
                        : const Text(
                            'New or changed elsewhere. Switch it on to review it.',
                          ),
                    trailing: Switch.adaptive(
                      value: hooks[i].isActive,
                      onChanged: (enabled) => hooks[i].isAllowed
                          ? hooks[i].replaceEnabled(enabled)
                          : _review(context, hooks[i]),
                    ),
                    onTap: () => _edit(context, hooks[i]),
                  ),
                ),
                // Room for the button.
                const SizedBox(height: 88),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// What the editor was closed with: the hook, or null to delete it.
typedef _EditorResult = ({NotificationHook? hook});

const _codeStyle = TextStyle(fontFamily: 'JetBrainsMono', fontSize: 13);

const _newHookScript = r'''
-- Shows who wrote, how many words, and one of them.
local words = {}
for word in notification.body:gmatch("[%w']+") do
  table.insert(words, word)
end
if #words == 0 then return end

return "Sender: " .. notification.sender
  .. "\nWC: " .. #words
  .. "\nRandom word: " .. words[math.random(#words)]
''';

const _help = '''
Change these:
  notification.title    the chat's name
  notification.sender   shown in group chats, "" to leave out
  notification.body     the message (changing it also hides its picture)

Or return a text to show only that, or return false to hide the notification.

Also there to read:
  notification.room, room_id, sender_id
  notification.direct   true in a direct chat
  notification.type     such as "m.text" or "m.image"
  notification.hour, minute, weekday (Monday is 1)

Hide a noisy chat at night:
  if notification.room == "Memes" and notification.hour < 8 then
    return false
  end

The language is Lua 5.3 with its string, table and math functions, but no goto, files or network. On Android, hiding most of your notifications can make Google deliver the rest later.''';

class NotificationHookEditor extends StatefulWidget {
  /// The hook to edit, or null for a new one.
  final NotificationHook? hook;

  const NotificationHookEditor({super.key, this.hook});

  @override
  State<NotificationHookEditor> createState() => _NotificationHookEditorState();
}

class _NotificationHookEditorState extends State<NotificationHookEditor> {
  late final _name = TextEditingController(text: widget.hook?.name);
  late final _script = TextEditingController(
    text: widget.hook?.script ?? _newHookScript,
  );
  final _sender = TextEditingController(text: 'Sintfoap');
  final _message = TextEditingController(
    text:
        "personally, I believe there's a simple solution to the homeless "
        'problem',
  );

  String? _error;
  HookResult? _result;

  @override
  void dispose() {
    for (final controller in [_name, _script, _sender, _message]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _attempt(void Function() run) {
    setState(() {
      _error = null;
      _result = null;
      try {
        run();
      } on LuaScriptException catch (e) {
        _error = e.message;
      }
    });
  }

  void _try() => _attempt(
    () => _result = runNotificationHook(
      _script.text,
      (title: 'Test chat', sender: _sender.text, body: _message.text),
      (
        senderId: '@sintfoap:ws42.top',
        room: 'Test chat',
        roomId: '!test:ws42.top',
        direct: false,
        type: 'm.text',
        time: DateTime.now(),
      ),
    ),
  );

  void _save() {
    _attempt(() => LuaSandbox.check(_script.text));
    if (_error != null) return;
    final name = _name.text.trim();
    Navigator.of(context).pop<_EditorResult>((
      hook: NotificationHook(
        name: name.isEmpty ? 'Untitled hook' : name,
        script: _script.text,
        enabled: widget.hook?.enabled ?? true,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = _error;
    final result = _result;
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: Text(widget.hook == null ? 'New hook' : 'Edit hook'),
        actions: [
          if (widget.hook != null)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outlined),
              onPressed: () =>
                  Navigator.of(context).pop<_EditorResult>((hook: null)),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton(onPressed: _save, child: const Text('Save')),
          ),
        ],
      ),
      body: MaxWidthBody(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  border: OutlineInputBorder(),
                ),
              ),
              TextField(
                controller: _script,
                minLines: 10,
                maxLines: null,
                autocorrect: false,
                enableSuggestions: false,
                smartQuotesType: SmartQuotesType.disabled,
                smartDashesType: SmartDashesType.disabled,
                style: _codeStyle,
                decoration: const InputDecoration(
                  labelText: 'Script',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
              if (error != null)
                Text(error, style: TextStyle(color: theme.colorScheme.error)),
              ExpansionTile(
                title: const Text('What a script can do'),
                shape: const Border(),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 16),
                children: [
                  SelectableText(
                    _help,
                    style: _codeStyle.copyWith(fontSize: 12),
                  ),
                ],
              ),
              TextField(
                controller: _sender,
                decoration: const InputDecoration(
                  labelText: 'Test sender',
                  border: OutlineInputBorder(),
                ),
              ),
              TextField(
                controller: _message,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Test message',
                  border: OutlineInputBorder(),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _try,
                icon: const Icon(Icons.play_arrow_outlined),
                label: const Text('Try it'),
              ),
              if (result != null) _HookPreview(result),
            ],
          ),
        ),
      ),
    );
  }
}

class _HookPreview extends StatelessWidget {
  final HookResult result;

  const _HookPreview(this.result);

  @override
  Widget build(BuildContext context) {
    final text = result.text;
    return Card(
      margin: EdgeInsets.zero,
      child: Column(
        children: [
          if (text == null)
            const ListTile(
              leading: Icon(Icons.notifications_off_outlined),
              title: Text('No notification'),
            )
          else
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: Text(text.title),
              subtitle: Text(
                text.sender.isEmpty
                    ? text.body
                    : '${text.sender}: ${text.body}',
              ),
            ),
          if (result.printed.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.terminal_outlined),
              title: const Text('Printed'),
              subtitle: Text(result.printed.join('\n')),
            ),
        ],
      ),
    );
  }
}
