// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/wallpaper.dart';
import 'package:fluffychat/utils/adaptive_bottom_sheet.dart';
import 'package:fluffychat/utils/file_selector.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// "Wallpaper" in a chat's menu.
Future<void> showSCommWallpaperSheet(BuildContext context, Room room) async {
  final available = await SCommWallpaper.isAvailable(room.client);
  if (!context.mounted) return;
  await showAdaptiveBottomSheet<void>(
    context: context,
    builder: (_) => SCommWallpaperSheet(room, available: available),
  );
}

class SCommWallpaperSheet extends StatefulWidget {
  final Room room;

  /// Whether this device has what it takes to encrypt the picture.
  final bool available;

  const SCommWallpaperSheet(this.room, {required this.available, super.key});

  /// Tests have no file picker.
  @visibleForTesting
  static Future<Uint8List?> Function(BuildContext context) pick = _pick;

  static Future<Uint8List?> _pick(BuildContext context) async {
    final files = await selectFiles(context, type: FileType.image);
    return files.firstOrNull?.readAsBytes();
  }

  @override
  State<SCommWallpaperSheet> createState() => _SCommWallpaperSheetState();
}

class _SCommWallpaperSheetState extends State<SCommWallpaperSheet> {
  late final SCommWallpaper? _current = SCommWallpaper.of(widget.room);
  late double _opacity = _current?.opacity ?? SCommWallpaper.defaultOpacity;
  late double _blur = _current?.blur ?? 0;

  /// Chosen, but not saved yet.
  Uint8List? _chosen;
  Uint8List? _shown;

  @override
  void initState() {
    super.initState();
    if (widget.available) _load();
  }

  Future<void> _load() async {
    try {
      final picture = await _current?.load(widget.room.client);
      if (mounted) setState(() => _shown = picture);
    } catch (e, s) {
      Logs().w('Unable to show the wallpaper of a chat', e, s);
    }
  }

  Future<void> _choose() async {
    final picture = await SCommWallpaperSheet.pick(context);
    if (picture == null || !mounted) return;
    setState(() => _chosen = picture);
  }

  Future<void> _run(Future<void> Function() action) async {
    final result = await showFutureLoadingDialog(
      context: context,
      future: action,
    );
    if (result.isValue && mounted) Navigator.of(context).pop();
  }

  Future<void> _save() => _run(() async {
    final chosen = _chosen;
    chosen == null
        ? await _current?.adjust(widget.room, opacity: _opacity, blur: _blur)
        : await SCommWallpaper.set(
            widget.room,
            chosen,
            opacity: _opacity,
            blur: _blur,
          );
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final picture = _chosen ?? _shown;
    final canSave = _chosen != null || _current != null;
    return Scaffold(
      appBar: AppBar(
        leading: CloseButton(onPressed: Navigator.of(context).pop),
        title: const Text('Wallpaper for this chat'),
      ),
      body: !widget.available
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'A wallpaper is encrypted with the key of your chat backup, so '
                'that only you can see it. This device doesn\'t have that key '
                'yet. Set up the chat backup in Settings > Security, or verify '
                'this device, and try again.',
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppConfig.borderRadius),
                  child: ColoredBox(
                    color: theme.colorScheme.surface,
                    child: SizedBox(
                      height: 200,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (picture != null)
                            SCommWallpaperPicture(
                              picture,
                              opacity: _opacity,
                              blur: _blur,
                              width: double.infinity,
                              height: 200,
                            ),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              spacing: 12,
                              children: [
                                _Bubble(
                                  'Look at this!',
                                  alignment: Alignment.centerLeft,
                                  color: theme.colorScheme.surfaceContainerHigh,
                                  textColor: theme.colorScheme.onSurface,
                                ),
                                _Bubble(
                                  'Only you see this wallpaper',
                                  alignment: Alignment.centerRight,
                                  color: theme.bubbleColor,
                                  textColor: theme.onBubbleColor,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _choose,
                        icon: const Icon(Icons.image_outlined),
                        label: const Text('Choose a picture'),
                      ),
                    ),
                    if (_current != null)
                      IconButton(
                        tooltip: 'Remove this wallpaper',
                        color: theme.colorScheme.error,
                        icon: const Icon(Icons.delete_outlined),
                        onPressed: () =>
                            _run(() => SCommWallpaper.remove(widget.room)),
                      ),
                  ],
                ),
                if (canSave) ...[
                  const SizedBox(height: 16),
                  Text(l10n.opacity),
                  Slider(
                    min: 0.1,
                    divisions: 9,
                    value: _opacity.clamp(0.1, 1),
                    onChanged: (v) => setState(() => _opacity = v),
                  ),
                  Text(l10n.blur),
                  Slider(
                    max: 10,
                    divisions: 10,
                    value: _blur,
                    onChanged: (v) => setState(() => _blur = v),
                  ),
                ],
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: canSave ? _save : null,
                  child: Text(l10n.save),
                ),
              ],
            ),
    );
  }
}

class _Bubble extends StatelessWidget {
  final String text;
  final Alignment alignment;
  final Color color;
  final Color textColor;

  const _Bubble(
    this.text, {
    required this.alignment,
    required this.color,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) => Align(
    alignment: alignment,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppConfig.borderRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Text(text, style: TextStyle(color: textColor)),
      ),
    ),
  );
}
