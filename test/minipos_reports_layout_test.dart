import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/ui/minipos/minipos_reports_page.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';

void main() {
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
            appBar: AppBar(title: const Text('EMI POS reports')),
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
