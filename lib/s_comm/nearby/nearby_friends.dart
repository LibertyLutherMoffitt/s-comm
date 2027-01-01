// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

/// How to reach somebody over Bluetooth, as they said through Matrix: who they
/// are in Muninn, and their key.
class NearbyCard {
  final String id;

  /// Base64 of their public key.
  final String key;

  /// Their phone's Bluetooth address, once it knows that itself.
  final String? addr;

  /// When they turned Nearby on, in milliseconds.
  final int since;

  const NearbyCard({
    required this.id,
    required this.key,
    required this.since,
    this.addr,
  });

  // A Muninn ID looks like a Bluetooth address too.
  static final _address = RegExp(r'^[0-9A-F]{2}(:[0-9A-F]{2}){5}$');

  /// Null if somebody sent something else.
  static NearbyCard? tryParse(Map<Object?, Object?> json) {
    if (json case {
      'id': final String id,
      'key': final String key,
      'since': final int since,
    } when _address.hasMatch(id)) {
      try {
        if (base64Decode(key).length != 32) return null;
      } on FormatException {
        return null;
      }
      return NearbyCard(
        id: id,
        key: key,
        since: since,
        addr: switch (json['addr']) {
          final String addr when _address.hasMatch(addr) => addr,
          _ => null,
        },
      );
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'key': key,
    'since': since,
    'addr': ?addr,
  };
}

/// A friend who has Nearby on, or had.
class NearbyFriend {
  final String userId;

  /// The Matrix device that sent the [card].
  final String deviceId;
  final NearbyCard card;

  /// Who they were before, on another phone or before starting anew.
  final Set<String> was;

  /// They turned Nearby off.
  final bool off;

  const NearbyFriend({
    required this.userId,
    required this.deviceId,
    required this.card,
    this.was = const {},
    this.off = false,
  });

  Map<String, Object?> toJson() => {
    'device': deviceId,
    'card': card.toJson(),
    if (was.isNotEmpty) 'was': was.toList(),
    if (off) 'off': true,
  };
}

/// The friends on this device, by their Matrix ID.
class NearbyFriends {
  final Map<String, NearbyFriend> _friends;

  NearbyFriends([Map<String, NearbyFriend>? friends])
    : _friends = friends ?? {};

  factory NearbyFriends.fromJson(String stored) {
    final friends = <String, NearbyFriend>{};
    for (final MapEntry(key: userId, :value)
        in (jsonDecode(stored) as Map<String, Object?>).entries) {
      if (value case {
        'device': final String deviceId,
        'card': final Map<String, Object?> json,
      }) {
        final card = NearbyCard.tryParse(json);
        if (card == null) continue;
        friends[userId] = NearbyFriend(
          userId: userId,
          deviceId: deviceId,
          card: card,
          was: {...?(value['was'] as List?)?.cast<String>()},
          off: value['off'] == true,
        );
      }
    }
    return NearbyFriends(friends);
  }

  String toJson() => jsonEncode({
    for (final friend in _friends.values) friend.userId: friend.toJson(),
  });

  Iterable<NearbyFriend> get all => _friends.values;

  NearbyFriend? operator [](String userId) => _friends[userId];

  NearbyFriend? byId(String id) =>
      _friends.values.where((friend) => friend.card.id == id).firstOrNull;

  /// Takes the [card] that a device of [userId] sent through Matrix. Returns
  /// whether that changed anything.
  bool accept(
    String userId,
    String deviceId,
    NearbyCard card, {
    required String ownId,
  }) {
    // Nobody can give out a new key for somebody else.
    if (card.id == ownId) return false;
    if (_friends.values.any(
      (friend) =>
          friend.userId != userId &&
          (friend.card.id == card.id || friend.was.contains(card.id)),
    )) {
      return false;
    }
    final known = _friends[userId];
    // One phone each: the one where they turned it on last.
    if (known != null && card.since < known.card.since) return false;
    if (known != null &&
        !known.off &&
        known.deviceId == deviceId &&
        known.card.id == card.id &&
        known.card.key == card.key &&
        known.card.since == card.since &&
        (card.addr == null || known.card.addr == card.addr)) {
      return false;
    }
    _friends[userId] = NearbyFriend(
      userId: userId,
      deviceId: deviceId,
      card: card,
      was: {...?known?.was, ?known?.card.id}..remove(card.id),
    );
    return true;
  }

  /// [userId] turned Nearby off on the phone that was [id].
  bool turnedOff(String userId, String id) {
    final known = _friends[userId];
    if (known == null || known.off || known.card.id != id) return false;
    _friends[userId] = NearbyFriend(
      userId: userId,
      deviceId: known.deviceId,
      card: known.card,
      was: known.was,
      off: true,
    );
    return true;
  }
}
