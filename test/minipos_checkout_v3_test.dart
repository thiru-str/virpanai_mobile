import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/ui/minipos/minipos_checkout_page.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';

const _imei = '123456789012345';

Map<String, dynamic> _offer(
  String profile,
  String type,
  int? months,
) =>
    {
      'offer_id': '$profile:${months ?? 'card'}',
      'card_profile': profile,
      'plan_type': type,
      'tenure_months': months,
      'provider_plan_label': months == null ? null : '$months month estimate',
      'annual_interest_bps': months == null ? null : 1700,
      'card_amount_paise': 4299900,
      'monthly_emi_paise': months == null ? null : 1433300,
      'cashback_paise': profile == 'personal' ? 50000 : 0,
      'dealer_cashback_paise': 0,
      'quoted_dealer_payout_paise': 3977500,
      'final_dealer_payout_paise': 3992200,
      'leftover_paise': 29400,
      'dealer_surplus_share_paise': 14700,
      'total_gpf_paise': 257700,
      'gowelmart_margin_paise': 38300,
      'gst_payable_paise': 5800,
      'net_profit_paise': 32500,
      'dealer_profit_paise': 197300,
      'dealer_profit_margin_bps': 525,
      'selectable': true,
    };

Map<String, dynamic> _quote() => {
      'quote_token': 'quote-token',
      'product': {
        'product_title': 'Test phone with a responsive long product name',
        'variant_title': '128 GB',
        'mop_paise': 4999900,
      },
      'd_quote_paise': 3992200,
      'dealer_payout_paise': 3992200,
      'dealer_cashback_paise': 0,
      'maximum_dealer_cashback_paise': 3992199,
      'dealer_profit_paise': 197300,
      'profiles': {
        'corporate': {
          'offers': [
            _offer('corporate', 'CARD', null),
            _offer('corporate', 'NO_COST', 3),
            _offer('corporate', 'LOW_COST', 18),
            _offer('corporate', 'LOW_COST', 24),
            _cardlessOffer('kreditbee', 'KreditBee', 6, 1500),
          ],
        },
        'personal': {
          'offers': [
            _offer('personal', 'CARD', null),
            _offer('personal', 'NO_COST', 12),
            _offer('personal', 'LOW_COST', 18),
            _offer('personal', 'BANK_EMI', 18),
            _offer('personal', 'NO_COST', 24),
          ],
        },
      },
    };

Map<String, dynamic> _quoteWithDealerDiscount(int discountPaise) {
  final quote = _quote();
  quote['dealer_cashback_paise'] = discountPaise;
  quote['dealer_profit_paise'] = 197300 - discountPaise;
  for (final profile in (quote['profiles'] as Map).values) {
    for (final offer in (profile as Map)['offers'] as List) {
      offer['dealer_cashback_paise'] = discountPaise;
      offer['card_amount_paise'] =
          (offer['card_amount_paise'] as int) - discountPaise;
      offer['final_dealer_payout_paise'] =
          (offer['final_dealer_payout_paise'] as int) - discountPaise;
      offer['dealer_profit_paise'] =
          (offer['dealer_profit_paise'] as int) - discountPaise;
    }
  }
  return quote;
}

Map<String, dynamic> _quoteWithPartialPayment({
  required int dealerDiscountPaise,
  required int directPaymentPaise,
}) {
  const mopPaise = 3500000;
  final sellingPricePaise = mopPaise - dealerDiscountPaise;
  final gatewayAmountPaise = sellingPricePaise - directPaymentPaise;
  final quote = _quote();
  (quote['product'] as Map)['mop_paise'] = mopPaise;
  quote['allow_partial_payments'] = true;
  quote['direct_payment_paise'] = directPaymentPaise;
  quote['maximum_direct_payment_paise'] = sellingPricePaise - 100;
  quote['dealer_cashback_paise'] = dealerDiscountPaise;
  quote['maximum_dealer_cashback_paise'] = 1000000;
  for (final profile in (quote['profiles'] as Map).values) {
    for (final offer in (profile as Map)['offers'] as List) {
      final months = offer['tenure_months'] as int?;
      offer['card_amount_before_dealer_cashback_paise'] = mopPaise;
      offer['dealer_cashback_paise'] = dealerDiscountPaise;
      offer['selling_price_paise'] = sellingPricePaise;
      offer['direct_payment_paise'] = directPaymentPaise;
      offer['gateway_amount_paise'] = gatewayAmountPaise;
      offer['card_amount_paise'] = gatewayAmountPaise;
      offer['gateway_vendor_payout_paise'] = 2900000 - directPaymentPaise;
      offer['final_dealer_payout_paise'] = 2900000 - directPaymentPaise;
      offer['total_dealer_receipt_paise'] = 2900000;
      offer['dealer_profit_paise'] = 500000 - dealerDiscountPaise;
      if (months != null) {
        offer['monthly_emi_paise'] = (gatewayAmountPaise / months).round();
      }
    }
  }
  return quote;
}

Map<String, dynamic> _bankOffer(
  String bankId,
  String bankName,
  int months,
  int annualInterestBps,
) =>
    {
      ..._offer('corporate', months <= 6 ? 'NO_COST' : 'LOW_COST', months),
      'offer_id': 'corporate:$bankId:$months',
      'provider_bank_id': bankId,
      'bank_code': bankId.toUpperCase(),
      'provider_bank_name': bankName,
      'provider_plan_label': '$bankName - EMI',
      'annual_interest_bps': annualInterestBps,
    };

Map<String, dynamic> _cardlessOffer(
  String providerId,
  String providerName,
  int months,
  int annualInterestBps,
) =>
    {
      ..._offer('corporate', 'LOW_COST', months),
      'offer_id': 'corporate:cardless:$providerId:$months',
      'provider_bank_id': providerId,
      'bank_code': providerId.toUpperCase(),
      'provider_bank_name': providerName,
      'provider_plan_label': '$providerName - Cardless EMI',
      'provider_payment_method': 'cardless_emi',
      'annual_interest_bps': annualInterestBps,
    };

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
    await tester.drag(find.byKey(const ValueKey('minipos-checkout-list')),
        const Offset(0, -180));
    await tester.pump();
  }
  expect(finder, findsWidgets);
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
}

Future<void> _revealUp(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
    await tester.drag(find.byKey(const ValueKey('minipos-checkout-list')),
        const Offset(0, 180));
    await tester.pump();
  }
  expect(finder, findsWidgets);
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
}

