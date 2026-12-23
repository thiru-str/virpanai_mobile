import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/ui/minipos/minipos_reports_page.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';

void main() {
  testWidgets('report summary separates direct and gateway payments',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: MiniPosReportSummary(summary: {
          'order_count': 1,
          'units': 1,
          'customer_paid_paise': 3300000,
          'direct_payment_paise': 800000,
          'gateway_paid_paise': 2500000,
          'shopkeeper_payout_paise': 2900000,
          'cashback_paise': 0,
        }),
      ),
    ));
    expect(find.text('Received directly'), findsOneWidget);
    expect(find.text('Gateway payments'), findsOneWidget);
    expect(find.text('₹8,000.00'), findsOneWidget);
    expect(find.text('₹25,000.00'), findsOneWidget);
  });

  for (final size in const [
    Size(280, 640),
    Size(320, 568),
    Size(393, 852),
    Size(800, 360),
  ]) {
    for (final scale in const [1.0, 1.6, 2.0]) {
      testWidgets(
          'report summary ${size.width}x${size.height} text=$scale has no overflow',
          (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(fontFamily: 'Poppins'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: MiniPosScaffold(
            appBar: AppBar(title: const Text('EZY EMI reports')),
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: const [
                MiniPosReportSummary(summary: {
                  'order_count': 12,
                  'units': 12,
                  'customer_paid_paise': 12345600,
                  'shopkeeper_payout_paise': 11234500,
                  'cashback_paise': 50000,
                }),
              ],
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final label in [
          'Orders / units',
          'Customer payments',
          'Final payout',
          'Cashback'
        ]) {
          expect(find.text(label), findsOneWidget);
        }
      });
    }
  }
}
