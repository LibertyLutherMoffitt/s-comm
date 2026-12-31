// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/app_config.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/s_comm/nicknames.dart';
import 'package:fluffychat/s_comm/search/search_query.dart';
import 'package:fluffychat/s_comm/search/search_suggestions.dart';
import 'package:fluffychat/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:fluffychat/widgets/avatar.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Draws the filters in a search in colour, and those that can't work in red.
class SearchTextController extends TextEditingController {
  SearchTextController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // A phone keyboard's underlined word: leave the drawing to Flutter.
    if (withComposing && value.isComposingRangeValid) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final colors = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final spans = <TextSpan>[];
    var at = 0;
    for (final token in SearchQuery.parse(text).tokens) {
      if (token.key == null) continue;
      final isWrong = SearchQuery.problemWith(token, now) != null;
      spans.add(TextSpan(text: text.substring(at, token.start)));
      spans.add(
        TextSpan(
          text: text.substring(token.start, token.end),
          style: TextStyle(
            color: isWrong ? colors.onErrorContainer : colors.onPrimary,
            backgroundColor: isWrong ? colors.errorContainer : colors.primary,
          ),
        ),
      );
      at = token.end;
    }
    spans.add(TextSpan(text: text.substring(at)));
    return TextSpan(style: style, children: spans);
  }
}

/// The search field, with a button for each filter under it and, on top of
/// the page's [child], suggestions while typing.
class SearchField extends StatefulWidget {
  final bool autofocus;
  final SearchTextController controller;
  final FocusNode focusNode;
  final Client client;

  /// The rooms whose people are offered.
  final List<Room> Function() rooms;
  final String? problem;
  final VoidCallback onSubmitted;
  final Widget child;

  const SearchField({
    this.autofocus = true,
    required this.controller,
    required this.focusNode,
    required this.client,
    required this.rooms,
    required this.problem,
    required this.onSubmitted,
    required this.child,
    super.key,
  });

