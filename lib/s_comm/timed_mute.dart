// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:collection/collection.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/scheduled_send.dart';
import 'package:fluffychat/s_comm/scheduled_send_ui.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Mutes that end by themselves.
///
/// The mute is Matrix's own push rule, so it counts in every app. The server
/// can't end one, so the time is kept in the room's account data and s-comm
/// takes the rule away: whichever of your devices gets to it first. What wakes
/// it is the timer and alarm of [SCommScheduledSend].
abstract class SCommTimedMute {
  static const accountDataKey = 'top.ws42.scomm.muted_until';
  static const _until = 'until';

  /// The rooms whose mute couldn't be ended yet, as when offline.
  static final _failed = <Room, ({int attempts, DateTime retryAt})>{};

  static DateTime? _read(Map<String, Object?>? content) =>
      switch (content?[_until]) {
        final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
        _ => null,
      };

  static Iterable<Room> _rooms(Client client) => client.isLogged()
      ? client.rooms.where((r) => r.membership == Membership.join)
      : const [];

  /// Hears of mutes set or changed on another device.
  static void listen(Client client) => client.onSync.stream
      .where(
        (sync) =>
            sync.rooms?.join?.values.any(
              (room) =>
                  room.accountData?.any((e) => e.type == accountDataKey) ??
                  false,
            ) ??
            false,
      )
      .listen((_) => SCommScheduledSend.rearm());

  /// When there is next something to end, or null if there's nothing.
  static DateTime? next(List<Client> clients) => clients
      .expand(_rooms)
      .map((room) {
        final until = room.sCommMutedUntil;
        final retryAt = _failed[room]?.retryAt;
        return until == null || retryAt == null || until.isAfter(retryAt)
            ? until
            : retryAt;
      })
      .nonNulls
      .minOrNull;

  /// Ends the mutes whose time has come. With [retryNow], also those that wait
  /// for their next attempt. Never throws.
  static Future<void> endDue(
    List<Client> clients, {
    bool retryNow = false,
  }) async {
    for (final client in clients.toList()) {
      await client.roomsLoading;
      await client.accountDataLoading;
      for (final room in _rooms(client).toList()) {
        final until = room.sCommMutedUntil;
        final now = DateTime.now();
        if (until == null || until.isAfter(now)) continue;
        final failed = _failed[room];
        if (!retryNow && failed != null && failed.retryAt.isAfter(now)) {
          continue;
        }
        try {
          await _end(room).timeout(const Duration(minutes: 1));
          _failed.remove(room);
        } catch (e, s) {
          Logs().w('Unable to end a mute', e, s);
          final attempts = failed?.attempts ?? 0;
          _failed[room] = (
            attempts: attempts + 1,
            // 1, 2, 4, 8 and then every 15 minutes.
            retryAt: DateTime.now().add(
              Duration(minutes: min(1 << min(attempts, 4), 15)),
            ),
          );
        }
      }
    }
  }

  static Future<void> _end(Room room) async {
    final client = room.client;
    // From the server: another device may have ended or changed it since this
    // one last synced.
    Map<String, Object?> content;
    try {
      content = await client.getAccountDataPerRoom(
        client.userID!,
        room.id,
        accountDataKey,
      );
    } on MatrixException catch (e) {
      if (e.error != MatrixError.M_NOT_FOUND) rethrow;
      content = {};
    }
    final until = _read(content);
    if (until == null || until.isAfter(DateTime.now())) {
      _keep(room, content);
      return;
    }
    try {
      await client.deletePushRule(PushRuleKind.room, room.id);
    } on MatrixException catch (e) {
      // Unmuted already, in another app.
      if (e.error != MatrixError.M_NOT_FOUND) rethrow;
    }
    if (PlatformInfos.isMobile &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      // A phone in the background doesn't sync, and would go on dropping this
      // room's pushes by the rule it remembers. Before the time is cleared, so
      // that it's tried again if this fails.
      await client.oneShotSync().timeout(const Duration(seconds: 30));
    }
    await _write(room, null);
  }

