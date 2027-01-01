// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:collection/collection.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/nearby/nearby_friends.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/notification_hooks/notification_hook.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/system_l10n.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/utils/notifications/push_helper.dart';
import 'package:fluffychat/utils/platform_infos.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:matrix/matrix.dart';

/// A message as SCommNearby.kt gives it.
class NearbyMessage {
  final String id;
  final bool mine;
  final DateTime time;

  /// Written by s-comm, such as that somebody has a new key.
  final bool system;
  final String text;
  final String? replyTo;
  final bool edited;
  final bool deleted;

  /// sent, delivered or read.
  final String state;
  final bool read;
  final Map<String, ({int count, bool mine})> reactions;

  NearbyMessage.fromMap(Map<Object?, Object?> map)
    : id = map['id'] as String,
      mine = map['mine'] == true,
      time = DateTime.fromMillisecondsSinceEpoch(map['ts'] as int),
      system = map['system'] == true,
      text = map['text'] as String,
      replyTo = map['reply_to'] as String?,
      edited = map['edited'] == true,
      deleted = map['deleted'] == true,
      state = map['state'] as String,
      read = map['read'] == true,
      reactions = {
        for (final MapEntry(:key, :value)
            in (map['reactions'] as Map<Object?, Object?>? ?? const {}).entries)
          if (value case {'count': final int count, 'mine': final bool mine})
            key as String: (count: count, mine: mine),
      };
}

/// How far a friend is: connected, reachable through other phones, or neither.
enum NearbyReach { direct, relay, nearby, offline }

typedef NearbyPeer = ({
  NearbyReach reach,
  int unread,
  int waiting,
  NearbyMessage? last,
});

/// What the phone's Bluetooth and Muninn's mesh are doing.
class NearbyState {
  final bool permitted;
  final bool bluetooth;

  /// When the radio goes off, or null while it's off.
  final DateTime? until;

  /// When it stops looking for new phones, or null if it isn't.
  final DateTime? lookingUntil;

  /// The radio goes off when the battery is down to this percentage.
  final int lowBattery;
  final String id;
  final String key;
  final String? addr;
  final Map<String, NearbyPeer> peers;

  NearbyState.fromMap(Map<Object?, Object?> map)
    : permitted = map['permitted'] == true,
      bluetooth = map['bluetooth'] == true,
      until = switch (map['until']) {
        final int until => DateTime.fromMillisecondsSinceEpoch(until),
        _ => null,
      },
      lookingUntil = switch (map['looking']) {
        final int left when left > 0 => DateTime.now().add(
          Duration(seconds: left),
        ),
        _ => null,
      },
      lowBattery = map['low_battery'] as int,
      id = map['id'] as String,
      key = map['key'] as String,
      addr = map['addr'] as String?,
      peers = {
        for (final MapEntry(:key, :value)
            in (map['peers'] as Map<Object?, Object?>).entries)
          if (value case final Map<Object?, Object?> peer)
            key as String: (
              reach:
                  NearbyReach.values.asNameMap()[peer['state']] ??
                  NearbyReach.offline,
              unread: peer['unread'] as int,
              waiting: peer['waiting'] as int,
              last: switch (peer['last']) {
                final Map<Object?, Object?> last => NearbyMessage.fromMap(last),
                _ => null,
              },
            ),
      };
}

/// Chat with friends in Bluetooth range, without internet. On Android only.
///
/// SCommNearby.kt has the chats and the radio, which is off until it's switched
/// on for some hours. This side knows who is who: friends' keys come through
/// Matrix, in encrypted messages between devices, so nobody nearby can pretend
/// to be them.
///
/// It is for one account, as its ID on Bluetooth would otherwise show friends
/// of one account that the other is yours, too.
abstract class SCommNearby {
  static const _channel = MethodChannel('top.ws42.scomm/nearby');
  static const _eventType = 'top.ws42.scomm.nearby';
  static const channelId = 'scomm_nearby_messages';
  static const _roomPrefix = 'nearby/';

  static const _p = 'top.ws42.scomm.nearby';
  static const _accountKey = '$_p.account';
  static const _sinceKey = '$_p.since';
  static const _friendsKey = '$_p.friends';
  static const _askedKey = '$_p.asked';
  static const _toldKey = '$_p.told';

