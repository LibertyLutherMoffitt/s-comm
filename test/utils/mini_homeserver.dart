// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Just enough of a Matrix homeserver, in memory, for a few clients to share
/// rooms and exchange end-to-end encrypted messages in tests.
class MiniHomeserver {
  final _userOfToken = <String, (String, String)>{};
  final _deviceKeys = <String, Map<String, Object?>>{};

  /// How far the server's clock is ahead.
  Duration clockOffset = Duration.zero;
  final _profiles = <String, Map<String, Object?>>{};
  final _oneTimeKeys = <String, Map<String, Object?>>{};
  final _toDevice = <String, List<Map<String, Object?>>>{};
  final _filters = <String, Object?>{};

  /// Every event, in order. `room` is ours, the rest is what clients get.
  final events = <Map<String, Object?>>[];

  /// To-device messages as the server sees them.
  final toDeviceLog = <Map<String, Object?>>[];

  /// While true, sending messages fails.
  bool offline = false;

  http.Client client() => MockClient(_handle);

  String _membership(String room, String user) =>
      ((_state(room)[('m.room.member', user)]?['content']
              as Map?)?['membership']
          as String?) ??
      'leave';

  Map<(String, String), Map<String, Object?>> _state(
    String room, [
    int? until,
  ]) => {
    for (final e in events.take(until ?? events.length))
      if (e['room'] == room && e['state_key'] != null)
        (e['type'] as String, e['state_key'] as String): e,
  };

  /// Puts an event in the room, as if another client had sent it.
  String add(
    String room,
    String sender,
    String type,
    Map<String, Object?> content, {
    String? stateKey,
    String? txid,
  }) {
    final id = '\$${events.length}';
    events.add({
      'room': room,
      'event_id': id,
      'type': type,
      'sender': sender,
      'content': content,
      'state_key': ?stateKey,
      'origin_server_ts': DateTime.now()
          .add(clockOffset)
          .millisecondsSinceEpoch,
      'txid': ?txid,
    });
    return id;
  }

  /// Gives a device a to-device message that nobody encrypted.
  void forgeToDevice(
    String user,
    String device,
    String sender,
    String type,
    Map<String, Object?> content,
  ) => (_toDevice['$user|$device'] ??= []).add({
    'sender': sender,
    'type': type,
    'content': content,
  });

  /// Uploaded files, by the ID in their address.
  final media = <String, Uint8List>{};

  /// What rooms' account data was set to: user, room, type, content.
  final roomAccountData = <(String, String, String), Map<String, Object?>>{};

