import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/ui/minipos/minipos_interest_dialog.dart';
import 'package:waioz/utility/app_colors.dart';

void main() {
  const available = <String, dynamic>{
    'enabled': true,
    'vendor_status': 'not_submitted',
    'interest_response': null,
    'introduction_video_url': 'https://example.com/intro.mp4',
  };

  test('offer is shown again until the server records an answer', () {
    expect(
        shouldShowMiniPosInterest(status: available, customerId: 'customer-a'),
        isTrue);
    expect(
        shouldShowMiniPosInterest(status: available, customerId: 'customer-a'),
        isTrue);
    for (final response in ['yes', 'no']) {
      expect(
          shouldShowMiniPosInterest(
              status: {...available, 'interest_response': response},
              customerId: 'customer-a'),
          isFalse);
    }
    expect(
        shouldShowMiniPosInterest(
            status: {...available, 'vendor_status': 'pending_admin'},
            customerId: 'customer-a'),
        isTrue);
    expect(
        shouldShowMiniPosInterest(
            status: {...available, 'vendor_status': 'active'},
            customerId: 'customer-a'),
        isTrue);
    expect(
        shouldShowMiniPosInterest(
            status: {...available, 'introduction_video_url': ''},
            customerId: 'customer-a'),
        isFalse);
    expect(
        shouldShowMiniPosInterest(status: {
          ...available,
          'introduction_video_url': 'http://example.com/intro.mp4'
        }, customerId: 'customer-a'),
        isFalse);
    expect(
        shouldShowMiniPosInterest(status: available, customerId: ''), isFalse);
  });

  Future<void> openPrompt(
    WidgetTester tester, {
    required Future<void> Function(bool) onAnswer,
    Future<void> Function()? onViewIntro,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              barrierDismissible: false,
              builder: (_) => MiniPosInterestDialog(
                onAnswer: onAnswer,
                onViewIntro: onViewIntro,
              ),
            ),
            child: const Text('Open offer'),
          );
        }),
      ),
    ));
    await tester.tap(find.text('Open offer'));
    await tester.pumpAndSettle();
  }

  testWidgets('intro and barrier leave prompt open; Yes waits for server',
      (tester) async {
    final answer = Completer<void>();
    var introViews = 0;
    await openPrompt(tester,
        onAnswer: (_) => answer.future, onViewIntro: () async => introViews++);

    expect(tester.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor,
        Colors.white);
    expect(
        Theme.of(tester.element(find.text('View intro'))).colorScheme.primary,
        AppColors.primary);
    expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'No'))
            .style
            ?.foregroundColor
            ?.resolve({}),
        AppColors.primary);

    await tester.tap(find.text('View intro'));
    await tester.pumpAndSettle();
    expect(introViews, 1);
    expect(find.byType(MiniPosInterestDialog), findsOneWidget);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(find.byType(MiniPosInterestDialog), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(MiniPosInterestDialog), findsOneWidget);

    await tester.tap(find.text('Yes'));
    await tester.pump();
    expect(find.byType(MiniPosInterestDialog), findsOneWidget);
    expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'No'))
            .onPressed,
        isNull);
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.byType(MiniPosInterestDialog), findsNothing);
  });

  testWidgets('failed No stays open and can be retried', (tester) async {
    var calls = 0;
    await openPrompt(tester, onAnswer: (interested) async {
      expect(interested, isFalse);
      calls++;
      if (calls == 1) throw Exception('Network unavailable');
    });

    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(find.byType(MiniPosInterestDialog), findsOneWidget);
    expect(find.textContaining('Network unavailable'), findsOneWidget);

    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(MiniPosInterestDialog), findsNothing);
  });
}
