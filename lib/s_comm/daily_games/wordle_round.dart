// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:fluffychat/s_comm/daily_games/wordle_hint.dart';
import 'package:fluffychat/s_comm/game_cards/game_snapshot.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// What a guess said about a letter, the best last.
enum _Hint {
  absent('not in the word', Color(0xFF45454D)),
  elsewhere('in another place', Color(0xFF96791F)),
  right('in the right place', Color(0xFF3F7F3A));

  final String label;
  final Color color;

  const _Hint(this.label, this.color);

  static _Hint of(String letter) => switch (letter) {
    'g' => right,
    'y' => elsewhere,
    _ => absent,
  };
}

/// Today's Wordle, played on the keys below it or on a real keyboard.
class WordleRound extends StatefulWidget {
  final GameJson round;
  final bool busy;
  final void Function(String word) onGuess;

  const WordleRound(
    this.round, {
    super.key,
    required this.busy,
    required this.onGuess,
  });

  @override
  State<WordleRound> createState() => _WordleRoundState();
}

class _WordleRoundState extends State<WordleRound> {
  static const _tries = 6;
  static const _length = 5;

  String _typed = '';
  final _hintFocus = FocusNode(canRequestFocus: false);

  @override
  void dispose() {
    _hintFocus.dispose();
    super.dispose();
  }

  List<GameJson> _guessesOf(GameJson round) =>
      (round['guesses'] as List).cast<GameJson>();

  bool get _open => widget.round['completed'] != true;

  @override
  void didUpdateWidget(WordleRound old) {
    super.didUpdateWidget(old);
    // It counted. A word the site doesn't know stays, to be changed.
    if (_guessesOf(old.round).length != _guessesOf(widget.round).length) {
      _typed = '';
    }
  }

  void _type(String letter) {
    if (!_open || widget.busy || _typed.length >= _length) return;
    setState(() => _typed += letter);
  }

  void _delete() {
    if (widget.busy || _typed.isEmpty) return;
    setState(() => _typed = _typed.substring(0, _typed.length - 1));
  }

  void _enter() {
    if (_open && !widget.busy && _typed.length == _length) {
      widget.onGuess(_typed);
    }
  }

  Future<void> _hint() async {
    final word = await WordleHint.show(context);
    if (word == null || !mounted || !_open || widget.busy) return;
    setState(() => _typed = word);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        !_open ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final letter = event.character?.toLowerCase() ?? '';
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _delete();
    } else if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) _enter();
    } else if (RegExp(r'^[a-z]$').hasMatch(letter)) {
      _type(letter);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final guesses = _guessesOf(widget.round);
    final hints = <String, _Hint>{};
    for (final guess in guesses) {
      for (var i = 0; i < _length; i++) {
        final letter = (guess['word'] as String)[i];
        final hint = _Hint.of((guess['pattern'] as String)[i]);
        final known = hints[letter];
        if (known == null || known.index < hint.index) hints[letter] = hint;
      }
    }
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        spacing: 12,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, space) {
                final side = min(
                  64.0,
                  min(space.maxWidth / _length, space.maxHeight / _tries),
                );
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var row = 0; row < _tries; row++)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < _length; i++)
                            row < guesses.length
                                ? _Tile(
                                    side,
                                    (guesses[row]['word'] as String)[i],
                                    _Hint.of(
                                      (guesses[row]['pattern'] as String)[i],
                                    ),
                                  )
                                : _Tile(
                                    side,
                                    row == guesses.length && i < _typed.length
                                        ? _typed[i]
                                        : '',
                                  ),
                        ],
                      ),
                  ],
                );
              },
            ),
          ),
          if (_open) ...[
            TextButton.icon(
              // Leaves the focus with the round, for a real keyboard.
              focusNode: _hintFocus,
              onPressed: _hint,
              icon: const Icon(Icons.lightbulb_outline),
              label: const Text('Hint'),
            ),
            _Keyboard(
              hints,
              onLetter: _type,
              onDelete: _delete,
              onEnter: _typed.length == _length && !widget.busy ? _enter : null,
            ),
          ] else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                widget.round['won'] == true
                    ? 'You got it in ${guesses.length}. '
                          'A new word comes tomorrow.'
                    : 'The word was '
                          '${(widget.round['word'] as String).toUpperCase()}. '
                          'A new one comes tomorrow.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
        ],
      ),
    );
  }
}

