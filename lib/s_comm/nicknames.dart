// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:fluffychat/l10n/l10n.dart';
import 'package:fluffychat/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:fluffychat/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Your own names for people, which nobody else sees. They are in account
/// data, so they follow you to every s-comm, and the homeserver's admins could
/// read them.
///
/// Only what is drawn on this device may use [SCommNicknamedUser.sCommName] and
/// [SCommNicknamedRoom.sCommDisplayname]. Anything that is sent, such as a
/// mention or a forwarded message, keeps the SDK's `calcDisplayname`, or the
/// nickname would leak.
extension SCommNicknames on Client {
  static const accountDataKey = 'top.ws42.scomm.nicknames';
  static const _names = 'names';
  static const maxLength = 60;

  Map<Object?, Object?> get _nicknames =>
      switch (accountData[accountDataKey]?.content[_names]) {
        final Map<Object?, Object?> names => names,
        _ => const {},
      };

  /// Your name for [userId], or null if you gave them none.
  String? sCommNickname(String userId) => switch (_nicknames[userId]) {
    final String name when name.trim().isNotEmpty => name,
    _ => null,
  };

  /// Calls [userId] by [name] from now on, or by their own name again if it's
  /// empty.
  Future<void> setSCommNickname(String userId, String name) async {
    // From the server, or a name that another device just gave is lost.
    Map<String, Object?> content;
    try {
      content = await getAccountData(userID!, accountDataKey);
    } on MatrixException catch (e) {
      if (e.error != MatrixError.M_NOT_FOUND) rethrow;
      content = {};
    }
    final names = <String, Object?>{
      if (content[_names] case final Map<Object?, Object?> old)
        for (final MapEntry(:key, :value) in old.entries) '$key': value,
    };
    if (name.trim().isEmpty) {
      names.remove(userId);
    } else {
      names[userId] = name.trim();
    }
    content = {...content, _names: names};
    await setAccountData(userID!, accountDataKey, content);
    accountData[accountDataKey] = BasicEvent(
      type: accountDataKey,
      content: content,
    );
    _redraw();
  }

  /// Shows names given on another device without a restart.
  void listenForSCommNicknames() => onSync.stream
      .where(
        (sync) =>
            sync.accountData?.any((e) => e.type == accountDataKey) ?? false,
      )
      .listen((_) => _redraw());
}

/// A name can be anywhere on screen, and changes rarely, so everything is
/// built again instead of each place listening for it.
void _redraw() {
  void rebuild(Element element) {
    element.markNeedsBuild();
    element.visitChildren(rebuild);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(rebuild);
}

extension SCommNicknamedUser on User {
  /// What to call them on screen: your nickname for them, or else their name.
  /// Never send it anywhere.
  String get sCommName => room.client.sCommNickname(id) ?? calcDisplayname();
}

extension SCommNicknamedRoom on Room {
  /// The room's name on screen, with your nicknames if it is made of the names
  /// of the people in it, as in a direct chat. Never send it anywhere.
  String sCommDisplayname([
    MatrixLocalizations i18n = const MatrixDefaultLocalizations(),
  ]) {
    final own = getLocalizedDisplayname(i18n);
    if (client._nicknames.isEmpty ||
        name.isNotEmpty ||
        canonicalAlias.isNotEmpty) {
      return own;
    }
    final direct = directChatMatrixID;
    final heroes = summary.mHeroes ?? const <String>[];
    final people = [
      if (heroes.isEmpty) ?direct else ...heroes,
    ].where((id) => id.isNotEmpty && id != client.userID);
    if (!people.any((id) => client.sCommNickname(id) != null)) return own;
    final names = people
        .map((id) => unsafeGetUserFromMemoryOrFallback(UserId(id)).sCommName)
        .join(', ');
    if (isAbandonedDMRoom || membership == Membership.leave && isDirectChat) {
      return i18n.wasDirectChatDisplayName(names);
    }
    return isDirectChat ? names : i18n.groupWith(names);
  }
}

/// Asks what to call [userId], whose own name is [ownName].
Future<void> showSCommNicknameDialog(
  BuildContext context,
  Client client,
  String userId,
  String ownName,
) async {
  final name = await showTextInputDialog(
    context: context,
    title: 'Nickname for $ownName',
    message:
        'Only you see it, in s-comm on all your devices. It is stored on your '
        'homeserver without encryption, so its admins could read it. Leave it '
        'empty to use their own name.',
    hintText: ownName,
    initialText: client.sCommNickname(userId),
    okLabel: L10n.of(context).ok,
    cancelLabel: L10n.of(context).cancel,
    maxLength: SCommNicknames.maxLength,
    maxLines: 1,
    autocorrect: false,
  );
  if (name == null || !context.mounted) return;
  if (name.trim() == (client.sCommNickname(userId) ?? '')) return;
  await showFutureLoadingDialog(
    context: context,
    future: () => client.setSCommNickname(userId, name),
  );
}

/// The name in someone's profile: the nickname with their own name under it,
/// and a button to change it.
class SCommProfileName extends StatelessWidget {
  final Client client;
  final String userId;
  final String ownName;

  const SCommProfileName({
    required this.client,
    required this.userId,
    required this.ownName,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final nickname = client.sCommNickname(userId);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                nickname ?? ownName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16),
              ),
              if (nickname != null)
                Text(
                  ownName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
        ),
        if (userId != client.userID)
          IconButton(
            tooltip: nickname == null ? 'Give a nickname' : 'Change nickname',
            icon: const Icon(Icons.edit_outlined, size: 18),
            onPressed: () =>
                showSCommNicknameDialog(context, client, userId, ownName),
          ),
      ],
    );
  }
}
