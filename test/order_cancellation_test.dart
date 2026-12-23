import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/model/order_detail_response.dart';
import 'package:waioz/utility/order_cancellation.dart';

void main() {
  group('customer order cancellation setting', () {
    test('keeps the existing pending-payment condition', () {
      expect(
        canCustomerCancelOrder(
          allowCancel: true,
          paymentStatus: 'pending',
        ),
        isTrue,
      );
      expect(
        canCustomerCancelOrder(
          allowCancel: true,
          paymentStatus: 'captured',
        ),
        isFalse,
      );
    });

    test('an explicit false disables an otherwise eligible order', () {
      expect(
        canCustomerCancelOrder(
          allowCancel: false,
          paymentStatus: 'pending',
        ),
        isFalse,
      );
    });

    test('missing setting preserves behavior for older responses', () {
      expect(
        canCustomerCancelOrder(
          allowCancel: null,
          paymentStatus: 'pending',
        ),
        isTrue,
      );
    });

    test('order details parse the backend setting', () {
      expect(Data.fromJson({'allow_cancel': false}).allowCancel, isFalse);
      expect(Data.fromJson({}).allowCancel, isNull);
    });
  });
}
