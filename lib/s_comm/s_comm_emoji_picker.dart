// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/s_comm/custom_emoji.dart';
import 'package:fluffychat/s_comm/emoji_set.dart';
import 'package:fluffychat/s_comm/emoji_shortcodes.dart';
import 'package:fluffychat/s_comm/quick_reactions.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/s_comm/text_size.dart';
import 'package:fluffychat/widgets/matrix.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// FluffyChat's emoji picker with a search field, a row of quick reactions
/// and a row of recently used emojis on top. Right-click or long-press an
/// emoji in those rows or in the search results to add it to or remove it
/// from the quick reactions, which the right-click menu and Alt+1…9 use.
/// There are at most [SCommQuickReactions.max], sorted by dragging them in
/// their row.
///
/// Given a [room], it also has a row of the custom emojis that the room can
/// use, which a search finds too. Picking one gives its `mxc:` address as
/// the emoji ([SCommCustomEmoji]).
class SCommEmojiPicker extends StatefulWidget {
  final void Function(Category? category, Emoji emoji) onEmojiSelected;
  final VoidCallback? onBackspacePressed;
  final Config config;
  final bool autofocusSearch;
  final Room? room;

  const SCommEmojiPicker({
    super.key,
    required this.onEmojiSelected,
    this.onBackspacePressed,
    this.config = const Config(),
    this.autofocusSearch = false,
    this.room,
  });

  /// Remembers [emoji] as most recently used.
  static Future<void> rememberRecent(String emoji) async {
    final recent = [
      emoji,
      ...SCommSettings.recentEmojis.value.where((e) => e != emoji),
    ].take(24).toList();
    await SCommSettings.recentEmojis.setItem(recent);
  }

  @override
  State<SCommEmojiPicker> createState() => _SCommEmojiPickerState();
}

class _SCommEmojiPickerState extends State<SCommEmojiPicker> {
  final TextEditingController _search = TextEditingController();
  List<Emoji>? _results;
  Timer? _debounce;
  bool _submitting = false;

  /// The picker's setup for how many columns fit, made once for each.
  final _configs = <int, Config>{};

  /// About how wide an emoji's cell is, at most, before there are more
  /// columns.
  static const _cellWidth = 48.0;

  Config _configFor(double width) {
    final columns = width.isFinite ? (width / _cellWidth).floor() : 0;
    return _configs[columns] ??= sCommPickerConfig(
      widget.config,
      columns: columns,
    );
  }

