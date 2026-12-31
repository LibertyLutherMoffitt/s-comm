// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:fluffychat/config/setting_keys.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:universal_html/html.dart' as html;

/// Per-person call volume, remembered per Matrix user.
abstract class SCommCallVolume {
  static const _storeKey = 'top.ws42.scomm.call.volumes';

  /// Browsers can't play louder than the stream itself.
  static double get max => kIsWeb ? 1.0 : 2.0;

  /// What [_load] read last: calls ask for each person on every update.
  static String? _raw;
  static Map<String, double> _volumes = {};

  static Map<String, double> _load() {
    final raw = AppSettings.store.getString(_storeKey);
    if (raw != _raw) {
      _raw = raw;
      _volumes = _parse(raw);
    }
    return _volumes;
  }

  static Map<String, double> _parse(String? raw) {
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map<String, dynamic>).map(
        (k, v) => MapEntry(k, (v as num).toDouble()),
      );
    } catch (_) {
      return {};
    }
  }

  static double of(String userId) => _load()[userId] ?? 1.0;

  /// By track object: after rejoining, a new track can have the old ID.
  static final _applied = Expando<double>();

  static Future<void> set(
    String userId,
    double volume,
    lk.TrackPublication<lk.AudioTrack>? audio,
  ) async {
    final volumes = {..._load()};
    if (volume == 1.0) {
      volumes.remove(userId);
    } else {
      volumes[userId] = volume;
    }
    await AppSettings.store.setString(_storeKey, jsonEncode(volumes));
    final track = audio?.track;
    if (track != null) await _apply(track, volume);
  }

  /// Applies the remembered volume to a remote audio track, once per value.
  static void applyRemembered(
    String userId,
    lk.TrackPublication<lk.AudioTrack>? audio,
  ) {
    final track = audio?.track;
    if (track is! lk.RemoteAudioTrack) return;
    final volume = of(userId);
    if (_applied[track] == volume) return;
    _apply(track, volume);
  }

  /// For everyone in a call: not every tile is always built.
  static void applyAll(
    Iterable<
      ({
        String id,
        User user,
        lk.TrackPublication<lk.VideoTrack>? video,
        lk.TrackPublication<lk.AudioTrack>? audio,
        bool connected,
        bool isSpeaking,
      })
    >
    tiles,
  ) {
    for (final tile in tiles) {
      applyRemembered(tile.user.id, tile.audio);
    }
  }

  static Future<void> _apply(lk.AudioTrack track, double volume) async {
    _applied[track] = volume;
    try {
      if (kIsWeb) {
        // livekit_client plays each remote track in its own <audio>.
        final element = html.document.getElementById(
          'livekit_audio_${track.getCid()}',
        );
        if (element is html.MediaElement) {
          element.volume = volume.clamp(0.0, 1.0);
        } else {
          // Not playing yet: try again on the next update.
          _applied[track] = null;
        }
      } else {
        await rtc.Helper.setVolume(volume, track.mediaStreamTrack);
      }
    } catch (e, s) {
      _applied[track] = null;
      Logs().w('Unable to set call volume', e, s);
    }
  }
}

