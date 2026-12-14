// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ott_pulse/core/api_client.dart';
import 'package:ott_pulse/features/releases/models/ott_platform.dart';
import 'package:ott_pulse/features/releases/models/release_item.dart';
import 'package:ott_pulse/features/releases/providers/releases_provider.dart';
import 'package:ott_pulse/features/releases/ui/new_releases_screen.dart';

class _FakeReleasesApiClient extends ReleasesApiClient {
  _FakeReleasesApiClient(this.items);

  final List<ReleaseItem> items;

  @override
  Future<ReleasesPage> fetchNewReleases({
    required Set<OttPlatform> platforms,
    String? contentType,
    String? language,
    String? searchQuery,
    int days = 30,
    int limit = 40,
    int offset = 0,
  }) async {
    final filtered = items.where((item) {
      if (platforms.isNotEmpty && !platforms.contains(item.platform)) {
        return false;
      }
      if (contentType != null && item.type != contentType) return false;
      if (language != null && item.language != language) return false;
      if (searchQuery != null &&
          searchQuery.isNotEmpty &&
          !item.title.toLowerCase().contains(searchQuery.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();

    return ReleasesPage(
      items: filtered.skip(offset).take(limit).toList(),
      total: filtered.length,
      hasMore: offset + limit < filtered.length,
    );
  }
}

void main() {
  test('parses release item JSON for all 6 OTT platforms', () {
    for (final platform in OttPlatform.values) {
      final item = ReleaseItem.fromJson({
        'id': '42',
        'title': 'Test ${platform.label}',
        'type': 'series',
        'platform': platform.apiKey,
        'language': 'Hindi',
        'synopsis': 'Demo synopsis',
        'poster_url': '',
        'web_url': 'https://example.com',
        'first_seen_at': '2026-12-11T10:00:00Z',
      });

      expect(item.platform, platform);
      expect(item.typeLabel, 'SHOW');
    }
  });

  testWidgets('renders releases and filters by OTT platform chip',
      (tester) async {
    final now = DateTime.now().toUtc();
    final fakeClient = _FakeReleasesApiClient([
      ReleaseItem(
        id: '1',
        title: 'Mumbai Crime File',
        type: 'series',
        posterUrl: '',
        platform: OttPlatform.netflix,
        language: 'Hindi',
        synopsis: 'Netflix original',
        firstSeenAt: now,
        webUrl: 'https://www.netflix.com/in/',
      ),
      ReleaseItem(
        id: '2',
        title: 'Chennai Express Special',
        type: 'movie',
        posterUrl: '',
        platform: OttPlatform.jiohotstar,
        language: 'Tamil',
        synopsis: 'JioHotstar premiere',
        firstSeenAt: now,
        webUrl: 'https://www.hotstar.com/in',
      ),
    ]);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(fakeClient),
        ],
        child: const MaterialApp(home: NewReleasesScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mumbai Crime File'), findsOneWidget);
    expect(find.text('Chennai Express Special'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, 'Netflix'));
    await tester.pumpAndSettle();

    expect(find.text('Mumbai Crime File'), findsOneWidget);
    expect(find.text('Chennai Express Special'), findsNothing);
  });
}
