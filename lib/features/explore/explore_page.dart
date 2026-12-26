import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/music_models.dart';
import '../../core/player/player_controller.dart';
import '../../core/settings/app_settings.dart';
import '../../design_system/flow_theme.dart';
import '../../design_system/glass_surface.dart';
import '../detail/collection_detail_page.dart';

final hotKeywordsProvider = FutureProvider<List<String>>((ref) async {
  return ref.watch(neteaseClientProvider).fetchHotSearchKeywords();
});

final exploreCategoryPlaylistsProvider =
    FutureProvider.family<List<PlaylistSummary>, String>((ref, category) async {
      return ref
          .watch(neteaseClientProvider)
          .fetchCategoryPlaylists(category: category, limit: 24);
    });

enum _SearchTab { songs, playlists, albums }

class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({
    super.key,
    required this.bottomClearance,
  });

  final double bottomClearance;

  @override
  ConsumerState<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends ConsumerState<ExplorePage> {
  static const List<String> _categories = [
    '全部',
    '华语',
    '流行',
    '摇滚',
    '民谣',
    '电子',
    'ACG',
    '轻音乐',
    '影视原声',
  ];

  final TextEditingController _searchController = TextEditingController();
  String _selectedCategory = '全部';
  String _submittedQuery = '';
  bool _isSearching = false;
  String? _searchError;
  SearchResultBundle _searchResult = const SearchResultBundle();
  _SearchTab _activeSearchTab = _SearchTab.songs;

  Future<void> _submitSearch(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) {
      setState(() {
        _submittedQuery = '';
        _searchResult = const SearchResultBundle();
        _searchError = null;
      });
      return;
    }

    _searchController.text = q;
    setState(() {
      _submittedQuery = q;
      _isSearching = true;
      _searchError = null;
    });

    try {
      final res = await ref.read(neteaseClientProvider).search(q, limit: 36);
      if (!mounted) return;
      setState(() {
        _searchResult = res;
        _isSearching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searchError = e.toString();
        _isSearching = false;
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= FlowTheme.compactBreakpoint;
    final hPad = isWide ? FlowTheme.spacePage : FlowTheme.spacePhonePage;
    final hotKeywords = ref.watch(hotKeywordsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, isWide ? 22 : 16, hPad, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('探索', style: Theme.of(context).textTheme.headlineLarge),
              const SizedBox(height: 12),
              GlassSurface(
                borderRadius: BorderRadius.circular(16),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        onSubmitted: _submitSearch,
                        decoration: const InputDecoration(
                          hintText: '搜索网易云单曲、歌单、专辑…',
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(vertical: 11),
                        ),
                      ),
                    ),
                    if (_submittedQuery.isNotEmpty ||
                        _searchController.text.isNotEmpty)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: '清空',
                        onPressed: () {
                          _searchController.clear();
                          _submitSearch('');
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _submittedQuery.isNotEmpty
              ? _buildSearchResults(context, hPad)
              : _buildDiscoveryBrowse(context, hPad, hotKeywords),
        ),
      ],
    );
  }

  Widget _buildDiscoveryBrowse(
    BuildContext context,
    double hPad,
    AsyncValue<List<String>> hotKeywords,
  ) {
    final categoryPlaylists = ref.watch(
      exploreCategoryPlaylistsProvider(_selectedCategory),
    );

    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        // Hot keyword capsules
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 16),
          sliver: SliverToBoxAdapter(
            child: hotKeywords.when(
              loading: () => const SizedBox.shrink(),
              error: (_, _) => const SizedBox.shrink(),
              data: (words) => Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final w in words.take(10))
                    ActionChip(
                      label: Text(w, style: const TextStyle(fontSize: 12.5)),
                      shape: const StadiumBorder(),
                      onPressed: () => _submitSearch(w),
                    ),
                ],
              ),
            ),
          ),
        ),

        // Category selector bar
        SliverToBoxAdapter(
          child: SizedBox(
            height: 38,
            child: ListView.separated(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              scrollDirection: Axis.horizontal,
              itemCount: _categories.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final cat = _categories[index];
                final active = cat == _selectedCategory;
                return ChoiceChip(
                  label: Text(cat),
                  selected: active,
                  selectedColor: FlowTheme.accent,
                  labelStyle: TextStyle(
                    color: active ? Colors.white : null,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                  shape: const StadiumBorder(),
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _selectedCategory = cat),
                );
              },
            ),
          ),
        ),

        // Category Playlists Responsive Grid
        SliverPadding(
          padding: EdgeInsets.fromLTRB(hPad, 18, hPad, widget.bottomClearance),
          sliver: categoryPlaylists.when(
            loading: () => const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: CircularProgressIndicator(color: FlowTheme.accent),
              ),
            ),
            error: (e, _) => SliverToBoxAdapter(
              child: Center(child: Text('加载分类歌单失败：$e')),
            ),
            data: (playlists) => SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 196,
                mainAxisSpacing: 18,
                crossAxisSpacing: 14,
                childAspectRatio: 0.74,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final p = playlists[index];
                  final cover = p.resizedCover(384);
                  return GestureDetector(
                    onTap: () => CollectionDetailPage.openPlaylist(context, p),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AspectRatio(
                          aspectRatio: 1,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              FlowTheme.radiusCover,
                            ),
                            child: (cover != null && cover.isNotEmpty)
                                ? Image.network(cover, fit: BoxFit.cover)
                                : Container(color: Colors.white12),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          p.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                },
                childCount: playlists.length,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchResults(BuildContext context, double hPad) {
    if (_isSearching) {
      return const Center(
        child: CircularProgressIndicator(color: FlowTheme.accent),
      );
    }
    if (_searchError != null) {
      return Center(child: Text('搜索出错：$_searchError'));
    }

    final playback = ref.watch(playerControllerProvider);
    final controller = ref.read(playerControllerProvider.notifier);

    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 6),
          child: Row(
            children: [
              _searchSegButton(
                _SearchTab.songs,
                '单曲 (${_searchResult.tracks.length})',
              ),
              const SizedBox(width: 8),
              _searchSegButton(
                _SearchTab.playlists,
                '歌单 (${_searchResult.playlists.length})',
              ),
              const SizedBox(width: 8),
              _searchSegButton(
                _SearchTab.albums,
                '专辑 (${_searchResult.albums.length})',
              ),
            ],
          ),
        ),
        Expanded(
          child: switch (_activeSearchTab) {
            _SearchTab.songs => ListView.builder(
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, widget.bottomClearance),
              itemCount: _searchResult.tracks.length,
              itemBuilder: (context, index) {
                final t = _searchResult.tracks[index];
                final isCurrent = playback.currentTrack?.id == t.id;
                final cover = t.resizedCover(128);
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: (cover != null && cover.isNotEmpty)
                        ? Image.network(
                            cover,
                            width: 46,
                            height: 46,
                            fit: BoxFit.cover,
                          )
                        : Container(width: 46, height: 46, color: Colors.white12),
                  ),
                  title: Text(
                    t.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isCurrent ? FlowTheme.accent : null,
                    ),
                  ),
                  subtitle: Text(
                    '${t.artistNames} · ${t.album.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (t.isVipTrack)
                        Container(
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: FlowTheme.accent.withValues(alpha: 0.6),
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'VIP',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: FlowTheme.accent,
                            ),
                          ),
                        ),
                      Text(
                        t.formattedDuration,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  onTap: () => controller.playQueue(
                    _searchResult.tracks,
                    initialIndex: index,
                  ),
                );
              },
            ),
            _SearchTab.playlists => ListView.builder(
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, widget.bottomClearance),
              itemCount: _searchResult.playlists.length,
              itemBuilder: (context, index) {
                final p = _searchResult.playlists[index];
                final cover = p.resizedCover(160);
                return ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: (cover != null && cover.isNotEmpty)
                        ? Image.network(
                            cover,
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                          )
                        : Container(width: 48, height: 48, color: Colors.white12),
                  ),
                  title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(p.subtitle),
                  onTap: () => CollectionDetailPage.openPlaylist(context, p),
                );
              },
            ),
            _SearchTab.albums => ListView.builder(
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, widget.bottomClearance),
              itemCount: _searchResult.albums.length,
              itemBuilder: (context, index) {
                final a = _searchResult.albums[index];
                final cover = a.resizedCover(160);
                return ListTile(
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: (cover != null && cover.isNotEmpty)
                        ? Image.network(
                            cover,
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                          )
                        : Container(width: 48, height: 48, color: Colors.white12),
                  ),
                  title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(a.artistName ?? '专辑'),
                  onTap: () => CollectionDetailPage.openAlbum(context, a),
                );
              },
            ),
          },
        ),
      ],
    );
  }

  Widget _searchSegButton(_SearchTab tab, String label) {
    final active = _activeSearchTab == tab;
    return ChoiceChip(
      label: Text(label),
      selected: active,
      selectedColor: FlowTheme.accent,
      showCheckmark: false,
      labelStyle: TextStyle(
        color: active ? Colors.white : null,
        fontWeight: FontWeight.w600,
        fontSize: 12.5,
      ),
      shape: const StadiumBorder(),
      onSelected: (_) => setState(() => _activeSearchTab = tab),
    );
  }
}
