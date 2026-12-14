import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/release_item.dart';
import '../providers/releases_provider.dart';
import 'ott_filter_bar.dart';
import 'release_detail_sheet.dart';

class NewReleasesScreen extends ConsumerStatefulWidget {
  const NewReleasesScreen({super.key});

  @override
  ConsumerState<NewReleasesScreen> createState() => _NewReleasesScreenState();
}

class _NewReleasesScreenState extends ConsumerState<NewReleasesScreen> {
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 300) {
      ref.read(releasesFeedProvider.notifier).loadMore();
    }
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) {
        ref.read(searchQueryProvider.notifier).state = value.trim();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final feedAsync = ref.watch(releasesFeedProvider);
    final selectedType = ref.watch(selectedTypeProvider);
    final daysWindow = ref.watch(daysWindowProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('New on OTT India'),
        actions: [
          PopupMenuButton<int>(
            tooltip: 'Time window',
            icon: const Icon(Icons.calendar_today_rounded),
            initialValue: daysWindow,
            onSelected: (days) =>
                ref.read(daysWindowProvider.notifier).state = days,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 7, child: Text('Last 7 days')),
              PopupMenuItem(value: 30, child: Text('Last 30 days')),
              PopupMenuItem(value: 90, child: Text('Last 90 days')),
            ],
          ),
          PopupMenuButton<String?>(
            tooltip: 'Content type',
            icon: const Icon(Icons.filter_list_rounded),
            initialValue: selectedType,
            onSelected: (value) =>
                ref.read(selectedTypeProvider.notifier).state = value,
            itemBuilder: (_) => const [
              PopupMenuItem(value: null, child: Text('Movies & Shows')),
              PopupMenuItem(value: 'movie', child: Text('Movies Only')),
              PopupMenuItem(value: 'series', child: Text('Shows Only')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search movies or shows...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _searchController.clear();
                          ref.read(searchQueryProvider.notifier).state = '';
                          setState(() {});
                        },
                      )
                    : null,
                isDense: true,
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const OttFilterBar(),
          Expanded(
            child: RefreshIndicator.adaptive(
              onRefresh: () =>
                  ref.read(releasesFeedProvider.notifier).refresh(),
              child: feedAsync.when(
                loading: () =>
                    const Center(child: CircularProgressIndicator.adaptive()),
                error: (err, _) => ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(24),
                  children: [
                    const SizedBox(height: 80),
                    const Icon(Icons.cloud_off_rounded, size: 48),
                    const SizedBox(height: 12),
                    Text(
                      'Could not load releases:\n$err',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: FilledButton.icon(
                        onPressed: () =>
                            ref.read(releasesFeedProvider.notifier).refresh(),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    ),
                  ],
                ),
                data: (feed) {
                  if (feed.items.isEmpty) {
                    return ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(24),
                      children: const [
                        SizedBox(height: 100),
                        Icon(Icons.movie_filter_outlined, size: 48),
                        SizedBox(height: 12),
                        Text(
                          'No new releases match your filters.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    );
                  }

                  return CustomScrollView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                          child: Text(
                            'Showing ${feed.items.length} of ${feed.total} titles • Last ${daysWindow}d',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.all(16),
                        sliver: SliverGrid(
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            childAspectRatio: 0.62,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 14,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (_, index) =>
                                _ReleaseCard(item: feed.items[index]),
                            childCount: feed.items.length,
                          ),
                        ),
                      ),
                      if (feed.isLoadingMore)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.symmetric(vertical: 16),
                            child: Center(
                              child: CircularProgressIndicator.adaptive(),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({required this.item});

  final ReleaseItem item;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => ReleaseDetailSheet(item: item),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: item.posterUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: item.posterUrl,
                          fit: BoxFit.cover,
                          placeholder: (_, __) =>
                              Container(color: Colors.grey.shade900),
                          errorWidget: (_, __, ___) => _PlaceholderPoster(
                            color: item.platform.brandColor,
                          ),
                        )
                      : _PlaceholderPoster(
                          color: item.platform.brandColor,
                        ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: item.platform.brandColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      item.platform.label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(
            '${item.typeLabel} • ${item.language} • ${item.relativeAddedLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _PlaceholderPoster extends StatelessWidget {
  const _PlaceholderPoster({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withAlpha(179), Colors.black87],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        Icons.movie_creation_outlined,
        size: 40,
        color: Colors.white.withAlpha(217),
      ),
    );
  }
}
