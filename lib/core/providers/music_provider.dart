import '../models/lyric_models.dart';
import '../models/music_models.dart';

/// Extensible music provider contract inspired by Coda's `MusicPlatform`
/// capability architecture so additional sources (QQ / Kugou / Custom) can
/// plug into FlowMusic seamlessly in future milestones.
abstract class MusicProvider {
  MusicPlatformId get platformId;

  Future<List<PlaylistSummary>> fetchRecommendedPlaylists({int limit = 18});
  Future<List<PlaylistSummary>> fetchRecommendedPlaylistsPage({
    int limit = 18,
    int page = 1,
  }) => fetchRecommendedPlaylists(limit: limit);
  Future<List<Track>> fetchRecommendedSongs({int limit = 24});
  Future<List<Track>> fetchDailyRecommendedSongs();
  Future<List<PlaylistSummary>> fetchToplists();
  Future<List<String>> fetchHotSearchKeywords();

  Future<List<PlaylistSummary>> fetchSimilarAlbums(
    int albumId, {
    required String title,
    List<String> tags = const [],
    String? categoryTitle,
    int limit = 10,
  }) async => const [];

  Future<List<PlaylistSummary>> fetchCategoryPlaylists({
    String category = '全部',
    int limit = 24,
    int offset = 0,
  }) async => const [];

  Future<List<PlaylistSummary>> fetchSortedCategoryPlaylists({
    String category = '全部',
    int limit = 24,
    int offset = 0,
    int sort = 1,
  }) => fetchCategoryPlaylists(category: category, limit: limit, offset: offset);

  Future<SearchSuggestBundle> fetchSearchSuggestions(String keyword) async =>
      const SearchSuggestBundle();

  Future<AnchorDetailData?> fetchAnchorDetail(int anchorUid) async => null;

  Future<SearchResultBundle> search(
    String keyword, {
    int limit = 30,
    int offset = 0,
  });

  Future<CollectionDetailData> fetchPlaylistDetail(int playlistId);
  Future<CollectionDetailData> fetchAlbumDetail(int albumId);

  Future<CollectionDetailData> fetchAlbumPage(
    int albumId, {
    int page = 1,
    int pageSize = 30,
    bool ascending = true,
  }) => fetchAlbumDetail(albumId);

  Future<SongStreamInfo?> resolveStream(
    Track track, {
    required AudioQualityLevel preferredQuality,
  });

  Future<ParsedLyrics> fetchLyrics(
    Track track, {
    bool preferAmllTtml = true,
  });

  Future<List<SongComment>> fetchHotComments(
    int songId, {
    int limit = 25,
  });
}
