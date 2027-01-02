// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/config/setting_keys.dart';
import 'package:fluffychat/s_comm/emoji_additions.dart';
import 'package:flutter/widgets.dart';

final _sets = <Locale, List<CategoryEmoji>>{};

/// emoji_picker_flutter's set for [locale] with the emojis it leaves out
/// ([sCommEmojiAdditions]: 🟣, 🩷, the people without a gender and more),
/// each in its place in its category, and only those it doesn't have. The added ones are named in English.
List<CategoryEmoji> sCommEmojiSet(Locale locale) =>
    _sets[locale] ??= _withAdditions(getEmojiSetFromAllLocales(locale));

List<CategoryEmoji> _withAdditions(List<CategoryEmoji> set) {
  final plain = RegExp('[\u{1F3FB}-\u{1F3FF}\u{FE0F}]', unicode: true);
  String key(String emoji) => emoji.replaceAll(plain, '');
  final lists = {
    for (final category in set) category.category: [...category.emoji],
  };
  // Newer versions of the package bring some of them themselves.
  final known = {
    for (final category in set)
      for (final e in category.emoji) key(e.emoji),
  };
  for (final (category, after, emoji) in sCommEmojiAdditions) {
    final list = lists[category];
    if (list == null || !known.add(key(emoji.emoji))) continue;
    final at = after == null
        ? -1
        : list.indexWhere((e) => key(e.emoji) == key(after));
    list.insert(after != null && at == -1 ? list.length : at + 1, emoji);
  }
  return [
    for (final category in set)
      CategoryEmoji(category.category, lists[category.category]!),
  ];
}

final _suggestions = <Locale, List<Emoji>>{};

/// All of [sCommEmojiSet] in one list, in the language that emojis are
/// suggested in while typing.
List<Emoji> sCommSuggestionEmojis(BuildContext context) {
  final chosen = AppSettings.emojiSuggestionLocale.value;
  final locale = chosen.isNotEmpty
      ? Locale(chosen)
      : Localizations.localeOf(context);
  return _suggestions[locale] ??= [
    for (final category in sCommEmojiSet(locale)) ...category.emoji,
  ];
}

/// [config] for s-comm's picker: [sCommEmojiSet] in place of the package's
/// own set, no tab of recent emojis (s-comm's picker has its own row of
/// them, which the tab didn't follow) and at least [columns] columns, so a
/// wide window gets more emojis instead of wider gaps.
Config sCommPickerConfig(Config config, {int columns = 0}) {
  final view = config.emojiViewConfig;
  final tabs = config.categoryViewConfig;
  return Config(
    height: config.height,
    checkPlatformCompatibility: config.checkPlatformCompatibility,
    emojiSet: sCommEmojiSet,
    locale: config.locale,
    emojiTextStyle: config.emojiTextStyle,
    customBackspaceIcon: config.customBackspaceIcon,
    customSearchIcon: config.customSearchIcon,
    viewOrderConfig: config.viewOrderConfig,
    emojiViewConfig: EmojiViewConfig(
      columns: max(view.columns, columns),
      emojiSizeMax: view.emojiSizeMax,
      backgroundColor: view.backgroundColor,
      verticalSpacing: view.verticalSpacing,
      horizontalSpacing: view.horizontalSpacing,
      gridPadding: view.gridPadding,
      recentsLimit: view.recentsLimit,
      replaceEmojiOnLimitExceed: view.replaceEmojiOnLimitExceed,
      noRecents: view.noRecents,
      loadingIndicator: view.loadingIndicator,
      buttonMode: view.buttonMode,
    ),
    skinToneConfig: config.skinToneConfig,
    categoryViewConfig: CategoryViewConfig(
      tabBarHeight: tabs.tabBarHeight,
      tabIndicatorAnimDuration: tabs.tabIndicatorAnimDuration,
      initCategory: tabs.initCategory == Category.RECENT
          ? Category.SMILEYS
          : tabs.initCategory,
      recentTabBehavior: RecentTabBehavior.NONE,
      extraTab: tabs.extraTab,
      backgroundColor: tabs.backgroundColor,
      indicatorColor: tabs.indicatorColor,
      iconColor: tabs.iconColor,
      iconColorSelected: tabs.iconColorSelected,
      backspaceColor: tabs.backspaceColor,
      dividerColor: tabs.dividerColor,
      categoryIcons: tabs.categoryIcons,
      customCategoryView: tabs.customCategoryView,
    ),
    bottomActionBarConfig: config.bottomActionBarConfig,
    searchViewConfig: config.searchViewConfig,
  );
}