  static Future<void> _write(Room room, DateTime? until) async {
    final content = <String, Object?>{_until: ?until?.millisecondsSinceEpoch};
    await room.client.setAccountDataPerRoom(
      room.client.userID!,
      room.id,
      accountDataKey,
      content,
    );
    _keep(room, content);
  }

  /// Ahead of the sync that brings it.
  static void _keep(Room room, Map<String, Object?> content) =>
      room.roomAccountData[accountDataKey] = BasicEvent(
        type: accountDataKey,
        content: content,
      );

  @visibleForTesting
  static void reset() => _failed.clear();
}

extension SCommMutedRoom on Room {
  /// When this room's mute ends, or null if it has no end.
  DateTime? get sCommMutedUntil => SCommTimedMute._read(
    roomAccountData[SCommTimedMute.accountDataKey]?.content,
  );

  /// Mutes all but mentions, until [until] or for good.
  Future<void> sCommMute({DateTime? until}) async {
    // The time first: the other way round, a failure in between would leave
    // the room muted for good.
    if (until != null || sCommMutedUntil != null) {
      await SCommTimedMute._write(this, until);
    }
    SCommTimedMute._failed.remove(this);
    await setPushRuleState(PushRuleState.mentionsOnly);
    SCommScheduledSend.rearm();
  }

  Future<void> sCommUnmute() async {
    await setPushRuleState(PushRuleState.notify);
    if (sCommMutedUntil != null) await SCommTimedMute._write(this, null);
    SCommTimedMute._failed.remove(this);
    SCommScheduledSend.rearm();
  }

  /// "Unmute chat", with when it would unmute by itself.
  String sCommUnmuteLabel(BuildContext context) {
    final label = L10n.of(context).unmuteChat;
    final until = sCommMutedUntil;
    return until == null
        ? label
        : '$label (muted until ${sCommWhen(context, until)})';
  }
}

/// Unmutes [room], or asks for how long to mute it.
Future<void> sCommToggleMute(BuildContext context, Room room) async {
  if (room.pushRuleState != PushRuleState.notify) {
    await showFutureLoadingDialog(context: context, future: room.sCommUnmute);
    return;
  }
  final now = DateTime.now();
  final picked = await showAdaptiveBottomSheet<({DateTime? until, bool pick})>(
    context: context,
    builder: (context) {
      void choose(DateTime? until, {bool pick = false}) =>
          Navigator.of(context).pop((until: until, pick: pick));
      return SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(L10n.of(context).muteChat),
              subtitle: Text(
                PlatformInfos.isAndroid
                    ? 'Mentions still notify you. To end a timed mute, this '
                          'phone has to be on and online.'
                    : 'Mentions still notify you. A timed mute ends when '
                          's-comm is open on one of your devices.',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.notifications_off_outlined),
              title: const Text('Until I unmute it'),
              onTap: () => choose(null),
            ),
            for (final hours in [1, 8])
              ListTile(
                leading: const Icon(Icons.hourglass_bottom_outlined),
                title: Text('For $hours ${hours == 1 ? 'hour' : 'hours'}'),
                onTap: () => choose(DateTime.now().add(Duration(hours: hours))),
              ),
            ListTile(
              leading: const Icon(Icons.schedule_outlined),
              title: Text('Until ${sCommWhen(context, nextTimeAt(8, now))}'),
              onTap: () => choose(nextTimeAt(8, now)),
            ),
            ListTile(
              leading: const Icon(Icons.edit_calendar_outlined),
              title: const Text('Pick a date and time'),
              onTap: () => choose(null, pick: true),
            ),
          ],
        ),
      );
    },
  );
  if (picked == null || !context.mounted) return;
  var until = picked.until;
  if (picked.pick) {
    until = await sCommPickDateAndTime(context);
    if (until == null || !context.mounted) return;
  }
  if (until != null && !until.isAfter(DateTime.now())) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('That time has already passed')),
    );
    return;
  }
  await showFutureLoadingDialog(
    context: context,
    future: () => room.sCommMute(until: until),
  );
}
