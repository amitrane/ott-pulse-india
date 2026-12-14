import 'ott_platform.dart';

class ReleaseItem {
  const ReleaseItem({
    required this.id,
    required this.title,
    required this.type,
    required this.posterUrl,
    required this.platform,
    required this.language,
    required this.synopsis,
    required this.firstSeenAt,
    required this.webUrl,
    this.androidDeepLink,
    this.iosDeepLink,
  });

  final String id;
  final String title;
  final String type;
  final String posterUrl;
  final OttPlatform platform;
  final String language;
  final String synopsis;
  final DateTime firstSeenAt;
  final String webUrl;
  final String? androidDeepLink;
  final String? iosDeepLink;

  String get typeLabel => type == 'series' ? 'SHOW' : 'MOVIE';

  String get relativeAddedLabel {
    final diff = DateTime.now().toUtc().difference(firstSeenAt.toUtc());
    if (diff.inMinutes < 60) return 'Just added';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return '1d ago';
    if (diff.inDays < 30) return '${diff.inDays}d ago';
    return '${firstSeenAt.year}-${firstSeenAt.month.toString().padLeft(2, '0')}-${firstSeenAt.day.toString().padLeft(2, '0')}';
  }

  factory ReleaseItem.fromJson(Map<String, dynamic> json) {
    return ReleaseItem(
      id: json['id'].toString(),
      title: json['title'] as String? ?? 'Untitled',
      type: json['type'] as String? ?? 'movie',
      posterUrl: json['poster_url'] as String? ?? '',
      platform: OttPlatform.fromApiKey(json['platform'] as String? ?? '') ??
          OttPlatform.netflix,
      language: json['language'] as String? ?? 'Hindi',
      synopsis: json['synopsis'] as String? ?? '',
      firstSeenAt: DateTime.tryParse(json['first_seen_at'] as String? ?? '') ??
          DateTime.now().toUtc(),
      webUrl: json['web_url'] as String? ?? '',
      androidDeepLink: json['android_deep_link'] as String?,
      iosDeepLink: json['ios_deep_link'] as String?,
    );
  }
}

class ReleasesPage {
  const ReleasesPage({
    required this.items,
    required this.total,
    required this.hasMore,
  });

  final List<ReleaseItem> items;
  final int total;
  final bool hasMore;
}
