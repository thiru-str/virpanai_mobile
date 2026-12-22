import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/utility/order_placed_channel.dart';

void main() {
  group('order placed channel', () {
    test('uses the backend Android value for Android builds', () {
      expect(
        orderPlacedChannelForPlatform(TargetPlatform.android),
        'Android',
      );
    });

    test('uses the backend IOS value for iOS builds', () {
      expect(orderPlacedChannelForPlatform(TargetPlatform.iOS), 'IOS');
    });

    test('does not misclassify unsupported native platforms', () {
      expect(orderPlacedChannelForPlatform(TargetPlatform.linux), isNull);
      expect(orderPlacedChannelForPlatform(TargetPlatform.macOS), isNull);
      expect(orderPlacedChannelForPlatform(TargetPlatform.windows), isNull);
    });

    test('does not classify a Flutter web build as a native app', () {
      expect(
        orderPlacedChannelForPlatform(
          TargetPlatform.android,
          isWeb: true,
        ),
        isNull,
      );
    });

    test('recognizes both order placement endpoints', () {
      expect(isOrderPlacementPath('store/place-order/cart_1'), isTrue);
      expect(
        isOrderPlacementPath('/store/custom-carts/cart_1/complete'),
        isTrue,
      );
      expect(
        isOrderPlacementPath(
          'store/custom-carts/cart_1/complete?fields=%2Bmetadata',
        ),
        isTrue,
      );
    });

    test('does not add a channel marker to unrelated requests', () {
      expect(isOrderPlacementPath('store/carts/cart_1'), isFalse);
      expect(
        isOrderPlacementPath('store/custom-carts/cart_1/line-items'),
        isFalse,
      );
    });
  });
}
