import 'package:flutter/foundation.dart';

class AppConfig {
  static const String appName = 'Trylo India';
  // Supply the isolated preview or tenant API at build time. Never commit a
  // localhost endpoint or silently connect this merchant app to another store.
  static const String baseUrl = String.fromEnvironment('TRYLO_API_URL');
  // The store's website serves resized WebP at /_next/image for files on its
  // CDN. Empty = this build loads originals (still decoded at display size).
  static const String imageOptimiserBase = '';
  static const String imageCdnHost = '';

  // Stands in for a missing product or category picture. A merchant branch sets
  // its logo here (bundled in images/). Empty = the generic no-image mark.
  static const String placeholderLogo = 'images/app_logo_wide.png';
  // Enable after Trylo's own Firebase app has been configured.
  static const bool pushNotificationsEnabled = false;

  // The welcome screen's photograph (bundled in images/) and line. A merchant
  // branch sets its own. Empty = the platform's own.
  static const String welcomeImage = '';
  static const String welcomeLine = '';

  // AppHeaderBasket1 sets the wide logo on a white plate, so any logo reads on
  // any brand colour. Turn off for a logo drawn to sit on the bar.
  static const bool headerLogoOnPlate = true;
  static const String googleApiKey = String.fromEnvironment('TRYLO_GOOGLE_API_KEY');
  static const String publishableKeyStripe =
      String.fromEnvironment('TRYLO_STRIPE_PUBLISHABLE_KEY');
  static const String razorPayKey =
      String.fromEnvironment('TRYLO_RAZORPAY_KEY');
  static const String newRelicAndroidAppToken = '';
  static const String newRelicIosAppToken = '';

  static String get newRelicAppToken {
    if (kIsWeb) {
      return '';
    }

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return newRelicAndroidAppToken.trim();
      case TargetPlatform.iOS:
        return newRelicIosAppToken.trim();
      default:
        return '';
    }
  }

  static bool get isNewRelicEnabled => newRelicAppToken.isNotEmpty;

}
