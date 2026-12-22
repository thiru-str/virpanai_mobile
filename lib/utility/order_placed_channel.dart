import 'package:flutter/foundation.dart';

const String orderPlacedChannelHeader = 'x-order-placed-channel';

/// Returns the backend's allow-listed checkout channel for native builds.
///
/// Flutter also supports desktop and web targets, but those clients must not be
/// guessed as Android or iOS. They therefore omit the marker.
String? orderPlacedChannelForPlatform(
  TargetPlatform platform, {
  bool isWeb = false,
}) {
  if (isWeb) return null;

  return switch (platform) {
    TargetPlatform.android => 'Android',
    TargetPlatform.iOS => 'IOS',
    _ => null,
  };
}

Map<String, String> currentOrderPlacedChannelHeaders() {
  final channel = orderPlacedChannelForPlatform(
    defaultTargetPlatform,
    isWeb: kIsWeb,
  );
  if (channel == null) return const {};
  return {orderPlacedChannelHeader: channel};
}

bool isOrderPlacementPath(String path) {
  final normalized = path.startsWith('/') ? path.substring(1) : path;
  if (normalized.startsWith('store/place-order/')) return true;

  final segments = Uri.parse(normalized).pathSegments;
  return segments.length == 4 &&
      segments[0] == 'store' &&
      segments[1] == 'custom-carts' &&
      segments[2].isNotEmpty &&
      segments[3] == 'complete';
}
