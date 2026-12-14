// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ott_pulse/core/api_client.dart';
import 'package:ott_pulse/features/releases/models/ott_platform.dart';
import 'package:ott_pulse/features/releases/models/release_item.dart';
import 'package:ott_pulse/features/releases/providers/releases_provider.dart';
import 'package:ott_pulse/main.dart';

class _EmptyApiClient extends ReleasesApiClient {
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
    return const ReleasesPage(items: [], total: 0, hasMore: false);
  }
}

void main() {
  testWidgets('OttPulseApp renders title and filter chips', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(_EmptyApiClient()),
        ],
        child: const OttPulseApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('New on OTT India'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'All OTTs'), findsOneWidget);
    expect(find.widgetWithText(FilterChip, 'JioHotstar'), findsOneWidget);
  });
}
