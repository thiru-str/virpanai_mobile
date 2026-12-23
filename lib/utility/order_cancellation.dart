/// The store switch can only further restrict the app's existing eligibility
/// condition. A missing value preserves behavior for older backend responses.
bool canCustomerCancelOrder({
  required bool? allowCancel,
  required String? paymentStatus,
}) =>
    allowCancel != false && paymentStatus == 'pending';