  Future<http.Response> _handle(http.Request request) async {
    switch (request.url.pathSegments) {
      case ['_matrix', 'media', _, 'upload']:
        final id = 'media${media.length}';
        media[id] = request.bodyBytes;
        return http.Response(
          jsonEncode({'content_uri': 'mxc://localhost/$id'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      case [..., 'media', 'download' || 'thumbnail', _, final id]
          when media.containsKey(id):
        return http.Response.bytes(media[id]!, 200);
    }
    final (status, body) = _respond(request);
    return http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
      request: request,
    );
  }

  (int, Object) _respond(http.Request request) {
    final path = request.url.pathSegments;
    if (path.length < 4 || path[1] != 'client') {
      return path.lastOrNull == 'versions'
          ? (
              200,
              {
                'versions': ['v1.1', 'v1.11'],
              },
            )
          : (404, {'errcode': 'M_NOT_FOUND', 'error': 'Not here'});
    }
    final body = request.body.isEmpty
        ? <String, Object?>{}
        : (jsonDecode(request.body) as Map).cast<String, Object?>();
    final call = path.sublist(3);
    if (call case ['login']) {
      return (
        200,
        {
          'flows': [
            {'type': 'm.login.password'},
          ],
        },
      );
    }
    if (call case ['register']) {
      final user = '@${body['username']}:localhost';
      final n = _userOfToken.length;
      _userOfToken['token$n'] = (user, 'DEVICE$n');
      return (
        200,
        {'user_id': user, 'access_token': 'token$n', 'device_id': 'DEVICE$n'},
      );
    }
    final token = request.headers.entries
        .firstWhere((h) => h.key.toLowerCase() == 'authorization')
        .value
        .replaceFirst('Bearer ', '');
    final (user, device) = _userOfToken[token]!;
    final me = '$user|$device';

    switch (call) {
      case ['user', _, 'filter']:
        final id = 'f${_filters.length}';
        _filters[id] = body;
        return (200, {'filter_id': id});
      case ['sync']:
        final since = int.parse(request.url.queryParameters['since'] ?? '0');
        return (200, _sync(user, device, since));
      case ['keys', 'upload']:
        final keys = body['device_keys'] as Map?;
        if (keys != null) _deviceKeys[me] = keys.cast<String, Object?>();
        (_oneTimeKeys[me] ??= {}).addAll(
          (body['one_time_keys'] as Map?)?.cast<String, Object?>() ?? {},
        );
        return (
          200,
          {
            'one_time_key_counts': {
              'signed_curve25519': _oneTimeKeys[me]!.length,
            },
          },
        );
      case ['keys', 'query']:
        return (
          200,
          {
            'failures': <String, Object?>{},
            'device_keys': {
              for (final u in (body['device_keys']! as Map).keys)
                u: {
                  for (final e in _deviceKeys.entries)
                    if (e.key.startsWith('$u|')) e.key.split('|')[1]: e.value,
                },
            },
          },
        );
      case ['keys', 'claim']:
        final wanted = body['one_time_keys']! as Map;
        return (
          200,
          {
            'failures': <String, Object?>{},
            'one_time_keys': {
              for (final u in wanted.keys)
                u: {
                  for (final d in (wanted[u] as Map).keys)
                    d: () {
                      final keys = _oneTimeKeys['$u|$d']!;
                      final id = keys.keys.first;
                      return {id: keys.remove(id)};
                    }(),
                },
            },
          },
        );
      case ['sendToDevice', final type, _]:
        final messages = body['messages']! as Map;
        for (final u in messages.keys) {
          for (final d in (messages[u] as Map).keys) {
            final message = {
              'sender': user,
              'type': type,
              'content': (messages[u] as Map)[d],
            };
            toDeviceLog.add({...message, 'to': '$u|$d'});
            (_toDevice['$u|$d'] ??= []).add(message);
          }
        }
        return (200, <String, Object?>{});
      case ['media', 'config']:
        return (200, {'m.upload.size': 1000000});
      case ['createRoom']:
        final room = '!room${events.length}:localhost';
        add(room, user, 'm.room.create', {
          'room_version': '10',
          'creator': user,
        }, stateKey: '');
        add(room, user, 'm.room.member', {
          'membership': 'join',
          'displayname': user.split(':').first.substring(1),
        }, stateKey: user);
        add(room, user, 'm.room.power_levels', {
          'users': {user: 100},
        }, stateKey: '');
        for (final s in (body['initial_state'] as List?) ?? const []) {
          final state = s as Map;
          add(
            room,
            user,
            state['type'] as String,
            (state['content'] as Map).cast(),
            stateKey: state['state_key'] as String? ?? '',
          );
        }
        for (final u in (body['invite'] as List?) ?? const []) {
          add(room, user, 'm.room.member', {
            'membership': 'invite',
          }, stateKey: u as String);
        }
        return (200, {'room_id': room});
      case ['rooms', final room, 'invite']:
        add(room, user, 'm.room.member', {
          'membership': 'invite',
        }, stateKey: body['user_id']! as String);
        return (200, <String, Object?>{});
      case ['join', final room] || ['rooms', final room, 'join']:
        add(room, user, 'm.room.member', {
          'membership': 'join',
          'displayname': user.split(':').first.substring(1),
        }, stateKey: user);
        return (200, {'room_id': room});
      case ['rooms', final room, 'members']:
        return (
          200,
          {
            'chunk': [
              for (final e in _state(room).values)
                if (e['type'] == 'm.room.member') _public(e, me),
            ],
          },
        );
      case ['profile', final user, final field] when request.method == 'PUT':
        (_profiles[user] ??= {})[field] = body[field];
        return (200, <String, Object?>{});
      case ['profile', final user]:
        return (200, _profiles[user] ?? <String, Object?>{});
      case ['rooms', final room, 'relations', final parent, final relType]:
        final query = request.url.queryParameters;
        final related = [
          for (final e in events.reversed)
            if ((e['content']! as Map)['m.relates_to'] case {
              'rel_type': final Object type,
              'event_id': final Object id,
            } when e['room'] == room && type == relType && id == parent)
              _public(e, me),
        ];
        final from = int.parse(query['from'] ?? '0');
        final to = from + int.parse(query['limit'] ?? '50');
        return (
          200,
          {
            'chunk': related.skip(from).take(to - from).toList(),
            if (to < related.length) 'next_batch': '$to',
          },
        );
      case ['rooms', _, 'messages']:
        return (200, {'chunk': <Object?>[], 'start': 'start'});
      case ['user', final user, 'rooms', final room, 'account_data', final type]
          when request.method == 'PUT':
        roomAccountData[(user, room, type)] = body;
        return (200, <String, Object?>{});
      case ['rooms', _, 'read_markers'] ||
              ['rooms', _, 'receipt', ...] ||
              ['rooms', _, 'typing', _] ||
              ['user', _, 'account_data', _]
          when request.method != 'GET':
        return (200, <String, Object?>{});
      case ['rooms', final room, 'send', final type, final txid]:
        if (offline) {
          return (403, {'errcode': 'M_FORBIDDEN', 'error': 'Not now'});
        }
        return (
          200,
          {'event_id': add(room, user, type, body, txid: '$me|$txid')},
        );
    }
    return (404, {'errcode': 'M_NOT_FOUND', 'error': call.join('/')});
  }

  Map<String, Object?> _public(Map<String, Object?> event, String me) {
    final txid = event['txid'] as String?;
    return {
      ...event,
      if (txid != null && txid.startsWith('$me|'))
        'unsigned': {'transaction_id': txid.substring(me.length + 1)},
    }..removeWhere((k, _) => k == 'room' || k == 'txid');
  }

  Map<String, Object?> _sync(String user, String device, int since) {
    final me = '$user|$device';
    final join = <String, Object?>{};
    final invite = <String, Object?>{};
    final rooms = events.map((e) => e['room']! as String).toSet();
    for (final room in rooms) {
      final fresh = [
        for (final (i, e) in events.indexed)
          if (i >= since && e['room'] == room) _public(e, me),
      ];
      switch (_membership(room, user)) {
        case 'join':
          final joinedNow = fresh.any(
            (e) => e['type'] == 'm.room.member' && e['state_key'] == user,
          );
          if (fresh.isEmpty) continue;
          join[room] = {
            'state': {
              'events': [
                if (joinedNow)
                  for (final e in _state(room, since).values) _public(e, me),
              ],
            },
            'timeline': {'events': fresh, 'limited': false, 'prev_batch': 'x'},
          };
        case 'invite':
          if (fresh.isEmpty) continue;
          invite[room] = {
            'invite_state': {
              'events': [for (final e in _state(room).values) _public(e, me)],
            },
          };
      }
    }
    return {
      'next_batch': '${events.length}',
      'rooms': {'join': join, 'invite': invite},
      'to_device': {'events': _toDevice.remove(me) ?? const <Object?>[]},
      'device_one_time_keys_count': {
        'signed_curve25519': _oneTimeKeys[me]?.length ?? 0,
      },
    };
  }
}