  @override
  void didUpdateWidget(SCommEmojiPicker old) {
    super.didUpdateWidget(old);
    if (old.config != widget.config) _configs.clear();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), () async {
      if (query.trim().isEmpty) {
        if (mounted) setState(() => _results = null);
        return;
      }
      final ranked = await _find(query);
      if (mounted && _search.text == query) {
        setState(() => _results = ranked);
      }
    });
  }

  /// Takes the first match for what's in the field now: the results shown may
  /// still be those of a shorter search.
  Future<void> _submit() async {
    _debounce?.cancel();
    final query = _search.text;
    if (query.trim().isEmpty || _submitting) return;
    _submitting = true;
    final results = await _find(query);
    _submitting = false;
    if (!mounted) return;
    setState(() => _results = results);
    final first = results.firstOrNull;
    if (first != null) _select(null, first);
  }

  /// The emojis for [query], best matches first.
  Future<List<Emoji>> _find(String query) async {
    final emojiSet = sCommEmojiSet(widget.config.locale);
    final results = await EmojiPickerUtils().searchEmoji(
      query,
      emojiSet,
      checkPlatformCompatibility: widget.config.checkPlatformCompatibility,
    );
    // The package only matches keyword prefixes, so "melon" would miss
    // the watermelon. Add keywords that contain the words after those.
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    final seen = results.map((e) => e.emoji).toSet();
    for (final category in emojiSet) {
      if (category.category == Category.RECENT) continue;
      for (final emoji in category.emoji) {
        if (seen.contains(emoji.emoji)) continue;
        final keywords = emoji.keywords.map((k) => k.toLowerCase());
        if (words.every((w) => keywords.any((k) => k.contains(w)))) {
          seen.add(emoji.emoji);
          results.add(emoji);
        }
      }
    }
    // Best matches first: the emoji the shortcode names (":heart:" is ❤️),
    // then those with a keyword equal to the search.
    final exact = query.trim().toLowerCase();
    final named = SCommShortcodes.emojiFor(exact.replaceAll(' ', '_'));
    int rank(Emoji e) => e.emoji == named
        ? 0
        : e.keywords.any((k) => k.trim().toLowerCase() == exact)
        ? 1
        : 2;
    return [
      // Custom emojis first: a search by name is mostly for those.
      ...SCommCustomEmoji.search(widget.room, query),
      for (var r = 0; r < 3; r++) ...results.where((e) => rank(e) == r),
    ];
  }

  void _select(Category? category, Emoji emoji) {
    SCommEmojiPicker.rememberRecent(emoji.emoji);
    widget.onEmojiSelected(category, emoji);
    setState(() {});
  }

  /// The quick reactions as last changed here, until the account data
  /// change comes back from the server.
  List<String>? _quick;

  List<String> get _quickReactions =>
      _quick ?? Matrix.of(context).client.quickReactions;

  Future<void> _toggleFavorite(String emoji) async {
    final quick = _quickReactions;
    final isQuick = quick.contains(emoji);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (!isQuick && quick.length >= SCommQuickReactions.max) {
      messenger?.showSnackBar(
        const SnackBar(
          content: Text(
            'You have ${SCommQuickReactions.max} quick reactions. Remove one '
            'first (right-click or long-press it).',
          ),
        ),
      );
      return;
    }
    final updated = isQuick
        ? quick.where((e) => e != emoji).toList()
        : [...quick, emoji];
    if (!await _saveQuick(updated)) return;
    final name = SCommCustomEmoji.isCustom(emoji)
        ? SCommCustomEmoji.nameOf(emoji, widget.room) ?? 'The custom emoji'
        : emoji;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          isQuick
              ? '$name removed from quick reactions'
              : '$name added to quick reactions',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// Moves the quick reaction at [from] to [to], as a drag in their row does.
  Future<void> _reorderQuick(int from, int to) async {
    final updated = [..._quickReactions];
    if (from < 0 || from >= updated.length) return;
    final emoji = updated.removeAt(from);
    updated.insert(to.clamp(0, updated.length), emoji);
    await _saveQuick(updated);
  }

  /// Shows [updated] at once and saves it, or puts back the old list and
  /// says so if that fails.
  Future<bool> _saveQuick(List<String> updated) async {
    final quick = _quickReactions;
    setState(() => _quick = updated);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await Matrix.of(context).client.setQuickReactions(updated);
      return true;
    } catch (e) {
      if (mounted) setState(() => _quick = quick);
      messenger?.showSnackBar(
        SnackBar(content: Text('Could not save quick reactions: $e')),
      );
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final favorites = _quickReactions;
    final custom = SCommCustomEmoji.of(widget.room);
    // Custom ones only where they can be used: one from another room's
    // packs couldn't be typed here.
    final recent = [
      for (final emoji in SCommSettings.recentEmojis.value)
        if (!SCommCustomEmoji.isCustom(emoji) ||
            custom.any((c) => c.mxc == emoji))
          emoji,
    ];
    final client = widget.room?.client;
    final results = _results;
    // On a phone held sideways these rows would leave no room for the emojis.
    final short = MediaQuery.sizeOf(context).height < 480;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () {
                if (_search.text.isNotEmpty) {
                  _search.clear();
                  _onSearchChanged('');
                } else {
                  Navigator.of(context).maybePop();
                }
              },
            },
            child: TextField(
              controller: _search,
              autofocus: widget.autofocusSearch,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search_outlined),
                hintText: 'Search emojis',
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _search.clear();
                          _onSearchChanged('');
                        },
                      ),
              ),
            ),
          ),
        ),
        if (results != null)
          Expanded(
            child: results.isEmpty
                ? const Center(child: Text('No emojis found'))
                : GridView.extent(
                    maxCrossAxisExtent: 44,
                    padding: const EdgeInsets.all(8),
                    children: [
                      for (final e in results)
                        _EmojiButton(
                          emoji: e.emoji,
                          name: e.name,
                          client: client,
                          onSelect: (emoji) => _select(null, emoji),
                          onToggleFavorite: _toggleFavorite,
                        ),
                    ],
                  ),
          )
        else ...[
          if (!short)
            _EmojiRow(
              label:
                  'Quick reactions, up to ${SCommQuickReactions.max} '
                  '(drag to sort, right-click or long-press to remove)',
              hint:
                  'Right-click or long-press an emoji in Recently used or '
                  'in a search to make it a quick reaction',
              icon: Icons.bolt,
              emojis: favorites,
              room: widget.room,
              onSelect: (emoji) => _select(null, emoji),
              onToggleFavorite: _toggleFavorite,
              onReorder: _reorderQuick,
            ),
          if (recent.isNotEmpty && !short)
            _EmojiRow(
              label: 'Recently used',
              icon: Icons.history,
              emojis: recent,
              room: widget.room,
              onSelect: (emoji) => _select(null, emoji),
              onToggleFavorite: _toggleFavorite,
            ),
          if (custom.isNotEmpty && !short)
            _EmojiRow(
              label:
                  'Custom emojis (right-click or long-press to make one a '
                  'quick reaction)',
              icon: Icons.emoji_emotions_outlined,
              emojis: [for (final e in custom) e.mxc],
              room: widget.room,
              rows: custom.length > 12 ? 2 : 1,
              onSelect: (emoji) => _select(null, emoji),
              onToggleFavorite: _toggleFavorite,
            ),
          Expanded(
            // Right-click any emoji in the grid to add or remove it as a
            // quick reaction.
            child: Listener(
              onPointerDown: (e) {
                if (e.buttons != kSecondaryMouseButton) return;
                final emoji = _emojiAt(e.position);
                if (emoji != null) _toggleFavorite(emoji);
              },
              child: LayoutBuilder(
                builder: (context, constraints) => EmojiPicker(
                  onEmojiSelected: _select,
                  onBackspacePressed: widget.onBackspacePressed,
                  config: _configFor(constraints.maxWidth),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// The emoji drawn at [position] on screen, if any.
  String? _emojiAt(Offset position) {
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      position,
      View.of(context).viewId,
    );
    for (final entry in result.path) {
      final target = entry.target;
      if (target is RenderParagraph) {
        final text = target.text.toPlainText().trim();
        if (SCommShortcodes.isEmoji(text)) return text;
      }
    }
    return null;
  }
}

class _EmojiButton extends StatelessWidget {
  final String emoji;
  final String name;
  final Client? client;
  final ValueChanged<Emoji> onSelect;
  final ValueChanged<String> onToggleFavorite;

  const _EmojiButton({
    required this.emoji,
    this.name = '',
    this.client,
    required this.onSelect,
    required this.onToggleFavorite,
  });

  @override
  Widget build(BuildContext context) => Tooltip(
    message: name.isEmpty
        ? 'Right-click or long-press to add or remove as a quick reaction'
        : '$name (right-click or long-press: quick reaction)',
    waitDuration: const Duration(milliseconds: 600),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => onSelect(Emoji(emoji, name)),
      onLongPress: () => onToggleFavorite(emoji),
      onSecondaryTap: () => onToggleFavorite(emoji),
      child: SizedBox.square(
        dimension: SCommTextSize.height(context, 40, fontSize: 24),
        child: Center(child: SCommEmojiGlyph(emoji, size: 24, client: client)),
      ),
    ),
  );
}

class _EmojiRow extends StatelessWidget {
  final String label;
  final IconData icon;
  final List<String> emojis;
  final ValueChanged<Emoji> onSelect;
  final ValueChanged<String> onToggleFavorite;
  final String? hint;

  /// Set to let the emojis be sorted by dragging them left or right. Gets
  /// the index the emoji goes to once taken out of its old place.
  final void Function(int from, int to)? onReorder;

  /// Where custom emojis get their names from.
  final Room? room;

  /// How many rows of emojis there are, scrolling sideways together.
  final int rows;

  const _EmojiRow({
    required this.label,
    this.hint,
    required this.icon,
    required this.emojis,
    required this.onSelect,
    required this.onToggleFavorite,
    this.onReorder,
    this.room,
    this.rows = 1,
  });

  /// A custom emoji's shortcode, for its tooltip.
  String _nameOf(String emoji) => SCommCustomEmoji.isCustom(emoji)
      ? SCommCustomEmoji.nameOf(emoji, room) ?? ''
      : '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rowHeight = SCommTextSize.height(context, 44, fontSize: 24);
    return SizedBox(
      height: rowHeight * rows,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Tooltip(
              message: label,
              child: Icon(icon, size: 18, color: theme.colorScheme.primary),
            ),
          ),
          if (emojis.isEmpty && hint != null)
            Expanded(
              child: Text(
                hint!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            )
          else if (onReorder != null)
            Expanded(
              // A drag starts as soon as the emoji moves, so a tap still
              // picks it and holding it still still removes it.
              child: ReorderableListView(
                scrollDirection: Axis.horizontal,
                buildDefaultDragHandles: false,
                onReorderItem: onReorder,
                proxyDecorator: (child, _, _) =>
                    Material(type: MaterialType.transparency, child: child),
                children: [
                  for (final (i, e) in emojis.indexed)
                    ReorderableDragStartListener(
                      key: ValueKey(e),
                      index: i,
                      child: _EmojiButton(
                        emoji: e,
                        name: _nameOf(e),
                        client: room?.client,
                        onSelect: onSelect,
                        onToggleFavorite: onToggleFavorite,
                      ),
                    ),
                ],
              ),
            )
          else
            Expanded(
              child: _WheelScrollsSideways(
                builder: (controller) => GridView.extent(
                  controller: controller,
                  scrollDirection: Axis.horizontal,
                  maxCrossAxisExtent: rowHeight,
                  children: [
                    for (final e in emojis)
                      _EmojiButton(
                        emoji: e,
                        name: _nameOf(e),
                        client: room?.client,
                        onSelect: onSelect,
                        onToggleFavorite: onToggleFavorite,
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A picker setup that follows the app's colours, for pickers that open on
/// their own (reactions, quick reactions).
Config sCommEmojiConfig(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return Config(
    locale: Localizations.localeOf(context),
    emojiViewConfig: const EmojiViewConfig(backgroundColor: Colors.transparent),
    bottomActionBarConfig: const BottomActionBarConfig(enabled: false),
    categoryViewConfig: CategoryViewConfig(
      initCategory: Category.SMILEYS,
      backspaceColor: colors.primary,
      iconColor: colors.primary.withAlpha(128),
      iconColorSelected: colors.primary,
      indicatorColor: colors.primary,
      backgroundColor: colors.surface,
      dividerColor: colors.outlineVariant,
    ),
    skinToneConfig: SkinToneConfig(
      dialogBackgroundColor: colors.surfaceContainerHigh,
      indicatorColor: colors.onSurface,
    ),
    searchViewConfig: SearchViewConfig(
      backgroundColor: colors.surface,
      buttonIconColor: colors.onSurfaceVariant,
    ),
  );
}

/// Lets a mouse wheel scroll [builder]'s sideways list, which on its own only
/// a trackpad or a drag would.
class _WheelScrollsSideways extends StatefulWidget {
  final Widget Function(ScrollController controller) builder;

  const _WheelScrollsSideways({required this.builder});

  @override
  State<_WheelScrollsSideways> createState() => _WheelScrollsSidewaysState();
}

class _WheelScrollsSidewaysState extends State<_WheelScrollsSideways> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: (event) {
      if (event is! PointerScrollEvent || !_controller.hasClients) return;
      final delta = event.scrollDelta.dy;
      if (delta == 0) return;
      GestureBinding.instance.pointerSignalResolver.register(event, (_) {
        final position = _controller.position;
        _controller.jumpTo(
          (position.pixels + delta).clamp(
            position.minScrollExtent,
            position.maxScrollExtent,
          ),
        );
      });
    },
    child: widget.builder(_controller),
  );
}