Future<void> _expandBank(
  WidgetTester tester,
  String bankName,
  ValueKey<String> offerKey,
) async {
  if (find.byKey(offerKey).evaluate().isNotEmpty) return;
  // The payment tab and an estimate group can both be named Card EMI.
  final bank = find.text(bankName).last;
  await _reveal(tester, bank);
  await tester.tap(bank);
  await tester.pumpAndSettle();
  expect(find.byKey(offerKey), findsOneWidget);
}

Future<void> _loadPaymentOptions(WidgetTester tester) async {
  expect(find.text('Customer mobile'), findsOneWidget);
  await _reveal(tester, find.byKey(const ValueKey('customer-phone')));
  await tester.enterText(
      find.byKey(const ValueKey('customer-phone')), '9876543210');
  await _reveal(tester, find.byKey(const ValueKey('check-payment-options')));
  await tester.tap(find.byKey(const ValueKey('check-payment-options')));
  await tester.pumpAndSettle();
  expect(find.text('Review payment'), findsOneWidget);
}

Finder _paymentModeLabel(String label) => find.descendant(
      of: find.byKey(const ValueKey('payment-mode-selector')),
      matching: find.text(label),
    );

Future<void> _fillCustomer(WidgetTester tester) async {
  await _revealUp(tester, find.byKey(const ValueKey('customer-invoice-no')));
  await tester.enterText(
      find.byKey(const ValueKey('customer-invoice-no')), 'INV-1001');
  expect(find.byKey(const ValueKey('customer-phone-summary')), findsOneWidget);
  final mobileField = tester.widget<TextFormField>(
      find.byKey(const ValueKey('customer-phone-summary')));
  expect(mobileField.controller?.text, '9876543210');
  expect(mobileField.enabled, isFalse);
  await _reveal(tester, find.byKey(const ValueKey('customer-remarks')));
  await tester.enterText(
      find.byKey(const ValueKey('customer-remarks')), 'Counter sale');
}

