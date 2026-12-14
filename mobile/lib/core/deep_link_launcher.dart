import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../features/releases/models/release_item.dart';

class OttDeepLinkLauncher {
  /// Opens the native OTT app on Pixel (Android) or iPhone (iOS),
  /// falling back to the mobile web URL if the app is not installed.
  static Future<bool> openTitle(ReleaseItem item) async {
    final isIos = defaultTargetPlatform == TargetPlatform.iOS;
    final nativeRaw = isIos ? item.iosDeepLink : item.androidDeepLink;

    if (nativeRaw != null && nativeRaw.isNotEmpty) {
      try {
        final nativeUri = Uri.parse(nativeRaw);
        final launchedNative = await launchUrl(
          nativeUri,
          mode: LaunchMode.externalApplication,
        );
        if (launchedNative) return true;
      } on PlatformException {
        // Native OTT app is not installed or scheme cannot be resolved; fall back to web URL.
      } on FormatException {
        // Ignore malformed deep link URI and fall back to web URL.
      }
    }

    if (item.webUrl.isEmpty) return false;
    try {
      final webUri = Uri.parse(item.webUrl);
      return await launchUrl(webUri, mode: LaunchMode.externalApplication);
    } on PlatformException {
      return false;
    } on FormatException {
      return false;
    }
  }
}
