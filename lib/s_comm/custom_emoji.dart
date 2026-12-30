// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// A custom emoji from an emoji pack (MSC2545), which the emoji picker
/// shows beside the ordinary ones. In the picker, as a quick reaction and
/// among the recent ones it's its `mxc:` address, which is also what a
/// reaction with it sends. In a message it's typed as `:shortcode:`, which
/// the SDK turns into the picture when it's sent.
class SCommCustomEmoji {
  final String pack;
  final String shortcode;
  final String mxc;

  const SCommCustomEmoji(this.pack, this.shortcode, this.mxc);

  /// For the picker, whose emoji are text.
  Emoji get asEmoji => Emoji(mxc, ':$shortcode:');

  /// Whether [emoji] is a custom one, an `mxc:` address.
  static bool isCustom(String emoji) => emoji.startsWith('mxc://');

  /// The custom emojis [room] can use, pack by pack, each once.
  static List<SCommCustomEmoji> of(Room? room) {
    if (room == null) return const [];
    final seen = <String>{};
    return [
      for (final MapEntry(key: pack, value: emotes)
          in room.getImagePacksFlat(ImagePackUsage.emoticon).entries)
        for (final MapEntry(key: shortcode, value: mxc) in emotes.entries)
          if (isCustom(mxc) && seen.add(mxc))
            SCommCustomEmoji(pack, shortcode, mxc),
    ];
  }

  /// The custom emojis of [room] whose shortcode has every word of [query].
  static List<Emoji> search(Room? room, String query) {
    final words = query.toLowerCase().split(RegExp(r'[\s:_~-]+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return const [];
    final found = [
      for (final emoji in of(room))
        if (words.every(emoji.shortcode.toLowerCase().contains)) emoji,
    ];
    // The one called exactly that first.
    final exact = words.join('_');
    found.sort(
      (a, b) =>
          (a.shortcode.toLowerCase() == exact ? 0 : 1) -
          (b.shortcode.toLowerCase() == exact ? 0 : 1),
    );
    return [for (final emoji in found) emoji.asEmoji];
  }

  /// What to type in a message of [room] for [emoji]: itself, or
  /// `:shortcode:` for a custom one (`:pack~shortcode:` when another pack
  /// has one by that name too). Null for a custom one [room] can't use.
  static Emoji? forMessage(Emoji emoji, Room room) {
    if (!isCustom(emoji.emoji)) return emoji;
    final all = of(room);
    final custom = all.where((e) => e.mxc == emoji.emoji).firstOrNull;
    if (custom == null) return null;
    final shared = all.any(
      (e) => e.shortcode == custom.shortcode && e.mxc != custom.mxc,
    );
    final code = shared
        ? ':${custom.pack}~${custom.shortcode}:'
        : ':${custom.shortcode}:';
    // A space after it, so it isn't run into the next word.
    return Emoji('$code ', emoji.name);
  }

  /// The shortcode of the custom emoji [mxc] in [room], for its name.
  static String? nameOf(String mxc, Room? room) {
    final custom = of(room).where((e) => e.mxc == mxc).firstOrNull;
    return custom == null ? null : ':${custom.shortcode}:';
  }
}

/// An emoji, or the picture of a custom one, [size] high.
class SCommEmojiGlyph extends StatelessWidget {
  final String emoji;
  final double size;
  final Client? client;

  const SCommEmojiGlyph(this.emoji, {super.key, this.size = 20, this.client});

  @override
  Widget build(BuildContext context) {
    final mxc = SCommCustomEmoji.isCustom(emoji) ? Uri.tryParse(emoji) : null;
    if (mxc == null) {
      return Text(
        emoji,
        style: TextStyle(fontSize: size),
        textAlign: TextAlign.center,
      );
    }
    return MxcImage(
      key: ValueKey(emoji),
      client: client,
      uri: mxc,
      // About as big as an emoji drawn at that font size.
      width: size * 1.2,
      height: size * 1.2,
      fit: BoxFit.contain,
      animated: true,
      isThumbnail: false,
    );
  }
}
