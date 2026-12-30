// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

/// How good a screen share looks: 1080p at 60 fps, with the bitrate from
/// [SCommSettings.screenShareMbps], and two lighter copies for viewers with
/// a small tile or a slow connection.
abstract class SCommScreenShareQuality {
  static const minMbps = 4;
  static const maxMbps = 20;

  static int get mbps =>
      SCommSettings.screenShareMbps.value.clamp(minMbps, maxMbps);

  static lk.VideoParameters get full => lk.VideoParameters(
    dimensions: lk.VideoDimensionsPresets.h1080_169,
    encoding: lk.VideoEncoding(
      maxBitrate: mbps * 1000 * 1000,
      maxFramerate: 60,
    ),
  );

  /// 540p at 15 fps, and 1080p at 30 fps with 60 % of the bitrate.
  static List<lk.VideoParameters> get fallbacks => [
    const lk.VideoParameters(
      dimensions: lk.VideoDimensionsPresets.h540_169,
      encoding: lk.VideoEncoding(maxBitrate: 625 * 1000, maxFramerate: 15),
    ),
    lk.VideoParameters(
      dimensions: lk.VideoDimensionsPresets.h1080_169,
      encoding: lk.VideoEncoding(
        maxBitrate: mbps * 600 * 1000,
        maxFramerate: 30,
      ),
    ),
  ];
}

/// The screen share quality, in Settings > s-comm > Calls.
class SCommScreenShareQualityTile extends StatefulWidget {
  const SCommScreenShareQualityTile({super.key});

  @override
  State<SCommScreenShareQualityTile> createState() =>
      _SCommScreenShareQualityTileState();
}

class _SCommScreenShareQualityTileState
    extends State<SCommScreenShareQualityTile> {
  late int _mbps = SCommScreenShareQuality.mbps;

  @override
  Widget build(BuildContext context) {
    // What you send: the full copy and the two lighter ones.
    final total = (_mbps * 1.6 + 0.6).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          title: const Text('Screen share quality'),
          subtitle: Text(
            'Up to $_mbps Mbps at 1080p and 60 fps. More looks sharper in '
            'fast scenes like shows and games. You send about $total Mbps in '
            'all, and each viewer needs $_mbps Mbps to see the full quality. '
            'Applies from your next call.',
          ),
        ),
        Slider(
          value: _mbps.toDouble(),
          min: SCommScreenShareQuality.minMbps.toDouble(),
          max: SCommScreenShareQuality.maxMbps.toDouble(),
          divisions:
              SCommScreenShareQuality.maxMbps - SCommScreenShareQuality.minMbps,
          label: '$_mbps Mbps',
          onChanged: (value) => setState(() => _mbps = value.round()),
          onChangeEnd: (value) =>
              SCommSettings.screenShareMbps.setItem(value.round()),
        ),
      ],
    );
  }
}
