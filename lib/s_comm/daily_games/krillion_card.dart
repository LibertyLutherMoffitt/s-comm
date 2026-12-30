// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/s_comm/daily_games/krillion_result.dart';
import 'package:fluffychat/utils/url_launcher.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

String _metres(int metres) =>
    '${NumberFormat.decimalPattern('en_US').format(metres)} m';

/// Krillion results as a dive: how deep everyone in the chat got, side by
/// side, with their scores and emoji under it.
class KrillionCard extends StatelessWidget {
  final KrillionResult result;
  final List<(Event, KrillionResult)> all;

  const KrillionCard({super.key, required this.result, required this.all});

  /// The card for [event], if it's a Krillion result.
  static Widget? cardFor(Event event, Timeline timeline) {
    final all = KrillionResult.inChat(event, timeline);
    if (all == null) return null;
    return KrillionCard(result: KrillionResult.of(event)!, all: all);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppConfig.borderRadius / 2),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(
                '🦐 Krillion #${result.game}',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.onSurface,
                ),
              ),
              if (result.note.isNotEmpty)
                Text(
                  result.note,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                  ),
                ),
              _Ocean(all),
              for (final (i, (event, result)) in all.indexed)
                _Diver(
                  // Equal scores share a place.
                  place: all.length == 1
                      ? null
                      : 1 + all.indexWhere((o) => o.$2.points == result.points),
                  key: ValueKey(i),
                  name: event.senderFromMemoryOrFallback.calcDisplayname(),
                  result: result,
                ),
              TextButton(
                onPressed: () =>
                    UrlLauncher(context, 'https://krillion.io').launchUrl(),
                child: const Text('Open Krillion'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sea from its surface down to a perfect score, with everyone's picture
/// as deep as they got.
class _Ocean extends StatelessWidget {
  final List<(Event, KrillionResult)> all;

  const _Ocean(this.all);

  static const _height = 168.0;
  static const _inset = 8.0;
  static const _avatar = 26.0;

  /// More don't fit side by side. The list has everybody.
  static const _maxDivers = 7;

  // The same in light and dark: it's a picture of the sea.
  static const _surface = Color(0xFF1F6FA8);
  static const _bottom = Color(0xFF04101F);
  static const _ink = Color(0xFFFFFFFF);

  @override
  Widget build(BuildContext context) {
    const range = _height - 2 * _inset - _avatar;
    double top(double dive) => _inset + dive * range;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: _height,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_surface, _bottom],
          ),
        ),
        child: Stack(
          children: [
            for (final dive in const [0.0, 0.5, 1.0]) ...[
              Positioned(
                left: 56,
                right: 0,
                top: top(dive) + _avatar / 2,
                child: Container(height: 1, color: _ink.withAlpha(48)),
              ),
              Positioned(
                left: 8,
                top: top(dive),
                height: _avatar,
                child: Center(
                  child: Text(
                    _metres((dive * KrillionResult.maxMetres).round()),
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(color: _ink, fontSize: 11),
                  ),
                ),
              ),
            ],
            Positioned(
              left: 60,
              right: 4,
              top: 0,
              bottom: 0,
              child: Row(
                children: [
                  for (final (event, result) in all.take(_maxDivers))
                    Expanded(child: _diver(event, result, top)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _diver(
    Event event,
    KrillionResult result,
    double Function(double dive) topOf,
  ) {
    double depth(int points) => topOf(points / KrillionResult.maxPoints);
    final top = depth(result.points);
    final sender = event.senderFromMemoryOrFallback;
    final name = sender.calcDisplayname();
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Positioned(
          top: _inset + _avatar / 2,
          height: top - _inset,
          child: Container(width: 2, color: _ink.withAlpha(140)),
        ),
        // Where each question took them.
        for (final stop in result.stops)
          Positioned(
            top: depth(stop) + _avatar / 2 - 3,
            child: Container(
              width: 6,
              height: 6,
              decoration: const BoxDecoration(
                color: _ink,
                shape: BoxShape.circle,
              ),
            ),
          ),
        Positioned(
          top: top,
          child: Tooltip(
            message: '$name: ${_metres(result.metres)}',
            child: Avatar(
              mxContent: sender.avatarUrl,
              name: name,
              size: _avatar,
              client: event.room.client,
            ),
          ),
        ),
      ],
    );
  }
}

class _Diver extends StatelessWidget {
  final int? place;
  final String name;
  final KrillionResult result;

  const _Diver({
    super.key,
    required this.place,
    required this.name,
    required this.result,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final quiet = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        if (place != null) Text('$place.', style: quiet),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurface,
                ),
              ),
              if (result.emojis.isNotEmpty)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    for (final emoji in result.emojis)
                      Flexible(
                        child: Column(
                          children: [
                            Text(emoji, style: theme.textTheme.bodyMedium),
                            // What the answer was worth.
                            if (KrillionResult.worth[emoji] case final points?)
                              Text(
                                '$points',
                                maxLines: 1,
                                softWrap: false,
                                style: quiet?.copyWith(fontSize: 10),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 2,
          children: [
            Text(
              '${result.points}',
              style: theme.textTheme.titleSmall?.copyWith(
                color: colors.onSurface,
              ),
            ),
            Text(_metres(result.metres), style: quiet),
          ],
        ),
      ],
    );
  }
}