  /// Goes up whenever something here changes.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  static List<Client> _clients = const [];
  static StreamSubscription<ToDeviceEvent>? _toDevice;
  static final _notifications = FlutterLocalNotificationsPlugin();

  static NearbyState? _state;
  static NearbyState? get state => _state;

  static NearbyFriends _friends = NearbyFriends();
  static NearbyFriends get friends => _friends;

  /// Tests don't run on Android.
  @visibleForTesting
  static bool? onAndroid;
  static bool get _onAndroid => onAndroid ?? PlatformInfos.isAndroid;

  /// Whose chat is on screen.
  static String? openChat;

  static bool get isOn =>
      _onAndroid && SCommSettings.nearby.value && client != null;

  /// The account it's on for.
  static Client? get client {
    final name = AppSettings.store.getString(_accountKey);
    return _clients.firstWhereOrNull(
      (client) => client.clientName == name && client.isLogged(),
    );
  }

  static int get _since => AppSettings.store.getInt(_sinceKey) ?? 0;

  /// Whether this phone can do it: Android 12 or newer, with Bluetooth.
  static Future<bool> isSupported() async {
    if (!_onAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('supported') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> start(List<Client> clients) async {
    _clients = clients;
    if (!isOn) return;
    try {
      _load();
      _listen();
      await _pushFriends();
      await refresh();
      await askFriends();
    } catch (e, s) {
      Logs().e('[Nearby] Unable to start', e, s);
    }
  }

  static void _listen() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'changed':
          if (isOn) await refresh();
        case 'message':
          if (isOn) await _notify(call.arguments as String);
      }
    });
    _toDevice?.cancel();
    final client = SCommNearby.client;
    _toDevice = client?.onToDeviceEvent.stream
        .where((event) => event.type == _eventType)
        .listen(
          (event) => _onToDevice(client, event).catchError(
            (Object e, StackTrace s) =>
                Logs().e('[Nearby] Unable to handle a key', e, s),
          ),
        );
  }

  static void _load() {
    final stored = AppSettings.store.getString(_friendsKey);
    try {
      _friends = stored == null
          ? NearbyFriends()
          : NearbyFriends.fromJson(stored);
    } catch (e, s) {
      Logs().e('[Nearby] Unreadable friends', e, s);
      _friends = NearbyFriends();
    }
  }

  // Turning it on and off

  /// Turns the feature on for [client], but not its radio. False if the user
  /// doesn't allow Bluetooth.
  static Future<bool> turnOn(Client client) async {
    if (await _channel.invokeMethod<bool>('askPermission') != true) {
      return false;
    }
    final store = AppSettings.store;
    if (store.getString(_accountKey) != client.clientName) {
      // Another account is somebody else on Bluetooth, too.
      await _wipe();
      await store.setString(_accountKey, client.clientName);
    }
    await store.setInt(_sinceKey, DateTime.now().millisecondsSinceEpoch);
    await store.remove(_askedKey);
    await store.remove(_toldKey);
    await SCommSettings.nearby.setItem(true);
    if (!_clients.contains(client)) _clients = [..._clients, client];
    await start(_clients);
    return true;
  }

  /// Turns the feature off, and tells friends. With [deleteChats], nothing of
  /// it stays on this device.
  static Future<void> turnOff({bool deleteChats = false}) async {
    final client = SCommNearby.client;
    final id = _state?.id;
    await _channel.invokeMethod<void>('stop');
    await SCommSettings.nearby.setItem(false);
    await _toDevice?.cancel();
    _toDevice = null;
    final told = _friends.all.where((friend) => !friend.off).toList();
    if (deleteChats) await _wipe();
    _state = null;
    changes.value++;
    if (client == null || id == null) return;
    try {
      await _send(
        client,
        [for (final friend in told) ?_device(client, friend)],
        {'kind': 'off', 'id': id},
      );
    } catch (e, s) {
      // They'll see that this phone is never in range.
      Logs().w('[Nearby] Unable to tell friends that it is off', e, s);
    }
  }

  /// Leaves nothing behind when its account is signed out.
  static Future<void> removeForClient(String clientName) async {
    if (!_onAndroid || AppSettings.store.getString(_accountKey) != clientName) {
      return;
    }
    await SCommSettings.nearby.setItem(false);
    await _toDevice?.cancel();
    _toDevice = null;
    await _wipe();
  }

  static Future<void> _wipe() async {
    await _channel.invokeMethod<void>('wipe');
    for (final friend in _friends.all) {
      await _notifications.cancel(id: _notificationId(friend.userId));
    }
    _friends = NearbyFriends();
    _state = null;
    for (final key in [
      _accountKey,
      _sinceKey,
      _friendsKey,
      _askedKey,
      _toldKey,
    ]) {
      await AppSettings.store.remove(key);
    }
    changes.value++;
  }

  // The radio

  /// Switches the radio on for [time]. Returns why it can't, or null.
  static Future<String?> radioOn(Duration time) async {
    try {
      await _channel.invokeMethod<void>('start', {
        'until': DateTime.now().add(time).millisecondsSinceEpoch,
      });
      await refresh();
      return null;
    } on PlatformException catch (e) {
      return switch (e.code) {
        'permission' => 'Allow s-comm to find nearby devices first',
        'bluetooth_off' => 'Turn on Bluetooth first',
        'low_battery' =>
          'The battery is too low. You can change the limit on this page',
        _ => 'Unable to turn on Bluetooth chat',
      };
    }
  }

  static Future<void> radioOff() async {
    await _channel.invokeMethod<void>('stop');
    await refresh();
  }

  /// Looks for phones that this one never met, for five minutes. Android asks
  /// whether others may see this phone meanwhile.
  static Future<void> look() async {
    await _channel.invokeMethod<void>('look', {'visible': true});
    await refresh();
  }

  static Future<void> stopLooking() async {
    await _channel.invokeMethod<void>('stopLooking');
    await refresh();
  }

  static Future<bool> askPermission() async {
    final allowed = await _channel.invokeMethod<bool>('askPermission') ?? false;
    await refresh();
    return allowed;
  }

  static Future<void> turnOnBluetooth() =>
      _channel.invokeMethod<void>('turnOnBluetooth');

  static Future<void> setLowBattery(int percent) async {
    await _channel.invokeMethod<void>('lowBattery', {'percent': percent});
    await refresh();
  }

  // Chats

  static Future<List<NearbyMessage>> history(
    NearbyFriend friend, {
    int limit = 100,
  }) async => [
    for (final map
        in await _channel.invokeListMethod<Map<Object?, Object?>>('history', {
              'peer': friend.card.id,
              'limit': limit,
            }) ??
            const <Map<Object?, Object?>>[])
      NearbyMessage.fromMap(map),
  ];

  /// Sends [text], now or as soon as they're in range.
  static Future<void> send(
    NearbyFriend friend,
    String text, {
    String? replyTo,
  }) async {
    await _channel.invokeMethod<void>('send', {
      'peer': friend.card.id,
      'text': text,
      'reply_to': replyTo,
    });
    await refresh();
  }

  static Future<void> react(
    NearbyFriend friend,
    NearbyMessage message,
    String emoji,
  ) async {
    await _channel.invokeMethod<void>('react', {
      'peer': friend.card.id,
      'id': message.id,
      'emoji': emoji,
      'remove': message.reactions[emoji]?.mine ?? false,
    });
    await refresh();
  }

  static Future<void> markRead(NearbyFriend friend) async {
    await _channel.invokeMethod<void>('markRead', {
      'peer': friend.card.id,
      'receipts': AppSettings.sendPublicReadReceipts.value,
    });
    await _notifications.cancel(id: _notificationId(friend.userId));
  }

  static Future<void> deleteChat(NearbyFriend friend) async {
    await _channel.invokeMethod<void>('deleteChat', {'peer': friend.card.id});
    await refresh();
  }

  static Future<void>? _refreshing;
  static bool _refreshAgain = false;

  /// Reads the state anew. Calls during one share the next.
  static Future<void> refresh() {
    _refreshAgain = true;
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  static Future<void> _refresh() async {
    while (_refreshAgain) {
      _refreshAgain = false;
      final map = await _channel.invokeMapMethod<Object?, Object?>('state');
      if (map == null) return;
      final addr = _state?.addr;
      final next = NearbyState.fromMap(map);
      // Turned off meanwhile.
      if (!isOn) return;
      _state = next;
      changes.value++;
      // Friends who have this can connect without looking for this phone.
      if (addr != next.addr) unawaited(_tellFriends());
    }
  }

  // Keys through Matrix

  /// The people with a direct chat, who are the friends here.
  static Iterable<Room> _directChats(Client client) => client.rooms.where(
    (room) =>
        room.membership == Membership.join &&
        room.isDirectChat &&
        !room.isAbandonedDMRoom,
  );

  static Room? roomOf(String userId) {
    final client = SCommNearby.client;
    return client == null
        ? null
        : _directChats(
            client,
          ).firstWhereOrNull((room) => room.directChatMatrixID == userId);
  }

  static String nameOf(String userId, MatrixLocals locals) =>
      client?.sCommNickname(userId) ??
      roomOf(userId)?.sCommDisplayname(locals) ??
      userId;

  /// Asks friends who weren't asked yet whether they have Nearby on. It doesn't
  /// say anything about this phone but that it's on here.
  static Future<void> askFriends() async {
    final client = SCommNearby.client;
    if (client == null || !isOn) return;
    final store = AppSettings.store;
    final asked = {...?store.getStringList(_askedKey)};
    final people = {
      for (final room in _directChats(client)) ?room.directChatMatrixID,
    }.difference(asked)..remove(client.userID?.toString());
    if (people.isEmpty) return;
    try {
      await client.userDeviceKeysLoading;
      await client.updateUserDeviceKeys(additionalUsers: people);
      await _send(
        client,
        [
          for (final person in people)
            ...?client.userDeviceKeys[UserId(person)]?.deviceKeys.values,
        ],
        const {'kind': 'ask'},
      );
      await store.setStringList(_askedKey, [...asked, ...people]);
    } catch (e, s) {
      // Offline, most likely. The next start or look at the page asks again.
      Logs().w('[Nearby] Unable to ask friends', e, s);
    }
  }

  static DeviceKeys? _device(Client client, NearbyFriend friend) =>
      client.userDeviceKeys[UserId(friend.userId)]?.deviceKeys[DeviceId(
        friend.deviceId,
      )];

  static Future<void> _send(
    Client client,
    List<DeviceKeys> devices,
    Map<String, Object?> content,
  ) async {
    final trusted = devices.where((device) => device.encryptToDevice).toList();
    if (trusted.isEmpty) return;
    await client.sendToDeviceEncryptedChunked(trusted, _eventType, content);
  }

  /// Sends this phone's card to [device], unless [onlyNew] and it has that.
  static Future<void> _tell(
    Client client,
    DeviceKeys device, {
    bool onlyNew = true,
  }) async {
    if (_state == null) await refresh();
    final state = _state;
    if (state == null) return;
    final card = NearbyCard(
      id: state.id,
      key: state.key,
      since: _since,
      addr: state.addr,
    );
    final store = AppSettings.store;
    final entry =
        '${device.userId} ${device.deviceId} '
        '${card.since} ${card.id} ${card.addr}';
    final told = store.getStringList(_toldKey) ?? const [];
    if (onlyNew && told.contains(entry)) return;
    await _send(client, [device], {'kind': 'card', ...card.toJson()});
    final to = '${device.userId} ${device.deviceId} ';
    await store.setStringList(_toldKey, [
      ...?store.getStringList(_toldKey)?.where((old) => !old.startsWith(to)),
      entry,
    ]);
  }

  static Future<void> _tellFriends() async {
    final client = SCommNearby.client;
    if (client == null) return;
    for (final friend in _friends.all.where((friend) => !friend.off)) {
      final device = _device(client, friend);
      if (device == null) continue;
      try {
        await _tell(client, device);
      } catch (e, s) {
        Logs().w('[Nearby] Unable to tell a friend the address', e, s);
      }
    }
  }

  static Future<void> _onToDevice(Client client, ToDeviceEvent event) async {
    if (!isOn) return;
    await client.roomsLoading;
    await client.accountDataLoading;
    final sender = event.sender.toString();
    if (sender == client.userID || roomOf(sender) == null) return;
    final device = await _senderOf(client, event);
    if (device == null) {
      Logs().w('[Nearby] Ignoring a key from an unknown device of $sender');
      return;
    }
    switch (event.content['kind']) {
      case 'ask':
        await _tell(client, device, onlyNew: false);
      case 'card':
        final card = NearbyCard.tryParse(event.content);
        if (_state == null) await refresh();
        final ownId = _state?.id;
        if (card == null || ownId == null) return;
        if (_friends.accept(sender, device.deviceId!, card, ownId: ownId)) {
          await _friendsChanged();
        }
        await _tell(client, device);
      case 'off':
        final id = event.content.tryGet<String>('id');
        if (id != null &&
            _friends[sender]?.deviceId == device.deviceId &&
            _friends.turnedOff(sender, id)) {
          await _friendsChanged();
        }
    }
  }

  /// The device that sent [event], if the SDK can vouch for it. It also hands
  /// over what wasn't encrypted, which a homeserver could have made up.
  static Future<DeviceKeys?> _senderOf(
    Client client,
    ToDeviceEvent event,
  ) async {
    final senderKey = event.encryptedContent?.tryGet<String>('sender_key');
    if (senderKey == null) return null;
    await client.userDeviceKeysLoading;
    DeviceKeys? known() =>
        client.userDeviceKeys[event.sender]?.deviceKeys.values.firstWhereOrNull(
          (device) =>
              device.curve25519Key == senderKey && device.encryptToDevice,
        );
    final device = known();
    if (device != null) return device;
    await client.updateUserDeviceKeys(additionalUsers: {event.sender});
    return known();
  }

  static Future<void> _friendsChanged() async {
    await AppSettings.store.setString(_friendsKey, _friends.toJson());
    await _pushFriends();
    await refresh();
  }

  static Future<void> _pushFriends() =>
      _channel.invokeMethod<void>('setFriends', {
        'friends': [
          for (final friend in _friends.all)
            if (!friend.off)
              {
                'id': friend.card.id,
                'key': friend.card.key,
                'addr': friend.card.addr,
                'was': friend.was.toList(),
              },
        ],
      });

  // Notifications

  static int _notificationId(String userId) =>
      '$_roomPrefix$userId'.hashCode & 0x7fffffff;

  /// The page to open for a tapped notification, or null if it isn't one from
  /// here.
  static String? routeOf(FluffyChatPushPayload payload) {
    final roomId = payload.roomId;
    return roomId != null && roomId.startsWith(_roomPrefix)
        ? chatRoute(roomId.substring(_roomPrefix.length))
        : null;
  }

  static String chatRoute(String userId) =>
      '/rooms/nearby/${Uri.encodeComponent(userId)}';

  static Future<void> _notify(String id) async {
    final friend = _friends.byId(id);
    if (friend == null) return;
    final userId = friend.userId;
    if (openChat == userId &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      return;
    }
    if (roomOf(userId)?.pushRuleState == PushRuleState.dontNotify) return;
    try {
      final unread = (await history(
        friend,
        limit: 20,
      )).where((m) => !m.mine && !m.read && !m.system && !m.deleted);
      if (unread.isEmpty) return;
      final l10n = await sCommSystemL10n();
      final name = nameOf(userId, MatrixLocals(l10n));
      final hooks = NotificationHook.loadActive();
      final shown = [
        for (final message in unread)
          if (runNotificationHooks(
                hooks,
                (title: name, sender: name, body: message.text),
                (
                  senderId: userId,
                  room: name,
                  roomId: '$_roomPrefix$userId',
                  direct: true,
                  type: MessageTypes.Text,
                  time: message.time,
                ),
              )
              case final text?)
            (text: text, time: message.time, id: message.id),
      ];
      // The new one is hidden, even if one before it isn't.
      if (shown.lastOrNull?.id != unread.last.id) return;
      final last = shown.last.text;
      await _notifications.show(
        id: _notificationId(userId),
        title: last.title,
        body: last.body,
        payload: FluffyChatPushPayload(
          client?.clientName,
          '$_roomPrefix$userId',
          '',
        ).toString(),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            'Nearby messages',
            icon: 'notifications_icon',
            subText: 'Nearby',
            importance: Importance.high,
            priority: Priority.max,
            category: AndroidNotificationCategory.message,
            visibility: SCommSettings.lockScreenContent.value
                ? NotificationVisibility.public
                : NotificationVisibility.private,
            styleInformation: MessagingStyleInformation(
              Person(name: l10n.you),
              messages: [
                for (final (:text, :time, id: _) in shown)
                  Message(
                    text.body,
                    time,
                    Person(
                      key: userId,
                      name: text.sender.isEmpty ? text.title : text.sender,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    } catch (e, s) {
      Logs().e('[Nearby] Unable to notify', e, s);
    }
  }

  @visibleForTesting
  static Future<void> reset() async {
    await _toDevice?.cancel();
    _toDevice = null;
    _clients = const [];
    _friends = NearbyFriends();
    _state = null;
    openChat = null;
  }
}
