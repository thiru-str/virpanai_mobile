import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/api/minipos_service.dart';
import 'package:waioz/ui/minipos/minipos_direct_sales_page.dart';

void main() {
  Map<String, dynamic> quoteResponse() => {
        'quote': {
          'quote_token': 'direct_quote_token_1234567890',
          'expires_at': '2026-12-23T12:30:00.000Z',
          'currency_code': 'inr',
          'customer_amount_paise': 100000,
          'gateway_charge_paise': 2500,
          'platform_fee_excluding_gst_paise': 20000,
          'platform_fee_gst_paise': 3600,
          'platform_fee_including_gst_paise': 23600,
          'estimated_vendor_payout_paise': 73900,
        },
      };

  Future<void> pumpPage(
    WidgetTester tester, {
    required Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)
        post,
    Future<Map<String, dynamic>> Function(String)? get,
    MiniPosDirectSaleCashfreeLauncher? launcher,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: MiniPosDirectSalesPage(
        requestPost: post,
        requestGet: get,
        cashfreeLauncher: launcher,
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('dashboard entry uses an amount sheet and returns a frozen draft',
      (tester) async {
    MiniPosDirectSaleDraft? draft;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        return Scaffold(
          body: FilledButton(
            onPressed: () async {
              draft = await showMiniPosDirectSaleAmountSheet(
                context,
                requestPost: (path, body) async => quoteResponse(),
              );
            },
            child: const Text('Direct Sales'),
          ),
        );
      }),
    ));

    await tester.tap(find.text('Direct Sales'));
    await tester.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('direct-sale-sheet-amount')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('direct-sale-sheet-continue')));
    await tester.pump();
    expect(find.text('Enter a valid amount to pay.'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('direct-sale-sheet-amount')), '1000');
    await tester.tap(find.byKey(const ValueKey('direct-sale-sheet-continue')));
    await tester.pumpAndSettle();

    expect(draft?.quote['quote_token'], 'direct_quote_token_1234567890');
    expect(draft?.checkoutToken, matches(RegExp(r'^[A-Za-z0-9_-]{24,64}$')));
    expect(
        find.byKey(const ValueKey('direct-sale-sheet-amount')), findsNothing);
  });

  testWidgets('validates amount before requesting a direct-sale quote',
      (tester) async {
    var requests = 0;
    await pumpPage(tester, post: (path, body) async {
      requests++;
      return quoteResponse();
    });

    await tester.tap(find.byKey(const ValueKey('direct-sale-continue')));
    await tester.pump();

    expect(find.text('Enter a valid amount to pay.'), findsOneWidget);
    expect(requests, 0);
    expect(find.text('EZY Card Swipe'), findsWidgets);
  });

  testWidgets('back from a dashboard draft returns to the dashboard',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        return Scaffold(
          body: FilledButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => MiniPosDirectSalesPage(
                  initialDraft: MiniPosDirectSaleDraft(
                    quote: Map<String, dynamic>.from(
                        quoteResponse()['quote'] as Map),
                    checkoutToken: 'stable_direct_checkout_token_123',
                  ),
                  requestPost: (path, body) async => <String, dynamic>{},
                ),
              ),
            ),
            child: const Text('Dashboard'),
          ),
        );
      }),
    ));
    await tester.tap(find.text('Dashboard'));
    await tester.pumpAndSettle();
    expect(find.text('Order info'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('direct-sale-back')));
    // The Cashfree SDK installs a platform callback that can keep the test
    // binding scheduled even after this route is gone. Bound the route
    // transition explicitly instead of waiting for every platform timer.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Dashboard'), findsOneWidget);
    expect(find.byKey(const ValueKey('direct-sale-amount')), findsNothing);
  });

  testWidgets('breakdown is server priced and never exposes cost or profit',
      (tester) async {
    Map<String, dynamic>? requestBody;
    await pumpPage(tester, post: (path, body) async {
      expect(path, 'minipos/direct-sales/quote');
      requestBody = body;
      return quoteResponse();
    });
    await tester.enterText(
        find.byKey(const ValueKey('direct-sale-amount')), '1000');
    await tester.tap(find.byKey(const ValueKey('direct-sale-info')));
    await tester.pumpAndSettle();

    expect(requestBody, {'amount_paise': 100000});
    expect(find.text('Payment summary'), findsOneWidget);
    expect(find.text('Amount to pay'), findsWidgets);
    expect(find.byKey(const ValueKey('direct-sale-customer_amount_paise')),
        findsOneWidget);
    expect(find.text('Convenience fee'), findsOneWidget);
    expect(find.text('Platform fee (inclusive GST)'), findsOneWidget);
    expect(find.text('GST on platform fee'), findsNothing);
    expect(find.text('Approximate shopkeeper payout'), findsOneWidget);
    expect(find.textContaining('Purchase cost'), findsNothing);
    expect(find.textContaining('profit', findRichText: true), findsNothing);
    expect(find.textContaining('margin', findRichText: true), findsNothing);
  });

  testWidgets('continues to order info and sends only direct-sale fields',
      (tester) async {
    final calls = <(String, Map<String, dynamic>)>[];
    final launches = <List<String>>[];
    await pumpPage(
      tester,
      post: (path, body) async {
        calls.add((path, Map<String, dynamic>.from(body)));
        if (path == 'minipos/direct-sales/quote') return quoteResponse();
        if (path == 'minipos/direct-sales/checkout') {
          return {
            'order': {'id': 'order_direct_1'},
            'payment': {
              'cashfree_order_id': 'cf_direct_1',
              'payment_session_id': 'session_direct_1',
              'environment': 'sandbox',
            },
          };
        }
        throw StateError('Unexpected $path');
      },
      launcher: (order, session, environment) async {
        launches.add([order, session, environment]);
      },
    );

    await tester.enterText(
        find.byKey(const ValueKey('direct-sale-amount')), '1000.00');
    await tester.tap(find.byKey(const ValueKey('direct-sale-continue')));
    await tester.pumpAndSettle();
    expect(find.text('Order info'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('direct-sale-phone')), '9876543210');
    await tester.enterText(
        find.byKey(const ValueKey('direct-sale-invoice')), 'INV-25');
    await tester.enterText(
        find.byKey(const ValueKey('direct-sale-remarks')), 'Counter sale');
    await tester.tap(find.byKey(const ValueKey('direct-sale-pay')));
    await tester.pumpAndSettle();

    final checkout =
        calls.singleWhere((call) => call.$1 == 'minipos/direct-sales/checkout');
    expect(checkout.$2['quote_token'], 'direct_quote_token_1234567890');
    expect('${checkout.$2['checkout_token']}',
        matches(RegExp(r'^[A-Za-z0-9_-]{24,64}$')));
    expect(checkout.$2['phone'], '9876543210');
    expect(checkout.$2['invoice_no'], 'INV-25');
    expect(checkout.$2['remarks'], 'Counter sale');
    expect(checkout.$2.containsKey('imei'), isFalse);
    expect(checkout.$2.containsKey('items'), isFalse);
    expect(launches, [
      ['cf_direct_1', 'session_direct_1', 'sandbox']
    ]);
    expect(find.text('Retry gateway checkout'), findsOneWidget);
  });

  testWidgets('pending direct-sale checkout can be cancelled', (tester) async {
    final paths = <String>[];
    await pumpPage(
      tester,
      post: (path, body) async {
        paths.add(path);
        if (path == 'minipos/direct-sales/quote') return quoteResponse();
        if (path == 'minipos/direct-sales/checkout') {
          return {
            'order': {'id': 'order_direct_2'},
            'payment': {
              'cashfree_order_id': 'cf_direct_2',
              'payment_session_id': 'session_direct_2',
              'environment': 'production',
            },
          };
        }
        if (path == 'minipos/payments/order_direct_2/cancel') {
          return {
            'order_status': 'cancelled',
            'payment_status': 'cancelled',
          };
        }
        throw StateError('Unexpected $path');
      },
      launcher: (_, __, ___) async {},
    );
    await tester.enterText(
        find.byKey(const ValueKey('direct-sale-amount')), '1000');
    await tester.tap(find.byKey(const ValueKey('direct-sale-continue')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('direct-sale-phone')), '9876543210');
    await tester.tap(find.byKey(const ValueKey('direct-sale-pay')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('direct-sale-cancel-payment')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel attempt'));
    await tester.pumpAndSettle();

    expect(paths, contains('minipos/payments/order_direct_2/cancel'));
    expect(find.byKey(const ValueKey('direct-sale-amount')), findsOneWidget);
    expect(find.text('Continue to Payment'), findsNothing);
  });

  testWidgets('quote errors stay in direct sales and can be retried',
      (tester) async {
    var attempts = 0;
    await pumpPage(tester, post: (path, body) async {
      attempts++;
      if (attempts == 1) {
        throw const MiniPosException(
            'Direct sales are temporarily unavailable.');
      }
      return quoteResponse();
    });
    await tester.enterText(
        find.byKey(const ValueKey('direct-sale-amount')), '500');
    await tester.tap(find.byKey(const ValueKey('direct-sale-continue')));
    await tester.pumpAndSettle();
    expect(
        find.text('Direct sales are temporarily unavailable.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('direct-sale-continue')));
    await tester.pumpAndSettle();
    expect(find.text('Order info'), findsOneWidget);
    expect(attempts, 2);
  });
}
