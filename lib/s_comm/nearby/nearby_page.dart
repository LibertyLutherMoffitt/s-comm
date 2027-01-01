// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/message_bar.dart';
import 'package:fluffychat/s_comm/nearby/nearby.dart';
import 'package:fluffychat/s_comm/nearby/nearby_friends.dart';
import 'package:fluffychat/s_comm/nearby/nearby_settings.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/s_comm_settings_page.dart';
import 'package:fluffychat/s_comm/scheduled_send_ui.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _try(Future<void> Function() action) async {
  try {
    await action();
  } catch (_) {
    sCommShowMessage("That didn't work. Try again");
  }
}

/// Friends in Bluetooth range, and the switch for the radio.
class NearbyPage extends StatefulWidget {
  static const route = '/rooms/nearby';

  const NearbyPage({super.key});

  @override
  State<NearbyPage> createState() => _NearbyPageState();
}

class _NearbyPageState extends State<NearbyPage> {
  static const _batteryLimits = [5, 10, 15, 20, 30, 50];

  Timer? _clock;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Bluetooth or its permission may have changed in Android's settings.
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    // Distances and the time left change without anybody saying so.
    _clock = Timer.periodic(const Duration(seconds: 10), (_) => _refresh());
    _refresh();
    if (SCommNearby.isOn) SCommNearby.askFriends();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _refresh() {
    if (SCommNearby.isOn) _try(SCommNearby.refresh);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: Center(
        child: FluffyThemes.isColumnMode(context)
            ? CloseButton(onPressed: () => context.go('/rooms'))
            : BackButton(onPressed: () => context.go('/rooms')),
      ),
      title: const Text('Nearby'),
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([
          SCommNearby.changes,
          SCommSettings.changes,
        ]),
        builder: (context, _) {
          if (!SCommNearby.isOn) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 16,
                children: [
                  const Text('Nearby is off.'),
                  FilledButton(
                    onPressed: () => context.go(SCommSettingsPage.route),
                    child: const Text('Open the settings'),
                  ),
                ],
              ),
            );
          }
          final state = SCommNearby.state;
          if (state == null) {
            return const Center(child: CircularProgressIndicator.adaptive());
          }
          return ListView(
            children: [
              _Radio(state),
              const Divider(),
              _People(state),
              const Divider(),
              ListTile(
                title: const Text('Turn off at a low battery'),
                subtitle: const Text('Unless the phone is charging'),
                trailing: DropdownButton<int>(
                  value: state.lowBattery,
                  items: [
                    for (final percent in {
                      ..._batteryLimits,
                      state.lowBattery,
                    }.toList()..sort())
                      DropdownMenuItem(
                        value: percent,
                        child: Text('$percent%'),
                      ),
                  ],
                  onChanged: (percent) => percent == null
                      ? null
                      : _try(() => SCommNearby.setLowBattery(percent)),
                ),
              ),
              const NearbyOffTile(),
            ],
          );
        },
      ),
    ),
  );
}

class _Radio extends StatelessWidget {
  static const _hours = [1, 4, 8];

  final NearbyState state;

  const _Radio(this.state);

  Future<void> _radioOn(int hours) => _try(() async {
    final problem = await SCommNearby.radioOn(Duration(hours: hours));
    if (problem != null) sCommShowMessage(problem);
  });