/// A volume slider for one person, 0 to 200 % (100 % in browsers).
Future<void> showCallVolumeDialog(
  BuildContext context,
  User user,
  lk.TrackPublication<lk.AudioTrack>? audio,
) => showDialog(
  context: context,
  builder: (context) {
    var volume = SCommCallVolume.of(user.id);
    return StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text('Volume for ${user.calcDisplayname()}'),
        // A fixed size: in a dialog, the slider would otherwise take all of
        // the window's height on desktop.
        content: SizedBox(
          width: 400,
          height: 48,
          child: Row(
            spacing: 8,
            children: [
              const Icon(Icons.volume_down_outlined),
              Expanded(
                child: Slider(
                  value: volume.clamp(0.0, SCommCallVolume.max),
                  max: SCommCallVolume.max,
                  label: '${(volume * 100).round()} %',
                  onChanged: (v) {
                    // Steps of 5 %, without a tick mark for each.
                    v = (v * 20).round() / 20;
                    setState(() => volume = v);
                    SCommCallVolume.set(user.id, v, audio);
                  },
                ),
              ),
              const Icon(Icons.volume_up_outlined),
              SizedBox(
                width: 56,
                child: Text(
                  '${(volume * 100).round()} %',
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              setState(() => volume = 1.0);
              SCommCallVolume.set(user.id, 1.0, audio);
            },
            child: const Text('Reset to 100 %'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  },
);

/// Shows one stream (camera or screen share) filling the whole window, and
/// the whole screen in browsers. Escape, F or a double tap closes it.
Future<void> showStreamFullscreen(
  BuildContext context,
  lk.VideoTrack track,
  String title,
) async {
  if (kIsWeb) {
    try {
      html.document.documentElement?.requestFullscreen();
    } catch (_) {}
  }
  await showGeneralDialog(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: title,
    barrierColor: Colors.black,
    pageBuilder: (context, _, _) => _StreamFullscreen(track, title),
  );
  if (kIsWeb) {
    try {
      if (html.document.fullscreenElement != null) {
        html.document.exitFullscreen();
      }
    } catch (_) {}
  }
}

class _StreamFullscreen extends StatefulWidget {
  final lk.VideoTrack track;
  final String title;
  const _StreamFullscreen(this.track, this.title);

  @override
  State<_StreamFullscreen> createState() => _StreamFullscreenState();
}

class _StreamFullscreenState extends State<_StreamFullscreen> {
  bool _controls = true;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF): () =>
            Navigator.of(context).pop(),
      },
      child: Focus(
        autofocus: true,
        child: GestureDetector(
          onTap: () => setState(() => _controls = !_controls),
          onDoubleTap: () => Navigator.of(context).pop(),
          child: ColoredBox(
            color: Colors.black,
            child: Stack(
              children: [
                Positioned.fill(
                  child: lk.VideoTrackRenderer(
                    widget.track,
                    fit: lk.VideoViewFit.contain,
                  ),
                ),
                if (_controls)
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: SafeArea(
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.title,
                              style: const TextStyle(
                                color: Colors.white,
                                shadows: [Shadow(blurRadius: 4)],
                              ),
                            ),
                          ),
                          IconButton(
                            color: Colors.white,
                            tooltip: 'Exit full screen (F)',
                            icon: const Icon(Icons.fullscreen_exit_outlined),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The fullscreen and volume buttons in a call tile's corner.
class SCommCallTileButtons extends StatelessWidget {
  final User user;
  final lk.TrackPublication<lk.VideoTrack>? video;
  final lk.TrackPublication<lk.AudioTrack>? audio;

  const SCommCallTileButtons({
    super.key,
    required this.user,
    required this.video,
    required this.audio,
  });

  @override
  Widget build(BuildContext context) {
    final videoTrack = video?.track;
    final remoteAudio = audio?.track is lk.RemoteAudioTrack;
    final volume = SCommCallVolume.of(user.id);
    final theme = Theme.of(context);
    final style = IconButton.styleFrom(
      backgroundColor: theme.colorScheme.surfaceBright.withAlpha(200),
      padding: const EdgeInsets.all(4),
      minimumSize: const Size.square(28),
      iconSize: 18,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        if (videoTrack != null && !videoTrack.muted)
          IconButton(
            style: style,
            tooltip: 'Full screen',
            icon: const Icon(Icons.fullscreen_outlined),
            onPressed: () => showStreamFullscreen(
              context,
              videoTrack,
              user.calcDisplayname(),
            ),
          ),
        if (remoteAudio)
          IconButton(
            style: style,
            tooltip: 'Volume: ${(volume * 100).round()} %',
            icon: Icon(
              volume == 0
                  ? Icons.volume_off_outlined
                  : volume < 1
                  ? Icons.volume_down_outlined
                  : Icons.volume_up_outlined,
            ),
            onPressed: () => showCallVolumeDialog(context, user, audio),
          ),
      ],
    );
  }
}
