// SPDX-FileCopyrightText: 2026-Present s-comm contributors
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:fluffychat/pages/chat/chat.dart';
import 'package:fluffychat/pages/chat/trust_user_key_dialog.dart';
import 'package:fluffychat/s_comm/gifs/gif_favorites.dart';
import 'package:fluffychat/s_comm/gifs/gif_search.dart';
import 'package:fluffychat/s_comm/gifs/gif_sending.dart';
import 'package:fluffychat/s_comm/s_comm_settings.dart';
import 'package:fluffychat/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

/// Whether the emoji picker has a GIFs tab.
bool get sCommGifTab => SCommSettings.gifSearch.value;

/// The GIFs tab of the emoji picker: favourites and Klipy's trending GIFs,
/// or what a search finds. A tap sends one; the star keeps it as a
/// favourite, which follows the account.
class SCommGifPicker extends StatefulWidget {
  final ChatController controller;

  const SCommGifPicker(this.controller, {super.key});

  @override
  State<SCommGifPicker> createState() => _SCommGifPickerState();
}

class _SCommGifPickerState extends State<SCommGifPicker> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  StreamSubscription? _accountData;

  final _gifs = <SCommGif>[];
  int? _nextPage = 1;
  bool _loading = false;
  Object? _error;

  /// A load asked for while another was running, for a new search.
  bool _loadAgain = false;

  /// Klipy GIFs being saved as favourites just now.
  final _saving = <String>{};

  Client get _client => widget.controller.room.client;
  SCommGifSearch get _search => SCommGifSearch.of(_client);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _accountData = _client.onSync.stream
        .where(
          (s) =>
              s.accountData?.any((e) => e.type == sCommGifFavoritesType) ??
              false,
        )
        .listen((_) => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _accountData?.cancel();
    _scroll.dispose();
    _query.dispose();
    super.dispose();
  }

  void _onScroll() {
    // After a failure only the Retry button tries again, so scrolling
    // doesn't keep asking the server.
    if (_error == null && _scroll.position.extentAfter < 600) _load();
  }

  void _onQueryChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() {
        _gifs.clear();
        _nextPage = 1;
        _error = null;
      });
      _load();
    });
  }

  Future<void> _load() async {
    final page = _nextPage;
    if (page == null) return;
    if (_loading) {
      _loadAgain = true;
      return;
    }
    final query = _query.text.trim();
    setState(() => _loading = true);
    try {
      final result = query.isEmpty
          ? await _search.trending(page: page)
          : await _search.search(query, page: page);
      // Typed on meanwhile: this answer is for the old search.
      if (!mounted || _query.text.trim() != query) return;
      setState(() {
        _error = null;
        final seen = _gifs.map((g) => g.id).toSet();
        _gifs.addAll(result.gifs.where((g) => seen.add(g.id)));
        _nextPage = result.gifs.isEmpty ? null : result.nextPage;
      });
    } catch (e, s) {
      Logs().w('GIF search failed', e, s);
      if (mounted && _query.text.trim() == query) setState(() => _error = e);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        if (_loadAgain) {
          _loadAgain = false;
          _load();
        }
      }
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  Future<void> _send(Future<void> Function() send) async {
    final controller = widget.controller;
    final messenger = ScaffoldMessenger.of(context);
    if (!await showTrustUserInRoomDialog(context, controller.room)) return;
    controller.hideEmojiPicker();
    try {
      await send();
    } catch (e, s) {
      Logs().w('Unable to send a GIF', e, s);
      messenger.showSnackBar(
        SnackBar(content: Text("Couldn't send the GIF: $e")),
      );
    }
  }

  Future<void> _toggleKlipy(SCommGif gif) async {
    final messenger = ScaffoldMessenger.of(context);
    if (_client.isGifFavorite(klipyId: gif.id)) {
      await _client.removeGifFavorite(klipyId: gif.id);
      return;
    }
    setState(() => _saving.add(gif.id));
    try {
      await sCommFavoriteKlipyGif(_client, gif);
    } catch (e, s) {
      Logs().w('Unable to save a favourite GIF', e, s);
      messenger.showSnackBar(
        SnackBar(content: Text("Couldn't save the favourite: $e")),
      );
    } finally {
      if (mounted) setState(() => _saving.remove(gif.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final searching = _query.text.trim().isNotEmpty;
    final favorites = searching
        ? const <SCommGifFavorite>[]
        : _client.gifFavorites;
    const grid = SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 140,
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
    );
    final error = _error;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 8, top: 8, right: 8),
          child: TextField(
            controller: _query,
            onChanged: _onQueryChanged,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: theme.colorScheme.secondaryContainer,
              border: OutlineInputBorder(
                borderSide: BorderSide.none,
                borderRadius: BorderRadius.circular(99),
              ),
              prefixIcon: const Icon(Icons.search_outlined),
              hintText: 'Search KLIPY',
            ),
          ),
        ),
        Expanded(
          child: CustomScrollView(
            controller: _scroll,
            slivers: [
              if (favorites.isNotEmpty) ...[
                const _Heading('Favourites'),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  sliver: SliverGrid.builder(
                    gridDelegate: grid,
                    itemCount: favorites.length,
                    itemBuilder: (context, i) {
                      final favorite = favorites[i];
                      return _GifTile(
                        key: ValueKey('fav_${favorite.url}'),
                        title: favorite.name,
                        image: MxcImage(
                          uri: favorite.url,
                          client: _client,
                          isThumbnail: false,
                          animated: true,
                          fit: BoxFit.cover,
                          width: 140,
                          height: 140,
                          cacheKey: 'gif_favorite_${favorite.url}',
                        ),
                        favorite: true,
                        onTap: () => _send(
                          () => widget.controller.sendFavoriteGif(favorite),
                        ),
                        onToggleFavorite: () =>
                            _client.removeGifFavorite(url: favorite.url),
                      );
                    },
                  ),
                ),
                const _Heading('Trending'),
              ],
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                sliver: SliverGrid.builder(
                  gridDelegate: grid,
                  itemCount: _gifs.length,
                  itemBuilder: (context, i) {
                    final gif = _gifs[i];
                    return _GifTile(
                      key: ValueKey('klipy_${gif.id}'),
                      title: gif.title,
                      image: Image.network(
                        gif.preview.url.toString(),
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.broken_image_outlined),
                      ),
                      favorite: _client.isGifFavorite(klipyId: gif.id),
                      saving: _saving.contains(gif.id),
                      onTap: () =>
                          _send(() => widget.controller.sendKlipyGif(gif)),
                      onToggleFavorite: () => _toggleKlipy(gif),
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: _loading
                        ? const CircularProgressIndicator.adaptive()
                        : error != null
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                error is SCommGifException
                                    ? error.message
                                    : "Couldn't reach the GIF server.",
                                textAlign: TextAlign.center,
                              ),
                              TextButton(
                                onPressed: _retry,
                                child: const Text('Try again'),
                              ),
                            ],
                          )
                        : _gifs.isEmpty && searching
                        ? const Text('No GIFs found')
                        : Text(
                            'Powered by KLIPY',
                            style: theme.textTheme.labelSmall,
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

class _Heading extends StatelessWidget {
  final String text;

  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    ),
  );
}

class _GifTile extends StatelessWidget {
  final String title;
  final Widget image;
  final bool favorite;
  final bool saving;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;

  const _GifTile({
    super.key,
    required this.title,
    required this.image,
    required this.favorite,
    this.saving = false,
    required this.onTap,
    required this.onToggleFavorite,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: title,
      waitDuration: const Duration(milliseconds: 600),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Material(
          color: theme.colorScheme.surfaceContainerHighest,
          child: Stack(
            fit: StackFit.expand,
            children: [
              image,
              Positioned.fill(
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: onTap,
                    onLongPress: onToggleFavorite,
                    onSecondaryTapUp: (TapUpDetails _) => onToggleFavorite(),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              Positioned(
                top: 2,
                right: 2,
                child: saving
                    ? const Padding(
                        padding: EdgeInsets.all(8),
                        child: SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : IconButton(
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black45,
                          foregroundColor: favorite
                              ? Colors.amber
                              : Colors.white,
                        ),
                        tooltip: favorite
                            ? 'Remove from favourites'
                            : 'Add to favourites',
                        iconSize: 18,
                        icon: Icon(favorite ? Icons.star : Icons.star_outline),
                        onPressed: onToggleFavorite,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
