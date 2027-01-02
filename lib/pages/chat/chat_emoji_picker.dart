// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:math';

import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat/sticker_picker_dialog.dart';
import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:fluffychat/s_comm/custom_emoji.dart';
import 'package:fluffychat/s_comm/gifs/gif_picker.dart';
import 'package:fluffychat/s_comm/s_comm_emoji_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import 'chat.dart';

class ChatEmojiPicker extends StatelessWidget {
  final ChatController controller;
  const ChatEmojiPicker(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedSize(
      duration: FluffyThemes.animationDuration,
      curve: FluffyThemes.animationCurve,
      child: controller.showEmojiPicker
          ? SizedBox(
              // s-comm: more than half on a low screen, as a phone's held
              // sideways, but the app bar and message field stay.
              height: max(
                MediaQuery.sizeOf(context).height / 2,
                min(280, MediaQuery.sizeOf(context).height - 136),
              ),
              child: DefaultTabController(
                length: sCommGifTab ? 3 : 2, // s-comm: GIFs
                child: Column(
                  children: [
                    TabBar(
                      tabs: [
                        Tab(text: L10n.of(context).emojis),
                        Tab(text: L10n.of(context).stickers),
                        if (sCommGifTab) const Tab(text: 'GIFs'), // s-comm
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          SCommEmojiPicker(
                            // s-comm: custom emojis, typed as :shortcode:.
                            room: controller.room,
                            onEmojiSelected: (category, emoji) {
                              final typed = SCommCustomEmoji.forMessage(
                                emoji,
                                controller.room,
                              );
                              if (typed == null) return;
                              controller.onEmojiSelected(category, typed);
                            },
                            onBackspacePressed: controller.emojiPickerBackspace,
                            config: Config(
                              locale: Localizations.localeOf(context),
                              emojiViewConfig: EmojiViewConfig(
                                noRecents: const NoRecent(),
                                // s-comm: a clashing grey before.
                                backgroundColor: Colors.transparent,
                              ),
                              bottomActionBarConfig:
                                  const BottomActionBarConfig(enabled: false),
                              categoryViewConfig: CategoryViewConfig(
                                // s-comm: recent ones have their own row,
                                // and this tab starts out empty.
                                initCategory: Category.SMILEYS,
                                backspaceColor: theme.colorScheme.primary,
                                iconColor: theme.colorScheme.primary.withAlpha(
                                  128,
                                ),
                                iconColorSelected: theme.colorScheme.primary,
                                indicatorColor: theme.colorScheme.primary,
                                backgroundColor: theme.colorScheme.surface,
                              ),
                              skinToneConfig: SkinToneConfig(
                                dialogBackgroundColor: Color.lerp(
                                  theme.colorScheme.surface,
                                  theme.colorScheme.primaryContainer,
                                  0.75,
                                )!,
                                indicatorColor: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                          StickerPickerDialog(
                            room: controller.room,
                            onSelected: (sticker, _) async {
                              final proceed = await showTrustUserInRoomDialog(
                                context,
                                controller.room,
                              );
                              if (!proceed) return;
                              controller.room.sendEvent(
                                {
                                  'body': sticker.body,
                                  'info': sticker.info ?? {},
                                  'url': sticker.url.toString(),
                                },
                                type: EventTypes.Sticker,
                                threadRootEventId: controller.activeThreadId,
                                threadLastEventId: controller.threadLastEventId,
                              );
                              controller.hideEmojiPicker();
                            },
                          ),
                          if (sCommGifTab) SCommGifPicker(controller), // s-comm
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

class NoRecent extends StatelessWidget {
  const NoRecent({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Text(
          L10n.of(context).emoteKeyboardNoRecents,
          style: Theme.of(context).textTheme.bodyLarge,
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
