import 'package:dio/dio.dart';
import '../features/releases/models/ott_platform.dart';
import '../features/releases/models/release_item.dart';

class ReleasesApiClient {
  ReleasesApiClient({Dio? dio, String? baseUrl})
      : _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: baseUrl ??
                    const String.fromEnvironment(
                      'API_BASE_URL',
                      defaultValue: 'http://localhost:8000/v1',
                    ),
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 10),
              ),
            );

  final Dio _dio;

  Future<ReleasesPage> fetchNewReleases({
    required Set<OttPlatform> platforms,
    String? contentType,
    String? language,
    String? searchQuery,
    int days = 30,
    int limit = 40,
    int offset = 0,
  }) async {
    final activePlatforms =
        platforms.isEmpty ? OttPlatform.values : platforms.toList();

    final query = <String, dynamic>{
      'region': 'IN',
      'platforms': activePlatforms.map((p) => p.apiKey).join(','),
      'days': days,
      'limit': limit,
      'offset': offset,
    };
    if (contentType != null && contentType.isNotEmpty) {
      query['type'] = contentType;
    }
    if (language != null && language.isNotEmpty) {
      query['language'] = language;
    }
    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      query['q'] = searchQuery.trim();
    }

    final response = await _dio.get<Map<String, dynamic>>(
      '/releases',
      queryParameters: query,
    );

    final data = response.data ?? const <String, dynamic>{};
    final rawItems = data['items'] as List<dynamic>? ?? const [];
    final items = rawItems
        .map((e) => ReleaseItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final total = (data['total'] as num?)?.toInt() ?? items.length;
    final hasMore = data['has_more'] as bool? ?? false;

    return ReleasesPage(
      items: items,
      total: total,
      hasMore: hasMore,
    );
  }
}