  /// Adds a filter to the end of the search, and goes on to its value.
  static void startFilter(
    SearchTextController controller,
    FocusNode focusNode,
    SearchKey key,
  ) {
    final text = controller.text.trimRight();
    final result = '$text${text.isEmpty ? '' : ' '}${key.label}:';
    focusNode.requestFocus();
    controller.value = TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(offset: result.length),
    );
  }

  @override
  State<SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<SearchField> {
  /// The suggestion picked with the arrow keys, if any. Without one, Enter
  /// searches.
  int? _highlight;

  /// The text that the suggestions were closed for with Escape.
  String? _dismissed;
  TextEditingValue _lastValue = TextEditingValue.empty;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    widget.focusNode.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    widget.focusNode.removeListener(_onChanged);
    _scroll.dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {
    final value = widget.controller.value;
    if (value.text == _lastValue.text &&
        value.selection == _lastValue.selection) {
      return;
    }
    // Moving to another filter shows other suggestions.
    _highlight = null;
    if (value.text != _lastValue.text) _dismissed = null;
    _lastValue = value;
  });

  String _nameOf(Room room) =>
      room.sCommDisplayname(MatrixLocals(L10n.of(context)));

  List<SearchSuggestion> get _suggestions =>
      !widget.focusNode.hasFocus || _dismissed == widget.controller.text
      ? const []
      : SearchSuggestion.forValue(
          widget.controller.value,
          client: widget.client,
          rooms: widget.rooms(),
          nameOf: _nameOf,
        );

  static const _tileHeight = 48.0;

  void _move(int delta, int count) {
    if (count == 0) return;
    final current = _highlight;
    final next = current == null
        ? (delta > 0 ? 0 : count - 1)
        : (current + delta) % count;
    setState(() => _highlight = next);
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final top = next * _tileHeight;
    final bottom = top + _tileHeight - position.viewportDimension;
    if (position.pixels > top) _scroll.jumpTo(top);
    if (position.pixels < bottom) _scroll.jumpTo(bottom);
  }

  Future<void> _accept(SearchSuggestion suggestion) async {
    String? day;
    if (suggestion.pickDate) {
      final now = DateTime.now();
      final picked = await showDatePicker(
        context: context,
        initialDate: now,
        firstDate: DateTime(2014),
        lastDate: now,
      );
      if (picked == null || !mounted) return;
      day = SearchDates.format(picked);
    }
    widget.controller.value = suggestion.applyTo(
      widget.controller.value,
      insert: day,
    );
    widget.focusNode.requestFocus();
  }

  void _submit(List<SearchSuggestion> suggestions) {
    final highlight = _highlight;
    if (highlight != null && highlight < suggestions.length) {
      _accept(suggestions[highlight]);
      return;
    }
    setState(() => _dismissed = widget.controller.text);
    widget.onSubmitted();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final suggestions = _suggestions;
    // The list can also change without typing, e.g. once members load.
    if ((_highlight ?? 0) >= suggestions.length) _highlight = null;
    final problem = widget.problem;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: CallbackShortcuts(
            bindings: suggestions.isEmpty
                ? const {}
                : {
                    const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                        _move(1, suggestions.length),
                    const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                        _move(-1, suggestions.length),
                    const SingleActivator(LogicalKeyboardKey.tab): () =>
                        _accept(suggestions[_highlight ?? 0]),
                    const SingleActivator(LogicalKeyboardKey.escape): () =>
                        setState(() => _dismissed = widget.controller.text),
                  },
            child: TextField(
              controller: widget.controller,
              focusNode: widget.focusNode,
              autofocus: widget.autofocus,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              // Not onSubmitted, which would take the focus away.
              onEditingComplete: () => _submit(suggestions),
              decoration: InputDecoration(
                hintText: L10n.of(context).search,
                errorText: problem,
                errorMaxLines: 3,
                prefixIcon: const Icon(Icons.search_outlined),
                suffixIcon: widget.controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close_outlined),
                        onPressed: () {
                          widget.controller.clear();
                          widget.focusNode.requestFocus();
                          widget.onSubmitted();
                        },
                      ),
                filled: true,
                fillColor: theme.colorScheme.secondaryContainer,
                border: OutlineInputBorder(
                  borderSide: BorderSide.none,
                  borderRadius: BorderRadius.circular(99),
                ),
                hintStyle: TextStyle(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.normal,
                ),
              ),
            ),
          ),
        ),
        TextFieldTapRegion(
          child: SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final key in SearchKey.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      avatar: Icon(iconOf(key), size: 16),
                      label: Text('${key.label}:'),
                      tooltip: key.description,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => SearchField.startFilter(
                        widget.controller,
                        widget.focusNode,
                        key,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: widget.child),
              if (suggestions.isNotEmpty)
                Positioned(
                  top: 0,
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: TextFieldTapRegion(
                      child: Material(
                        elevation: 4,
                        clipBehavior: Clip.hardEdge,
                        color: theme.colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(
                          AppConfig.borderRadius,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxHeight: 6.5 * _tileHeight,
                          ),
                          child: ListView.builder(
                            controller: _scroll,
                            shrinkWrap: true,
                            itemExtent: _tileHeight,
                            itemCount: suggestions.length,
                            itemBuilder: (context, i) => _SuggestionTile(
                              suggestion: suggestions[i],
                              isHighlighted: i == _highlight,
                              onTap: () => _accept(suggestions[i]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

IconData iconOf(SearchKey key) => switch (key) {
  SearchKey.from => Icons.person_outlined,
  SearchKey.mentions => Icons.alternate_email_outlined,
  SearchKey.has => Icons.attach_file_outlined,
  SearchKey.inRoom => Icons.tag_outlined,
  SearchKey.before ||
  SearchKey.during ||
  SearchKey.after => Icons.calendar_today_outlined,
  SearchKey.filename => Icons.description_outlined,
  SearchKey.ext => Icons.extension_outlined,
  SearchKey.isKind => Icons.push_pin_outlined,
};

class _SuggestionTile extends StatelessWidget {
  final SearchSuggestion suggestion;
  final bool isHighlighted;
  final VoidCallback onTap;

  const _SuggestionTile({
    required this.suggestion,
    required this.isHighlighted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = suggestion.key;
    final user = suggestion.user;
    final room = suggestion.room;
    return InkWell(
      canRequestFocus: false,
      onTap: onTap,
      child: ColoredBox(
        color: isHighlighted
            ? theme.colorScheme.secondaryContainer
            : Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            spacing: 12,
            children: [
              SizedBox.square(
                dimension: 24,
                child: user != null || room != null
                    ? Avatar(
                        mxContent: user?.avatarUrl ?? room?.avatar,
                        name: suggestion.title,
                        size: 24,
                      )
                    : Icon(
                        key != null
                            ? iconOf(key)
                            : suggestion.pickDate
                            ? Icons.edit_calendar_outlined
                            : Icons.search_outlined,
                        size: 20,
                      ),
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: suggestion.title,
                    children: [
                      TextSpan(
                        text: '   ${suggestion.subtitle}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown before the first search: what can be typed. A tap starts with it.
class SearchHelp extends StatelessWidget {
  final String title;
  final void Function(SearchKey key) onTap;

  const SearchHelp({required this.title, required this.onTap, super.key});

  static const _examples = [
    (SearchKey.from, 'from:alice'),
    (SearchKey.mentions, 'mentions:me'),
    (SearchKey.has, 'has:image'),
    (SearchKey.inRoom, 'in:general'),
    (SearchKey.before, 'before:2026-12-24'),
    (SearchKey.during, 'during:yesterday'),
    (SearchKey.after, 'after:7d'),
    (SearchKey.filename, 'filename:report'),
    (SearchKey.ext, 'ext:pdf'),
    (SearchKey.isKind, 'is:pinned'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        const Icon(Icons.search_outlined, size: 48),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 8, 32, 16),
          child: Text(title, textAlign: TextAlign.center),
        ),
        for (final (key, example) in _examples)
          ListTile(
            dense: true,
            leading: Icon(iconOf(key)),
            title: Text(example),
            subtitle: Text(key.description),
            onTap: () => onTap(key),
          ),
        Padding(
          padding: const EdgeInsets.only(left: 16, top: 16, right: 16),
          child: Text(
            'Use several at once to narrow it down. Put "quotes" around words '
            'that belong together, and a - in front of what to leave out, '
            'like -from:me.',
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
