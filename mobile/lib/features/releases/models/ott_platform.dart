// ignore: deprecated_member_use
import 'package:flutter/material.dart';

enum OttPlatform {
  netflix('netflix', 'Netflix', Color(0xFFE50914)),
  jiohotstar('jiohotstar', 'JioHotstar', Color(0xFF0A4DFF)),
  primeVideo('prime_video', 'Prime Video', Color(0xFF00A8E1)),
  appleTv('apple_tv', 'Apple TV+', Color(0xFF3A3A3C)),
  zee5('zee5', 'ZEE5', Color(0xFF8230C6)),
  sonyLiv('sonyliv', 'SonyLIV', Color(0xFFF26522));

  const OttPlatform(this.apiKey, this.label, this.brandColor);

  final String apiKey;
  final String label;
  final Color brandColor;

  static OttPlatform? fromApiKey(String key) {
    final normalized = key.trim().toLowerCase();
    for (final platform in values) {
      if (platform.apiKey == normalized) return platform;
    }
    return null;
  }
}