  @override
  Widget build(BuildContext context) {
    final until = state.until;
    final looking = state.lookingUntil;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!state.permitted)
          ListTile(
            leading: const Icon(Icons.warning_amber_outlined),
            title: const Text("s-comm isn't allowed to use Bluetooth"),
            subtitle: const Text(
              "If Android doesn't ask, allow nearby devices in its settings for "
              's-comm.',
            ),
            onTap: () => _try(SCommNearby.askPermission),
          )
        else if (!state.bluetooth)
          ListTile(
            leading: const Icon(Icons.bluetooth_disabled_outlined),
            title: const Text("This phone's Bluetooth is off"),
            subtitle: const Text('Tap to turn it on'),
            onTap: () => _try(SCommNearby.turnOnBluetooth),
          ),
        ListTile(
          leading: Icon(
            until == null
                ? Icons.bluetooth_disabled_outlined
                : Icons.bluetooth_connected_outlined,
          ),
          title: Text(
            until == null
                ? 'Not connecting'
                : 'On until ${sCommWhen(context, until)}',
          ),
          subtitle: Text(
            until == null
                ? 'Uses no battery. What you write waits on this phone.'
                : "Uses battery. This phone also passes on other people's "
                      "messages, which it can't read.",
          ),
          trailing: until == null
              ? null
              : FilledButton.tonal(
                  onPressed: () => _try(SCommNearby.radioOff),
                  child: const Text('Turn off'),
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(until == null ? 'Turn on for' : 'From now, stay on for'),
              Wrap(
                spacing: 8,
                children: [
                  for (final hours in _hours)
                    ActionChip(
                      label: Text(hours == 1 ? '1 hour' : '$hours hours'),
                      onPressed: () => _radioOn(hours),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (until != null)
          ListTile(
            leading: looking == null
                ? const Icon(Icons.search_outlined)
                : const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  ),
            title: Text(
              looking == null
                  ? 'Meet for the first time'
                  : 'Looking for friends',
            ),
            subtitle: const Text(
              'Phones that never connected have to find each other. Do this on '
              'both, side by side. It stops after 5 minutes.',
            ),
            trailing: looking == null
                ? null
                : TextButton(
                    onPressed: () => _try(SCommNearby.stopLooking),
                    child: const Text('Stop'),
                  ),
            onTap: looking == null ? () => _try(SCommNearby.look) : null,
          ),
      ],
    );
  }
}

class _People extends StatelessWidget {
  final NearbyState state;

  const _People(this.state);

  @override
  Widget build(BuildContext context) {
    final locals = MatrixLocals(L10n.of(context));
    final friends = [
      for (final friend in SCommNearby.friends.all)
        (
          friend,
          SCommNearby.nameOf(friend.userId, locals),
          state.peers[friend.card.id],
        ),
    ];
    int rank(NearbyPeer? peer) => (peer?.reach ?? NearbyReach.offline).index;
    friends.sort((a, b) {
      final byReach = rank(a.$3).compareTo(rank(b.$3));
      return byReach != 0
          ? byReach
          : a.$2.toLowerCase().compareTo(b.$2.toLowerCase());
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (friends.isEmpty)
          const ListTile(
            leading: Icon(Icons.group_outlined),
            title: Text('No friends with Nearby yet'),
            subtitle: Text(
              'They show up here once they turn it on in Settings > s-comm too. '
              'You need a direct chat with them, and internet this once: your '
              'keys are exchanged through Matrix.',
            ),
          ),
        for (final (friend, name, peer) in friends)
          ListTile(
            leading: Avatar(
              mxContent: SCommNearby.roomOf(friend.userId)?.avatar,
              name: name,
              client: SCommNearby.client,
            ),
            title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                nearbyReachText(friend, peer, radioOn: state.until != null),
                if (peer != null && peer.waiting > 0) '${peer.waiting} waiting',
              ].join(' · '),
            ),
            trailing: peer == null || peer.unread == 0
                ? null
                : Badge(label: Text('${peer.unread}')),
            onTap: () => context.go(SCommNearby.chatRoute(friend.userId)),
          ),
      ],
    );
  }
}

/// Where [friend] is, in words.
String nearbyReachText(
  NearbyFriend friend,
  NearbyPeer? peer, {
  required bool radioOn,
}) {
  if (friend.off) return 'Turned Nearby off';
  if (!radioOn) return 'Ready';
  return switch (peer?.reach) {
    NearbyReach.direct => 'Connected',
    NearbyReach.relay => "Reachable through others' phones",
    NearbyReach.nearby => 'Close by, connecting',
    NearbyReach.offline || null => 'Out of range',
  };
}
