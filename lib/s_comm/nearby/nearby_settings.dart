// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/message_bar.dart';
import 'package:fluffychat/s_comm/nearby/nearby.dart';
import 'package:fluffychat/s_comm/nearby/nearby_page.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Turns Nearby on, in Settings > s-comm. Nothing where it can't work.
class NearbySettings extends StatefulWidget {
  const NearbySettings({super.key});

  @override
  State<NearbySettings> createState() => _NearbySettingsState();
}

class _NearbySettingsState extends State<NearbySettings> {
  final _supported = SCommNearby.isSupported();
  bool _busy = false;

  Future<void> _set(bool on) async {
    setState(() => _busy = true);
    try {
      if (!on) {
        await SCommNearby.turnOff();
      } else if (!await SCommNearby.turnOn(Matrix.of(context).client)) {
        sCommShowMessage('Nearby needs to be allowed to find nearby devices');
      }
    } catch (_) {
      sCommShowMessage("That didn't work. Try again");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _supported,
    builder: (context, supported) => supported.data != true
        ? const SizedBox.shrink()
        : ValueListenableBuilder(
            valueListenable: SCommSettings.changes,
            builder: (context, _, _) => Column(
              children: [
                SwitchListTile.adaptive(
                  value: SCommNearby.isOn,
                  secondary: const Icon(Icons.bluetooth_outlined),
                  title: const Text('Nearby (Bluetooth)'),
                  subtitle: const Text(
                    'Chat with friends in Bluetooth range, without internet. '
                    'Friends you have a direct chat with, and who have this on '
                    'too, get your key through Matrix. The radio stays off '
                    'until you turn it on, for some hours at a time. New: how '
                    "much battery it takes hasn't been measured yet.",
                  ),
                  onChanged: _busy ? null : _set,
                ),
                if (SCommNearby.isOn)
                  ListTile(
                    title: const Text('Open Nearby'),
                    trailing: const Icon(Icons.chevron_right_outlined),
                    onTap: () => context.go(NearbyPage.route),
                  ),
              ],
            ),
          ),
  );
}

/// Turns Nearby off and deletes what it kept.
class NearbyOffTile extends StatelessWidget {
  const NearbyOffTile({super.key});

  Future<void> _delete(BuildContext context) async {
    final answer = await showOkCancelAlertDialog(
      context: context,
      title: 'Delete all Nearby chats?',
      message:
          'This turns Nearby off. Its chats are only on this phone, so nothing '
          'can bring them back.',
      okLabel: 'Delete',
      isDestructive: true,
    );
    if (answer != OkCancelResult.ok) return;
    try {
      await SCommNearby.turnOff(deleteChats: true);
    } catch (_) {
      sCommShowMessage("That didn't work. Try again");
    }
  }

  @override
  Widget build(BuildContext context) => ListTile(
    textColor: Theme.of(context).colorScheme.error,
    iconColor: Theme.of(context).colorScheme.error,
    leading: const Icon(Icons.delete_outlined),
    title: const Text('Turn off and delete all Nearby chats'),
    onTap: () => _delete(context),
  );
}
