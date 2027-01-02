import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/ui/minipos/minipos_sales_page.dart';

void main() {
  testWidgets('EZY Sales keeps orders and invoices under allocation details',
      (tester) async {
    final requests = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: MiniPosSalesPage(
        requestGet: (path, query) async {
          requests.add(path);
          expect(query, {'limit': 1, 'offset': 0});
          return {
            'summary': {
              'order_count': 1,
              'customer_paid_paise': 3500000,
              'direct_payment_paise': 800000,
              'gateway_paid_paise': 2700000,
              'shopkeeper_payout_paise': 3000000,
            },
            'rows': [
              {'display_id': 42, 'split_status': 'completed'}
            ],
          };
        },
        ordersBody: const Center(child: Text('Order list content')),
        invoicesBody: const Center(child: Text('Invoice list content')),
      ),
    ));
    await tester.pumpAndSettle();

    expect(requests, ['minipos/reports/orders']);
    expect(find.text('Allocation details'), findsOneWidget);
    expect(find.text('Customer payments'), findsOneWidget);
    expect(find.text('Received directly'), findsOneWidget);
    expect(find.text('Quoted shopkeeper receipt'), findsOneWidget);
    expect(find.textContaining('Latest order #42'), findsOneWidget);
    expect(find.text('Order list content'), findsOneWidget);

    await tester.tap(find.text('GST Invoices'));
    await tester.pumpAndSettle();
    expect(find.text('Invoice list content'), findsOneWidget);
  });
}