/// The colours of a round's guesses, without their letters.
class WordleColours extends StatelessWidget {
  final List<String> patterns;

  const WordleColours(this.patterns, {super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final pattern in patterns)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final letter in pattern.split(''))
                Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    color: _Hint.of(letter).color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
      ],
    ),
  );
}

class _Tile extends StatelessWidget {
  final double side;
  final String letter;
  final _Hint? hint;

  const _Tile(this.side, this.letter, [this.hint]);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hint = this.hint;
    return Semantics(
      container: true,
      label: hint == null ? letter : '$letter, ${hint.label}',
      excludeSemantics: true,
      child: Container(
        width: side - 6,
        height: side - 6,
        margin: const EdgeInsets.all(3),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: hint?.color,
          border: hint == null
              ? Border.all(
                  color: letter.isEmpty
                      ? colors.outlineVariant
                      : colors.outline,
                  width: 2,
                )
              : null,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          letter.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: hint == null ? colors.onSurface : Colors.white,
            fontSize: side * 0.5,
            height: 1,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

class _Keyboard extends StatelessWidget {
  final Map<String, _Hint> hints;
  final void Function(String letter) onLetter;
  final VoidCallback onDelete;
  final VoidCallback? onEnter;

  const _Keyboard(
    this.hints, {
    required this.onLetter,
    required this.onDelete,
    required this.onEnter,
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _Letters('qwertyuiop', hints, onLetter),
      _Letters(
        'asdfghjkl',
        hints,
        onLetter,
        before: const Spacer(),
        after: const Spacer(),
      ),
      _Letters(
        'zxcvbnm',
        hints,
        onLetter,
        before: _Key(
          flex: 3,
          onTap: onEnter,
          child: const Text(
            'Enter',
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontSize: 12),
          ),
        ),
        after: _Key(
          flex: 3,
          label: 'Delete',
          onTap: onDelete,
          child: const Icon(Icons.backspace_outlined, size: 20),
        ),
      ),
    ],
  );
}

/// A row of letters, with something wider at its ends.
class _Letters extends StatelessWidget {
  final String letters;
  final Map<String, _Hint> hints;
  final void Function(String letter) onLetter;
  final Widget? before;
  final Widget? after;

  const _Letters(
    this.letters,
    this.hints,
    this.onLetter, {
    this.before,
    this.after,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ?before,
      for (final letter in letters.split(''))
        _Key(
          hint: hints[letter],
          onTap: () => onLetter(letter),
          child: Text(
            letter.toUpperCase(),
            textScaler: TextScaler.noScaling,
            style: const TextStyle(fontSize: 16),
          ),
        ),
      ?after,
    ],
  );
}

class _Key extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? label;
  final _Hint? hint;
  final int flex;

  const _Key({
    required this.child,
    required this.onTap,
    this.label,
    this.hint,
    this.flex = 2,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // Letters that aren't in the word fade away.
    final absent = hint == _Hint.absent;
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Semantics(
          label: hint?.label ?? label,
          button: true,
          child: Material(
            color: absent
                ? colors.surfaceContainerLow
                : hint?.color ?? colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              // Leaves the focus with the round, for a real keyboard.
              canRequestFocus: false,
              borderRadius: BorderRadius.circular(6),
              onTap: onTap,
              child: SizedBox(
                height: 50,
                child: Center(
                  child: DefaultTextStyle.merge(
                    style: TextStyle(
                      color: absent || onTap == null
                          ? colors.onSurface.withAlpha(97)
                          : hint != null
                          ? Colors.white
                          : colors.onSurface,
                      fontWeight: FontWeight.bold,
                    ),
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
