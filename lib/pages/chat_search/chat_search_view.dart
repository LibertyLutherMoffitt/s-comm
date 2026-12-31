// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/config/themes.dart';
import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/pages/chat_search/chat_search_files_tab.dart';
import 'package:fluffychat/pages/chat_search/chat_search_images_tab.dart';
import 'package:fluffychat/pages/chat_search/chat_search_message_tab.dart';
import 'package:fluffychat/pages/chat_search/chat_search_page.dart';
import 'package:fluffychat/s_comm/search/search_field.dart';
import 'package:fluffychat/s_comm/text_size.dart';
import 'package:fluffychat/widgets/layouts/max_width_body.dart';
import 'package:material_ui/material_ui.dart';

class ChatSearchView extends StatelessWidget {
  final ChatSearchController controller;

  const ChatSearchView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) {
    final room = controller.room;
    if (room == null && controller.widget.roomId != null) {
      return Scaffold(
        appBar: AppBar(title: Text(L10n.of(context).oopsSomethingWentWrong)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(L10n.of(context).youAreNoLongerParticipatingInThisChat),
          ),
        ),
      );
    }

    // s-comm: one search per tab, all with the same filters.
    final [messages, images, files] = [
      for (var tab = 0; tab < 3; tab++) controller.session(tab),
    ];
    final title = room == null
        ? 'Search in all chats'
        : L10n.of(context).searchIn(controller.nameOf(room));

    return Scaffold(
      appBar: AppBar(
        leading: const Center(child: BackButton()),
        titleSpacing: 0,
        title: Text(title),
      ),
      body: MaxWidthBody(
        withScrolling: false,
        child: Column(
          children: [
            if (FluffyThemes.isThreeColumnMode(context))
              const SizedBox(height: 16),
            Expanded(
              child: SearchField(
                controller: controller.searchController,
                focusNode: controller.searchFocusNode,
                autofocus: !controller.widget.gallery,
                client: controller.client,
                rooms: controller.typedRooms,
                problem: controller.problem,
                onSubmitted: controller.submit,
                child: Column(
                  children: [
                    TabBar(
                      controller: controller.tabController,
                      tabs: [
                        Tab(child: SCommFittedText(L10n.of(context).messages)),
                        Tab(child: SCommFittedText(L10n.of(context).gallery)),
                        Tab(child: SCommFittedText(L10n.of(context).files)),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: controller.tabController,
                        children: [
                          messages == null
                              ? SearchHelp(
                                  title: title,
                                  onTap: controller.startFilter,
                                )
                              : ChatSearchMessageTab(
                                  highlights: controller.query.highlights,
                                  showRoom: controller.showsRooms,
                                  onStartSearch: messages.more,
                                  events: messages.results,
                                  endReached: messages.endReached,
                                  isLoading: messages.isLoading,
                                  searchedUntil: messages.searchedUntil,
                                ),
                          ChatSearchImagesTab(
                            onStartSearch: images?.more ?? controller.submit,
                            events: images?.results ?? const [],
                            endReached: images?.endReached ?? false,
                            isLoading: images?.isLoading ?? false,
                            searchedUntil: images?.searchedUntil,
                          ),
                          ChatSearchFilesTab(
                            onStartSearch: files?.more ?? controller.submit,
                            events: files?.results ?? const [],
                            endReached: files?.endReached ?? false,
                            isLoading: files?.isLoading ?? false,
                            searchedUntil: files?.searchedUntil,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
