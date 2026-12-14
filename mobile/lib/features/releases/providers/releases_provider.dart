import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api_client.dart';
import '../models/ott_platform.dart';
import '../models/release_item.dart';

const List<String> supportedLanguages = [
  'Hindi',
  'English',
  'Tamil',
  'Telugu',
  'Malayalam',
  'Marathi',
  'Kannada',
  'Bengali',
];

final apiClientProvider = Provider<ReleasesApiClient>((ref) {
  return ReleasesApiClient();
});

/// Empty set shows all 6 OTT platforms.
final selectedPlatformsProvider =
    StateProvider<Set<OttPlatform>>((ref) => <OttPlatform>{});

/// Null shows both movies and series; 'movie' or 'series' filters by type.
final selectedTypeProvider = StateProvider<String?>((ref) => null);

/// Null shows all languages.
final selectedLanguageProvider = StateProvider<String?>((ref) => null);

/// Free-text search across title and synopsis.
final searchQueryProvider = StateProvider<String>((ref) => '');

/// Number of recent days to include.
final daysWindowProvider = StateProvider<int>((ref) => 30);

class ReleasesFeedState {
  const ReleasesFeedState({
    required this.items,
    required this.total,
    required this.hasMore,
    this.isLoadingMore = false,
  });

  final List<ReleaseItem> items;
  final int total;
  final bool hasMore;
  final bool isLoadingMore;

  ReleasesFeedState copyWith({
    List<ReleaseItem>? items,
    int? total,
    bool? hasMore,
    bool? isLoadingMore,
  }) {
    return ReleasesFeedState(
      items: items ?? this.items,
      total: total ?? this.total,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }
}

class ReleasesFeedNotifier extends AsyncNotifier<ReleasesFeedState> {
  static const int _pageSize = 30;

  @override
  Future<ReleasesFeedState> build() async {
    return _fetchPage(offset: 0);
  }

  Future<ReleasesFeedState> _fetchPage({required int offset}) async {
    final client = ref.watch(apiClientProvider);
    final selectedPlatforms = ref.watch(selectedPlatformsProvider);
    final selectedType = ref.watch(selectedTypeProvider);
    final selectedLanguage = ref.watch(selectedLanguageProvider);
    final searchQuery = ref.watch(searchQueryProvider);
    final daysWindow = ref.watch(daysWindowProvider);

    final page = await client.fetchNewReleases(
      platforms: selectedPlatforms,
      contentType: selectedType,
      language: selectedLanguage,
      searchQuery: searchQuery,
      days: daysWindow,
      limit: _pageSize,
      offset: offset,
    );

    return ReleasesFeedState(
      items: page.items,
      total: page.total,
      hasMore: page.hasMore,
    );
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _fetchPage(offset: 0));
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || current.isLoadingMore) return;

    state = AsyncData(current.copyWith(isLoadingMore: true));
    try {
      final client = ref.read(apiClientProvider);
      final nextPage = await client.fetchNewReleases(
        platforms: ref.read(selectedPlatformsProvider),
        contentType: ref.read(selectedTypeProvider),
        language: ref.read(selectedLanguageProvider),
        searchQuery: ref.read(searchQueryProvider),
        days: ref.read(daysWindowProvider),
        limit: _pageSize,
        offset: current.items.length,
      );

      state = AsyncData(
        ReleasesFeedState(
          items: [...current.items, ...nextPage.items],
          total: nextPage.total,
          hasMore: nextPage.hasMore,
          isLoadingMore: false,
        ),
      );
    } catch (_) {
      state = AsyncData(current.copyWith(isLoadingMore: false));
    }
  }
}

final releasesFeedProvider =
    AsyncNotifierProvider<ReleasesFeedNotifier, ReleasesFeedState>(
  ReleasesFeedNotifier.new,
);