Future<void> _verifyProfitPin(WidgetTester tester) async {
  expect(find.text('Enter PIN'), findsWidgets);
  expect(find.text('Enter your 4-digit PIN to view profit details.'),
      findsOneWidget);
  await tester.enterText(
      find.byKey(const ValueKey('profit-pin-input')), '1234');
  await tester.tap(find.byKey(const ValueKey('profit-pin-submit')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
      'uses server profiles, freezes intent and safely retries hosted checkout',
      (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final posts = <String>[];
    final launches = <String>[];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.35)),
        child: child!,
      ),
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestGet: (_) async => {'paid': false, 'payment_status': 'pending'},
        requestPost: (path, body) async {
          posts.add(path);
          if (path == 'minipos/emi/quotes/start') {
            expect(body['imei'], _imei);
            expect(body['customer_phone'], '9876543210');
            expect(body, isNot(contains('unit_price')));
            return _quote();
          }
          if (path == 'minipos/owner-pin/verify') {
            expect(body, {'pin': '1234'});
            return {'verified': true};
          }
          if (path == 'minipos/emi/quotes/select') {
            expect(body['card_profile'], 'corporate');
            expect(body['offer_id'], 'corporate:18');
            expect(body['terms_accepted'], true);
            return {
              'quote_token': 'frozen-token',
              'frozen': true,
              'selected_offer': _offer('corporate', 'LOW_COST', 18),
              'dealer_action_required': false,
            };
          }
          if (path == 'minipos/checkout') {
            expect(body['quote_token'], 'frozen-token');
            expect(body['offer_id'], 'corporate:18');
            expect(body['card_profile'], 'corporate');
            expect(body['invoice_no'], 'INV-1001');
            expect(body['remarks'], 'Counter sale');
            expect(body['phone'], '9876543210');
            expect(body, isNot(contains('items')));
            expect(body, isNot(contains('expected_total')));
            for (final removed in [
              'email',
              'address_line_1',
              'address_line_2',
              'city',
              'state',
              'pincode',
              'customer',
            ]) {
              expect(body, isNot(contains(removed)));
            }
            return {
              'order': {'id': 'mp-order-1'},
              'payment': {
                'cashfree_order_id': 'cf-order-1',
                'payment_session_id': 'session-1',
                'environment': 'sandbox',
              },
            };
          }
          if (path.endsWith('/cancel')) {
            return {
              'paid': false,
              'payment_status': 'failed',
              'order_status': 'cancelled',
            };
          }
          fail('Unexpected POST $path');
        },
        cashfreeLauncher: (order, session, environment) async {
          launches.add('$order/$session/$environment');
          if (launches.length == 2) {
            throw Exception('Gateway checkout was closed');
          }
        },
      ),
    ));

    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);
    expect(find.text('Review payment'), findsOneWidget);
    expect(
      Theme.of(tester.element(find.text('Review payment')))
          .appBarTheme
          .titleTextStyle
          ?.fontSize,
      17,
    );
    expect(find.byKey(const ValueKey('customer-invoice-no')), findsNothing);
    expect(find.text('Email (optional)'), findsNothing);
    expect(find.text('Address'), findsNothing);
    expect(find.text('City'), findsNothing);
    expect(find.text('State'), findsNothing);
    expect(find.text('Pincode'), findsNothing);
    expect(posts, contains('minipos/emi/quotes/start'));
    expect(find.byKey(const ValueKey('card-profile-selector')), findsNothing);
    await _reveal(tester, find.byKey(const ValueKey('payment-mode-selector')));
    final paymentModeSelector =
        tester.widget<SegmentedButton<MiniPosPaymentMode>>(
            find.byKey(const ValueKey('payment-mode-selector')));
    expect(
      paymentModeSelector.segments.map((segment) => segment.value).toList(),
      const [
        MiniPosPaymentMode.emi,
        MiniPosPaymentMode.card,
        MiniPosPaymentMode.finance,
      ],
    );
    expect(_paymentModeLabel('Full Swipe'), findsOneWidget);
    expect(_paymentModeLabel('Cardless EMI'), findsOneWidget);
    expect(_paymentModeLabel('Card EMI'), findsOneWidget);
    expect(paymentModeSelector.selected, {MiniPosPaymentMode.emi});
    expect(find.byKey(const ValueKey('offer-corporate:3')), findsNothing);
    await _expandBank(tester, 'Card EMI', const ValueKey('offer-corporate:3'));
    expect(find.byKey(const ValueKey('offer-corporate:card')), findsNothing);
    await tester.tap(_paymentModeLabel('Full Swipe'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offer-corporate:card')), findsOneWidget);
    expect(find.byKey(const ValueKey('offer-personal:card')), findsNothing);
    expect(find.byKey(const ValueKey('offer-corporate:18')), findsNothing);
    final marginVisibility =
        find.byKey(const ValueKey('dealer-margin-visibility'));
    expect(marginVisibility, findsOneWidget);
    await tester.tap(marginVisibility);
    await tester.pumpAndSettle();
    expect(find.text('Shopkeeper profit margin'), findsNothing);
    await _verifyProfitPin(tester);
    expect(find.text('Shopkeeper profit margin'), findsOneWidget);
    expect(find.text('₹1,973.00 (5.25%)'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('dealer-profit-highlight-corporate:card')),
      findsOneWidget,
    );
    await tester.tap(marginVisibility);
    await tester.pump();
    expect(find.text('Shopkeeper profit margin'), findsNothing);

    await tester.tap(_paymentModeLabel('Card EMI'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offer-corporate:3')), findsOneWidget);
    await _reveal(tester, find.textContaining('× 18 Months'));
    expect(find.textContaining('× 18 Months'), findsOneWidget);
    expect(find.text('18 month estimate'), findsNothing);
    expect(find.text('Interest @ 17.00% p.a.'), findsWidgets);
    expect(find.byKey(const ValueKey('interest-badge-corporate:18')),
        findsOneWidget);
    await _reveal(tester, find.textContaining('× 24 Months'));
    expect(find.textContaining('× 24 Months'), findsOneWidget);
    expect(find.textContaining('Card number'), findsNothing);
    expect(tester.takeException(), isNull);
    // The hidden Personal projection and unsupported rows are not mixed into
    // the conservative Corporate estimate shown to the shopkeeper.
    expect(find.byKey(const ValueKey('offer-personal:18')), findsNothing);
    expect(find.textContaining('estimate · Low Cost EMI'), findsNothing);
    expect(find.textContaining('estimate · No Cost EMI'), findsNothing);
    expect(find.textContaining('estimate · Bank EMI'), findsNothing);

    await _reveal(tester, find.byKey(const ValueKey('offer-corporate:18')));
    expect(find.text('Final payout'), findsNothing);
    expect(find.text('Convenience fee'), findsNothing);
    expect(find.text('Platform fee'), findsNothing);
    expect(find.text('Gowelmart margin'), findsNothing);
    expect(find.text('Shopkeeper profit margin'), findsNothing);

    await _reveal(
        tester, find.byKey(const ValueKey('offer-info-corporate:18')));
    await tester.tap(find.byKey(const ValueKey('offer-info-corporate:18')));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('charge-breakdown-drawer')), findsOneWidget);
    expect(find.text('Payment summary'), findsOneWidget);
    expect(
        find.byKey(const ValueKey('payout-summary-section')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('charges-summary-section')), findsOneWidget);
    expect(find.text('Payout summary'), findsOneWidget);
    expect(find.text('Charges summary'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('charge-breakdown-drawer')),
        matching: find.byKey(
          const ValueKey('breakdown-interest-badge-corporate:18'),
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('charge-breakdown-drawer')),
        matching: find.text('17.00% p.a.'),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('charge-breakdown-drawer')),
        matching: find.byType(MiniPosTheme),
      ),
      findsOneWidget,
    );
    expect(find.text('Base shopkeeper payout'), findsNothing);
    expect(find.text('Additional payout'), findsNothing);
    expect(find.text('Customer pays'), findsOneWidget);
    expect(find.text('Monthly payment'), findsOneWidget);
    expect(find.text('Purchase cost'), findsNothing);
    expect(find.text('Final payout'), findsOneWidget);
    expect(find.text('Your profit'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('charge-breakdown-drawer')),
        matching: find.text('Cashback'),
      ),
      findsNothing,
    );
    expect(find.text('₹37,949.00'), findsNothing);
    expect(find.text('₹39,922.00'), findsOneWidget);
    expect(find.text('₹1,973.00 (5.25%)'), findsNothing);
    expect(
        find.byKey(
            const ValueKey('dealer-profit-highlight-breakdown-corporate:18')),
        findsNothing);
    expect(find.text('₹39,775.00'), findsNothing);
    expect(find.text('₹147.00'), findsNothing);
    expect(find.text('Convenience fee'), findsOneWidget);
    expect(find.text('Platform fee (GST inclusive)'), findsOneWidget);
    expect(find.text('₹2,194.00'), findsOneWidget);
    expect(find.text('₹383.00'), findsOneWidget);
    expect(find.text('GST included in platform fee'), findsNothing);
    expect(find.text('Gowelmart margin'), findsNothing);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await _reveal(
        tester, find.byKey(const ValueKey('dealer-margin-visibility')));
    expect(find.byKey(const ValueKey('margin-eye-corporate:18')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('dealer-margin-visibility')));
    await tester.pumpAndSettle();
    await _verifyProfitPin(tester);
    expect(find.text('Shopkeeper profit margin'), findsNWidgets(3));
    expect(find.text('₹1,973.00 (5.25%)'), findsNWidgets(3));
    await tester.tap(find.byKey(const ValueKey('dealer-margin-visibility')));
    await tester.pump();
    expect(find.text('Shopkeeper profit margin'), findsNothing);

    await _revealUp(tester, _paymentModeLabel('Card EMI'));
    await tester.tap(_paymentModeLabel('Card EMI'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offer-corporate:3')), findsOneWidget);
    expect(find.byKey(const ValueKey('offer-corporate:18')), findsOneWidget);
    expect(
      find.text(
          'Choose a No Cost EMI estimate with an interest offset. Final eligibility is confirmed in the gateway.'),
      findsOneWidget,
    );

    await _reveal(
        tester, find.byKey(const ValueKey('use-estimate-corporate:18')));
    expect(find.byKey(const ValueKey('plan-terms')), findsNothing);
    expect(find.byKey(const ValueKey('confirm-plan')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('use-estimate-corporate:18')));
    await tester.pumpAndSettle();

    expect(find.text('Order info'), findsOneWidget);
    expect(find.byKey(const ValueKey('dealer-cashback-action')), findsNothing);
    expect(
        find.byKey(const ValueKey('dealer-margin-visibility')), findsNothing);
    expect(find.byKey(const ValueKey('financial-review')), findsNothing);
    expect(find.byKey(const ValueKey('customer-invoice-no')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('customer-phone-summary')), findsOneWidget);
    expect(find.byKey(const ValueKey('customer-remarks')), findsOneWidget);
    expect(find.text('Final payout'), findsNothing);
    expect(find.text('Convenience fee'), findsNothing);
    expect(find.text('Platform fee'), findsNothing);
    expect(find.text('Gowelmart margin'), findsNothing);
    expect(find.text('Shopkeeper profit margin'), findsNothing);
    expect(tester.takeException(), isNull);

    expect(launches, isEmpty);
    expect(posts.where((path) => path == 'minipos/checkout'), isEmpty);

    await _fillCustomer(tester);
    await _reveal(tester, find.byKey(const ValueKey('pay-now')));
    expect(find.text('Continue to Payment'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pay-now')));
    await tester.pumpAndSettle();

    expect(launches, ['cf-order-1/session-1/sandbox']);
    expect(posts.where((path) => path == 'minipos/checkout'), hasLength(1));

    await _reveal(tester, find.byKey(const ValueKey('pay-now')));
    await tester.tap(find.byKey(const ValueKey('pay-now')));
    await tester.pumpAndSettle();
    expect(launches, hasLength(2));
    expect(posts.where((path) => path == 'minipos/checkout'), hasLength(1));
    expect(posts.where((path) => path.endsWith('/cancel')), hasLength(1));
    expect(find.text('Cancel payment attempt?'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final required in [1, 2]) {
    testWidgets(
        '$required owner confirmation(s) complete before plan selection',
        (tester) async {
      var completed = 0;
      final confirmations = <Map<String, dynamic>>[];
      await tester.pumpWidget(MaterialApp(
        home: MiniPosCheckoutPage(
          total: 1,
          items: const [
            {'imei': _imei, 'unit_price': 1},
          ],
          checkoutToken: 'checkout_token_123456789012345',
          requestPost: (path, body) async {
            if (path == 'minipos/emi/quotes/start') {
              return {
                ..._quote(),
                'dealer_action_required': true,
                'confirmations_required': required,
                'confirmations_completed': 0,
              };
            }
            if (path == 'minipos/emi/quotes/review') {
              return {
                'quote_token': 'review-$completed',
                'dealer_review': {
                  'next_confirmation': completed == 0 ? 'margin' : 'loss',
                  'dealer_cost_paise': 4000000,
                  'proposed_payout_paise': 3992200,
                  'proposed_margin_paise': -7800,
                  'below_cost': completed > 0,
                  'reason_required': completed > 0,
                  'default_reason_tag': 'ageing_stock',
                  'reason_tags': const [
                    {'value': 'ageing_stock', 'label': 'Ageing stock'},
                    {'value': 'clearance', 'label': 'Clearance'},
                  ],
                },
              };
            }
            if (path == 'minipos/emi/quotes/confirm') {
              confirmations.add(Map<String, dynamic>.from(body));
              completed++;
              return {
                ..._quote(),
                'quote_token': 'confirmed-$completed',
                'dealer_action_required': completed < required,
                'confirmations_required': required,
                'confirmations_completed': completed,
              };
            }
            if (path == 'minipos/emi/quotes/select') {
              expect(body['offer_id'], 'corporate:3');
              return {
                'quote_token': 'selected-token',
                'frozen': true,
                'selected_offer': _offer('corporate', 'NO_COST', 3),
                'dealer_action_required': false,
              };
            }
            fail('Unexpected POST $path');
          },
        ),
      ));
      await tester.pumpAndSettle();
      await _loadPaymentOptions(tester);

      await _revealUp(tester, _paymentModeLabel('Card EMI'));
      await tester.tap(_paymentModeLabel('Card EMI'));
      await tester.pumpAndSettle();

      await _expandBank(
          tester, 'Card EMI', const ValueKey('use-estimate-corporate:3'));
      await _revealUp(
          tester, find.byKey(const ValueKey('use-estimate-corporate:3')));
      await tester.tap(find.byKey(const ValueKey('use-estimate-corporate:3')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('owner-approval-dialog')), findsNothing);
      expect(confirmations, isEmpty);
      expect(find.byKey(const ValueKey('owner-approval-dialog')), findsNothing);
      expect(find.text('Order information'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Card review continues through customer info to gateway',
      (tester) async {
    final posts = <String>[];
    final launches = <String>[];
    var dealerDiscountPaise = 0;
    await tester.pumpWidget(MaterialApp(
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestPost: (path, body) async {
          posts.add(path);
          if (path == 'minipos/emi/quotes/start') {
            expect(body['customer_phone'], '9876543210');
            dealerDiscountPaise =
                int.tryParse('${body['dealer_cashback_paise'] ?? 0}') ?? 0;
            final quote = _quoteWithDealerDiscount(dealerDiscountPaise);
            if (dealerDiscountPaise > 0) {
              quote['dealer_action_required'] = true;
              quote['confirmations_required'] = 1;
              quote['confirmations_completed'] = 0;
            }
            return quote;
          }
          if (path == 'minipos/emi/quotes/select') {
            expect(body['offer_id'], 'corporate:card');
            expect(body['card_profile'], 'corporate');
            expect(body['terms_accepted'], true);
            return {
              'quote_token': 'card-frozen-token',
              'frozen': true,
              'selected_offer':
                  ((_quoteWithDealerDiscount(dealerDiscountPaise)['profiles']
                      as Map)['corporate'] as Map)['offers'][0],
              'dealer_action_required': false,
            };
          }
          if (path == 'minipos/checkout') {
            expect(body['offer_id'], 'corporate:card');
            expect(body['card_profile'], 'corporate');
            expect(body['invoice_no'], 'INV-1001');
            expect(body['remarks'], 'Counter sale');
            expect(body['phone'], '9876543210');
            return {
              'order': {'id': 'mp-card-order'},
              'payment': {
                'cashfree_order_id': 'cf-card-order',
                'payment_session_id': 'card-session',
                'environment': 'sandbox',
              },
            };
          }
          fail('Unexpected POST $path');
        },
        cashfreeLauncher: (order, session, environment) async {
          launches.add('$order/$session/$environment');
        },
      ),
    ));

    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);
    await _revealUp(tester, _paymentModeLabel('Full Swipe'));
    await tester.tap(_paymentModeLabel('Full Swipe'));
    await tester.pumpAndSettle();
    expect(find.text('Enter the amount to collect from the customer.'),
        findsOneWidget);
    expect(find.text('Max amount to pay'), findsNothing);
    expect(find.text('Amount to pay'), findsNWidgets(2));
    final amountInput = find.byKey(const ValueKey('reduced-mop-input'));
    expect(tester.widget<TextField>(amountInput).controller?.text, '49999.00');
    expect(find.byKey(const ValueKey('card-amount-input')), findsNothing);
    final cardPayment = find.byKey(const ValueKey('offer-corporate:card'));
    expect(
      find.descendant(of: cardPayment, matching: find.text('Amount to pay')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: cardPayment, matching: find.text('₹42,999.00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: cardPayment, matching: find.text('Cashback')),
      findsNothing,
    );
    expect(
      find.descendant(of: cardPayment, matching: find.text('Dealer cashback')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('dealer-cashback-action')), findsNothing);
    await _reveal(
        tester, find.byKey(const ValueKey('use-estimate-corporate:card')));
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Select Plan'), findsNothing);
    expect(find.byKey(const ValueKey('plan-terms')), findsNothing);
    expect(find.byKey(const ValueKey('confirm-plan')), findsNothing);
    await tester.enterText(amountInput, '40000');
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('use-estimate-corporate:card')));
    await tester.pumpAndSettle();

    expect(dealerDiscountPaise, 999900);
    expect(find.byKey(const ValueKey('card-loss-acceptance')), findsNothing);
    expect(find.byKey(const ValueKey('confirm-card-loss')), findsNothing);
    expect(find.byKey(const ValueKey('card-discount-sheet')), findsNothing);
    expect(find.text('Order info'), findsOneWidget);
    expect(launches, isEmpty);
    await tester.tap(find.byKey(const ValueKey('checkout-back')));
    await tester.pumpAndSettle();
    expect(find.text('Review payment'), findsOneWidget);
    expect(posts.where((path) => path == 'minipos/emi/quotes/start'),
        hasLength(3));

    await _revealUp(tester, _paymentModeLabel('Full Swipe'));
    await tester.tap(_paymentModeLabel('Full Swipe'));
    await tester.pumpAndSettle();
    await _reveal(
        tester, find.byKey(const ValueKey('use-estimate-corporate:card')));
    await tester.enterText(
        find.byKey(const ValueKey('reduced-mop-input')), '49999');
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('use-estimate-corporate:card')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('card-discount-sheet')), findsNothing);
    expect(find.text('Order info'), findsOneWidget);

    await _fillCustomer(tester);
    await _reveal(tester, find.byKey(const ValueKey('pay-now')));
    await tester.tap(find.byKey(const ValueKey('pay-now')));
    await tester.pumpAndSettle();

    expect(launches, ['cf-card-order/card-session/sandbox']);
    expect(posts.where((path) => path == 'minipos/checkout'), hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a clear production EMI capability message',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: MiniPosCheckoutPage(
            total: 1,
            items: const [
              {'imei': _imei, 'unit_price': 1},
            ],
            checkoutToken: 'checkout_token_123456789012345',
            requestPost: (path, body) async {
              expect(path, 'minipos/emi/quotes/start');
              final quote = _quote();
              quote['hosted_emi_binding_available'] = false;
              for (final profile in (quote['profiles'] as Map).values) {
                for (final offer in (profile as Map)['offers'] as List) {
                  if (offer['plan_type'] != 'CARD') offer['selectable'] = false;
                }
              }
              return quote;
            }),
      ),
    );

    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);

    await _reveal(tester, find.byKey(const ValueKey('hosted-emi-unavailable')));
    expect(
      find.text(
          'EMI plans are not available for this payment right now. You can continue with Card payment.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('dealer-cashback-action')), findsNothing);
    final marginAction = find.byKey(const ValueKey('dealer-margin-visibility'));
    expect(tester.widget<IconButton>(marginAction).onPressed, isNull);
    expect(find.byKey(const ValueKey('offer-corporate:card')), findsNothing);
    expect(find.byKey(const ValueKey('offer-corporate:3')), findsNothing);
    await _revealUp(tester, _paymentModeLabel('Full Swipe'));
    await tester.tap(_paymentModeLabel('Full Swipe'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('hosted-emi-unavailable')), findsNothing);
    expect(find.byKey(const ValueKey('offer-corporate:card')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Card and EMI review fits a narrow phone without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(2)),
        child: child!,
      ),
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestPost: (path, body) async {
          expect(path, 'minipos/emi/quotes/start');
          return _quote();
        },
      ),
    ));

    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);
    expect(find.byKey(const ValueKey('payout-override')), findsNothing);
    await _reveal(tester, find.byKey(const ValueKey('payment-mode-selector')));
    expect(_paymentModeLabel('Full Swipe'), findsOneWidget);
    expect(_paymentModeLabel('Cardless EMI'), findsOneWidget);
    expect(_paymentModeLabel('Card EMI'), findsOneWidget);
    final marginAction = find.byKey(const ValueKey('dealer-margin-visibility'));
    expect(find.byKey(const ValueKey('dealer-cashback-action')), findsNothing);
    expect(marginAction, findsOneWidget);
    await tester.tap(_paymentModeLabel('Card EMI'));
    await tester.pumpAndSettle();
    await _expandBank(tester, 'Card EMI', const ValueKey('offer-corporate:18'));
    await _reveal(tester, find.byKey(const ValueKey('offer-corporate:18')));
    await _revealUp(tester, _paymentModeLabel('Card EMI'));
    await tester.tap(_paymentModeLabel('Card EMI'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offer-corporate:3')), findsOneWidget);
    expect(tester.widget<IconButton>(marginAction).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('removes dealer cashback action from the review header',
      (tester) async {
    final cashbackRequests = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestPost: (path, body) async {
          expect(path, 'minipos/emi/quotes/start');
          final requested = body['dealer_cashback_paise'];
          if (requested is int) cashbackRequests.add(requested);
          final quote = _quote();
          final dealerCashback = requested is int ? requested : 0;
          quote['dealer_cashback_paise'] = dealerCashback;
          if (requested is int) {
            quote['quote_token'] = 'quote-$requested';
          }
          for (final profile in ['corporate', 'personal']) {
            for (final offer in ((quote['profiles'] as Map)[profile]
                as Map)['offers'] as List) {
              if (offer['plan_type'] == 'NO_COST') {
                offer['cashback_paise'] = 200000;
              }
              offer['dealer_cashback_paise'] = dealerCashback;
              offer['card_amount_paise'] =
                  (offer['card_amount_paise'] as int) - dealerCashback;
              offer['final_dealer_payout_paise'] =
                  (offer['final_dealer_payout_paise'] as int) - dealerCashback;
              offer['dealer_profit_paise'] =
                  (offer['dealer_profit_paise'] as int) - dealerCashback;
            }
          }
          return quote;
        },
      ),
    ));

    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);
    final action = find.byKey(const ValueKey('dealer-cashback-action'));
    expect(action, findsNothing);
    if (action.evaluate().isEmpty) return;
    await tester.tap(_paymentModeLabel('Card EMI'));
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(action).onPressed, isNotNull);
    expect(
      tester.widget<IconButton>(action).tooltip,
      'Give dealer cashback',
    );

    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('dealer-cashback-sheet')), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('dealer-cashback-sheet')),
        matching: find.byType(MiniPosTheme),
      ),
      findsOneWidget,
    );
    expect(find.text('Dealer cashback'), findsOneWidget);
    expect(
      find.text('Enter the cashback amount you want to give the customer.'),
      findsOneWidget,
    );
    expect(find.text('Dealer cashback amount'), findsOneWidget);
    expect(find.textContaining('Minimum discount'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('apply-dealer-cashback')));
    await tester.pump();
    expect(find.text('Enter a valid amount.'), findsOneWidget);
    expect(cashbackRequests, isEmpty);

    await tester.enterText(
        find.byKey(const ValueKey('dealer-cashback-input')), '39922.00');
    await tester.tap(find.byKey(const ValueKey('apply-dealer-cashback')));
    await tester.pump();
    expect(find.textContaining('Maximum allowed is'), findsOneWidget);
    expect(cashbackRequests, isEmpty);

    // There is no minimum dealer cashback.
    await tester.enterText(
        find.byKey(const ValueKey('dealer-cashback-input')), '1');
    await tester.tap(find.byKey(const ValueKey('apply-dealer-cashback')));
    await tester.pumpAndSettle();
    expect(find.text('Confirm dealer cashback'), findsOneWidget);
    expect(
      find.text(
          '₹ 1 will be deducted from your final payout, Do you want to recalculate the plans?'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('confirm-dealer-cashback')));
    await tester.pumpAndSettle();
    expect(cashbackRequests, [100]);
    await _expandBank(tester, 'Card EMI', const ValueKey('offer-corporate:3'));
    expect(find.text('Dealer cashback'), findsWidgets);
    expect(find.text('₹1.00'), findsWidgets);

    // Zero removes the custom cashback.
    await tester.tap(action);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('dealer-cashback-input')), '0');
    await tester.tap(find.byKey(const ValueKey('apply-dealer-cashback')));
    await tester.pumpAndSettle();
    expect(find.text('Remove dealer cashback?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-dealer-cashback')));
    await tester.pumpAndSettle();
    expect(cashbackRequests, [100, 0]);

    // The previous confirmation closes the sheet, so open it again.
    await tester.tap(action);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('dealer-cashback-input')), '500');
    await tester.tap(find.byKey(const ValueKey('apply-dealer-cashback')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-dealer-cashback')));
    await tester.pumpAndSettle();
    expect(cashbackRequests, [100, 0, 50000]);
    expect(find.text('Cashback'), findsWidgets);
    expect(find.text('Dealer cashback'), findsWidgets);
    expect(find.text('₹2,000.00'), findsWidgets);
    expect(find.text('₹500.00'), findsWidgets);

    await _reveal(tester, find.byKey(const ValueKey('offer-info-corporate:3')));
    await tester.tap(find.byKey(const ValueKey('offer-info-corporate:3')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('charge-breakdown-drawer')),
        matching: find.text('Dealer cashback'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keeps the dealer cashback header action unavailable',
      (tester) async {
    final cashbackRequests = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestPost: (path, body) async {
          expect(path, 'minipos/emi/quotes/start');
          final requested = body['dealer_cashback_paise'];
          if (requested is int) cashbackRequests.add(requested);
          return _quote();
        },
      ),
    ));
    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);

    final action = find.byKey(const ValueKey('dealer-cashback-action'));
    expect(action, findsNothing);
    if (action.evaluate().isEmpty) return;
    await tester.tap(action);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('dealer-cashback-input')), '2000');
    await tester.tap(find.byKey(const ValueKey('apply-dealer-cashback')));
    await tester.pumpAndSettle();

    expect(
      find.text(
          '₹ 2,000 will be deducted from your final payout, Do you want to recalculate the plans?'),
      findsOneWidget,
    );
    const confirmationDescription =
        '₹ 2,000 will be deducted from your final payout, Do you want to recalculate the plans?';
    const lossAcceptance =
        'I accept the loss and wish to proceed with the cashback';
    expect(find.text(lossAcceptance), findsOneWidget);
    final descriptionText =
        tester.widget<Text>(find.text(confirmationDescription));
    final acceptanceText = tester.widget<Text>(find.text(lossAcceptance));
    expect(acceptanceText.style?.fontSize, descriptionText.style?.fontSize);
    final confirm = find.byKey(const ValueKey('confirm-dealer-cashback'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    expect(cashbackRequests, isEmpty);

    await tester
        .tap(find.byKey(const ValueKey('dealer-cashback-loss-acceptance')));
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(cashbackRequests, [200000]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'groups every provider bank into accordions with centralized margins',
      (tester) async {
    final quote = _quote();
    (quote['profiles']['corporate'] as Map)['offers'] = [
      _offer('corporate', 'CARD', null),
      _bankOffer('axis', 'Axis Credit Card - EMI', 9, 1400),
      _bankOffer('bob', 'BOB Credit Card - EMI', 12, 1500),
      _bankOffer('axis', 'Axis Credit Card - EMI', 3, 1400),
      _bankOffer('bob', 'BOB Credit Card - EMI', 6, 1500),
      _cardlessOffer('homecredit', 'Home Credit', 6, 1800),
    ];

    await tester.pumpWidget(MaterialApp(
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestPost: (path, body) async {
          if (path == 'minipos/emi/quotes/start') return quote;
          if (path == 'minipos/owner-pin/verify') {
            expect(body, {'pin': '1234'});
            return {'verified': true};
          }
          fail('Unexpected POST $path');
        },
      ),
    ));
    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);

    expect(
        find.byKey(const ValueKey('dealer-margin-visibility')), findsOneWidget);
    await tester.tap(_paymentModeLabel('Card EMI'));
    await tester.pumpAndSettle();

    expect(
        find.byKey(const ValueKey('dealer-margin-visibility')), findsOneWidget);
    expect(find.text('Axis Credit Card - EMI'), findsOneWidget);
    expect(find.text('BOB Credit Card - EMI'), findsOneWidget);
    expect(find.textContaining('EMI from ₹'), findsNWidgets(2));
    expect(find.text('Interest @ 14.00% p.a.'), findsNothing);
    await _expandBank(tester, 'Axis Credit Card - EMI',
        const ValueKey('offer-corporate:axis:9'));
    expect(find.text('Interest @ 14.00% p.a.'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('interest-badge-corporate:axis:9')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('offer-info-corporate:axis:9')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('margin-eye-corporate:axis:9')),
        findsNothing);

    await _reveal(tester, find.text('BOB Credit Card - EMI'));
    await tester.tap(find.text('BOB Credit Card - EMI'));
    await tester.pumpAndSettle();
    await _reveal(tester, find.byKey(const ValueKey('offer-corporate:bob:12')));
    expect(find.text('Interest @ 15.00% p.a.'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('interest-badge-corporate:bob:12')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('offer-info-corporate:bob:12')),
        findsOneWidget);
    expect(find.text('Select Plan'), findsNothing);
    final axisPlanCard = tester.widget<Card>(
      find.byKey(const ValueKey('offer-corporate:axis:9')),
    );
    final bobPlanCard = tester.widget<Card>(
      find.byKey(const ValueKey('offer-corporate:bob:12')),
    );
    expect(axisPlanCard.color, Colors.white);
    expect(bobPlanCard.color, Colors.white);
    expect((axisPlanCard.shape! as RoundedRectangleBorder).side,
        isNot(BorderSide.none));
    expect((bobPlanCard.shape! as RoundedRectangleBorder).side,
        isNot(BorderSide.none));
    expect((axisPlanCard.shape! as RoundedRectangleBorder).side.color,
        (bobPlanCard.shape! as RoundedRectangleBorder).side.color);
    final axisInterestBadge = tester.widget<Text>(
      find.byKey(const ValueKey('interest-badge-corporate:axis:9')),
    );
    final bobInterestBadge = tester.widget<Text>(
      find.byKey(const ValueKey('interest-badge-corporate:bob:12')),
    );
    expect(axisInterestBadge.style?.color, bobInterestBadge.style?.color);
    expect(axisInterestBadge.style?.fontSize, bobInterestBadge.style?.fontSize);

    await _revealUp(
        tester, find.byKey(const ValueKey('use-estimate-corporate:axis:9')));
    expect(find.byKey(const ValueKey('plan-terms')), findsNothing);
    expect(find.byKey(const ValueKey('confirm-plan')), findsNothing);

    await _revealUp(tester, _paymentModeLabel('Card EMI'));
    await tester.tap(_paymentModeLabel('Card EMI'));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('offer-corporate:axis:9')), findsOneWidget);
    expect(
        find.byKey(const ValueKey('offer-corporate:axis:3')), findsOneWidget);
    expect(find.byKey(const ValueKey('use-estimate-corporate:axis:3')),
        findsOneWidget);
    expect(find.text('Axis Credit Card - EMI'), findsOneWidget);
    expect(find.text('BOB Credit Card - EMI'), findsOneWidget);

    await _reveal(
        tester, find.byKey(const ValueKey('dealer-margin-visibility')));
    await tester.tap(find.byKey(const ValueKey('dealer-margin-visibility')));
    await tester.pumpAndSettle();
    await _verifyProfitPin(tester);
    expect(find.text('Shopkeeper profit margin'), findsNWidgets(4));

    await _revealUp(tester, _paymentModeLabel('Cardless EMI'));
    await tester.tap(_paymentModeLabel('Cardless EMI'));
    await tester.pumpAndSettle();
    expect(find.text('Home Credit'), findsOneWidget);
    expect(find.byKey(const ValueKey('offer-corporate:cardless:homecredit:6')),
        findsOneWidget);
    expect(find.text('Axis Credit Card - EMI'), findsNothing);
    expect(find.text('BOB Credit Card - EMI'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides Finance when the customer has no eligible plan',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestPost: (path, body) async {
          expect(path, 'minipos/emi/quotes/start');
          expect(body['customer_phone'], '9876543210');
          final quote = _quote();
          for (final profile in (quote['profiles'] as Map).values) {
            final offers = (profile as Map)['offers'] as List;
            offers.removeWhere(
                (offer) => offer['provider_payment_method'] == 'cardless_emi');
          }
          quote['finance_available'] = false;
          quote['finance_eligibility_status'] = 'ineligible';
          return quote;
        },
      ),
    ));
    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);

    expect(_paymentModeLabel('Cardless EMI'), findsNothing);
    expect(_paymentModeLabel('Card EMI'), findsOneWidget);
    expect(_paymentModeLabel('Full Swipe'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduces MOP only when the server enables it', (tester) async {
    final requestedReductions = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestPost: (path, body) async {
          expect(path, 'minipos/emi/quotes/start');
          expect(body['payment_type'], 'emi');
          final reduction = body['dealer_cashback_paise'] as int? ?? 0;
          if (body.containsKey('dealer_cashback_paise')) {
            requestedReductions.add(reduction);
          }
          final quote = _quoteWithDealerDiscount(reduction);
          quote['allow_mop_reduction'] = true;
          quote['automatic_cashback_enabled'] = true;
          return quote;
        },
      ),
    ));

    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);
    final input = find.byKey(const ValueKey('reduced-mop-input'));
    await _revealUp(tester, input);
    expect(input, findsOneWidget);
    await tester.enterText(input, '48000');
    expect(find.byKey(const ValueKey('recalculate-payment-options')),
        findsNothing);
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pumpAndSettle();
    expect(requestedReductions, [199900]);

    await _expandBank(tester, 'Card EMI', const ValueKey('offer-corporate:3'));
    expect(find.text('Dealer cashback'), findsNothing);
    await _reveal(tester, find.byKey(const ValueKey('offer-info-corporate:3')));
    await tester.tap(find.byKey(const ValueKey('offer-info-corporate:3')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('charge-breakdown-drawer')),
        matching: find.text('Dealer cashback'),
      ),
      findsNothing,
    );
    await tester.tap(find.descendant(
      of: find.byKey(const ValueKey('charge-breakdown-drawer')),
      matching: find.byTooltip('Close'),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('charge-breakdown-drawer')), findsNothing);

    await _revealUp(tester, _paymentModeLabel('Full Swipe'));
    await tester.tap(_paymentModeLabel('Full Swipe'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('reduced-mop-input')), findsOneWidget);
    expect(find.byKey(const ValueKey('card-amount-input')), findsNothing);
  });

  testWidgets('uses one payable amount and never creates a direct receipt',
      (tester) async {
    final starts = <Map<String, dynamic>>[];
    final selections = <Map<String, dynamic>>[];
    var latestQuote = _quoteWithDealerDiscount(0)
      ..['allow_mop_reduction'] = true
      ..['allow_partial_payments'] = true;
    await tester.pumpWidget(MaterialApp(
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestPost: (path, body) async {
          if (path == 'minipos/emi/quotes/start') {
            starts.add(Map<String, dynamic>.from(body));
            final dealerDiscount = body['dealer_cashback_paise'] as int? ?? 0;
            latestQuote = _quoteWithDealerDiscount(dealerDiscount)
              ..['allow_mop_reduction'] = true
              ..['allow_partial_payments'] = true
              ..['direct_payment_paise'] = 0;
            return latestQuote;
          }
          if (path == 'minipos/emi/quotes/select') {
            selections.add(Map<String, dynamic>.from(body));
            return {
              'quote_token': 'partial-selected',
              'frozen': true,
              'selected_offer': ((latestQuote['profiles'] as Map)['corporate']
                  as Map)['offers'][0],
              'dealer_action_required': false,
              'direct_payment_paise': 0,
              'allow_partial_payments': true,
            };
          }
          fail('Unexpected POST $path');
        },
      ),
    ));

    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);
    final amountInput = find.byKey(const ValueKey('reduced-mop-input'));
    await _revealUp(tester, amountInput);
    expect(find.byKey(const ValueKey('direct-payment-input')), findsNothing);
    expect(find.byKey(const ValueKey('card-amount-input')), findsNothing);
    final requestsBeforeTyping = starts.length;
    await tester.enterText(amountInput, '48000');
    await tester.pump();
    expect(find.byKey(const ValueKey('recalculate-payment-options')),
        findsNothing);
    expect(find.byKey(const ValueKey('automatic-recalculation-progress')),
        findsOneWidget);
    await tester.pump(const Duration(milliseconds: 500));
    expect(starts, hasLength(requestsBeforeTyping));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(starts, hasLength(requestsBeforeTyping + 1));
    expect(starts.last['direct_payment_paise'], 0);
    expect(starts.last['dealer_cashback_paise'], 199900);
    await _expandBank(
        tester, 'Card EMI', const ValueKey('offer-info-corporate:3'));
    expect(find.byKey(const ValueKey('partial-payment-plan-summary')),
        findsNothing);
    await _reveal(tester, find.byKey(const ValueKey('offer-info-corporate:3')));
    await tester.tap(find.byKey(const ValueKey('offer-info-corporate:3')));
    await tester.pumpAndSettle();
    expect(find.text('No Cost EMI estimate'), findsOneWidget);
    expect(find.text('Estimated interest'), findsOneWidget);
    expect(find.text('EMI interest cashback (upfront)'), findsOneWidget);
    expect(find.text('Effective cost'), findsOneWidget);
    expect(find.text('Monthly payment'), findsOneWidget);
    expect(find.text('Convenience fee'), findsOneWidget);
    expect(find.text('Platform fee (GST inclusive)'), findsOneWidget);
    expect(find.text('Final payout'), findsOneWidget);
    expect(find.text('Amount received directly'), findsNothing);
    expect(find.text('Purchase cost'), findsNothing);
    expect(find.text('Your profit'), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await _revealUp(tester, _paymentModeLabel('Full Swipe'));
    await tester.tap(_paymentModeLabel('Full Swipe'));
    await tester.pumpAndSettle();
    final cardAmountInput = find.byKey(const ValueKey('reduced-mop-input'));
    await _reveal(tester, cardAmountInput);
    expect(find.byKey(const ValueKey('card-amount-input')), findsNothing);
    await tester.enterText(cardAmountInput, '49000');
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('use-estimate-corporate:card')));
    await tester.pumpAndSettle();

    expect(selections, hasLength(1));
    expect(selections.single.containsKey('direct_payment_confirmed'), isFalse);
    expect(find.byKey(const ValueKey('confirm-direct-payment-dialog')),
        findsNothing);
    expect(find.text('Order info'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides automatic cashback wording when it is disabled',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestPost: (path, body) async {
          final quote = _quote();
          quote['allow_mop_reduction'] = false;
          quote['automatic_cashback_enabled'] = false;
          for (final profile in (quote['profiles'] as Map).values) {
            for (final offer in (profile as Map)['offers'] as List) {
              offer['cashback_paise'] = 0;
              if (offer['plan_type'] == 'NO_COST') {
                offer['plan_type'] = 'LOW_COST';
              }
            }
          }
          return quote;
        },
      ),
    ));

    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);
    expect(_paymentModeLabel('Card EMI'), findsOneWidget);
    expect(_paymentModeLabel('No Cost EMI'), findsNothing);
    expect(find.byKey(const ValueKey('reduced-mop-input')), findsOneWidget);
    expect(find.text('Cashback'), findsNothing);
    expect(find.textContaining('with cashback'), findsNothing);
  });

  testWidgets('recalculates an above-MOP amount and keeps it for Card checkout',
      (tester) async {
    final starts = <Map<String, dynamic>>[];
    final selections = <Map<String, dynamic>>[];
    Map<String, dynamic> latestQuote = _quote();
    await tester.pumpWidget(MaterialApp(
      home: MiniPosCheckoutPage(
        total: 1,
        items: const [
          {'imei': _imei, 'unit_price': 1},
        ],
        checkoutToken: 'checkout_token_123456789012345',
        requestPost: (path, body) async {
          if (path == 'minipos/emi/quotes/start') {
            starts.add(Map<String, dynamic>.from(body));
            final sellingPrice = body['selling_price_paise'] as int?;
            latestQuote = _quote()..['allow_mop_reduction'] = false;
            if (sellingPrice != null) {
              latestQuote['selling_price_paise'] = sellingPrice;
              for (final profile in (latestQuote['profiles'] as Map).values) {
                for (final offer in (profile as Map)['offers'] as List) {
                  offer['card_amount_before_dealer_cashback_paise'] =
                      sellingPrice;
                  offer['card_amount_paise'] = sellingPrice;
                  offer['gateway_amount_paise'] = sellingPrice;
                }
              }
            }
            return latestQuote;
          }
          if (path == 'minipos/emi/quotes/select') {
            selections.add(Map<String, dynamic>.from(body));
            return {
              'quote_token': 'above-mop-selected',
              'frozen': true,
              'selected_offer': ((latestQuote['profiles'] as Map)['corporate']
                  as Map)['offers'][0],
            };
          }
          fail('Unexpected POST $path');
        },
      ),
    ));

    await tester.pumpAndSettle();
    await _loadPaymentOptions(tester);
    final amountInput = find.byKey(const ValueKey('reduced-mop-input'));
    await _revealUp(tester, amountInput);
    await tester.enterText(amountInput, '52000');
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pumpAndSettle();

    expect(starts.last['selling_price_paise'], 5200000);
    expect(starts.last['dealer_cashback_paise'], 0);
    expect(tester.widget<TextField>(amountInput).controller!.text, '52000.00');
    await _revealUp(tester, _paymentModeLabel('Full Swipe'));
    await tester.tap(_paymentModeLabel('Full Swipe'));
    await tester.pumpAndSettle();
    await _reveal(
        tester, find.byKey(const ValueKey('use-estimate-corporate:card')));
    await tester.tap(find.byKey(const ValueKey('use-estimate-corporate:card')));
    await tester.pumpAndSettle();
    expect(selections, hasLength(1));
    expect(find.text('Order info'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
