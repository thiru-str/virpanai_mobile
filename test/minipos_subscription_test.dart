import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:waioz/ui/minipos/minipos_page.dart';
import 'package:waioz/ui/minipos/minipos_subscription.dart';

Map<String, dynamic> subscriptionStatus({
  bool allowed = true,
  bool showCountdown = false,
  String periodKind = 'plan',
  String? target,
}) =>
    {
      'enabled': true,
      'vendor_status': 'active',
      'can_checkout': allowed,
      'subscription': {
        'status': allowed ? 'active' : 'expired',
        'access_allowed': allowed,
        'period_kind': periodKind,
        'show_countdown': showCountdown,
        'countdown_target_at': target,
        'subscription_fee_paise': 10000,
        'gst_bps': 1800,
        'gst_paise': 1800,
        'total_paise': 11800,
      },
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('missing subscription contract preserves existing access', () {
    final value = MiniPosSubscriptionAccess.fromStatus(
        {'enabled': true, 'can_checkout': true});
    expect(value.configured, isFalse);
    expect(value.blocked, isFalse);
    expect(value.shouldShowTimer(DateTime(2026)), isFalse);
  });

  test('timer is limited to backend-approved final 48 hours', () {
    final now = DateTime.parse('2026-12-16T10:00:00+05:30').toLocal();
    MiniPosSubscriptionAccess parse(Duration remaining,
            {bool enabled = true}) =>
        MiniPosSubscriptionAccess.fromStatus(subscriptionStatus(
          showCountdown: enabled,
          periodKind: 'free',
          target: now.add(remaining).toIso8601String(),
        ));

    expect(parse(const Duration(hours: 47, minutes: 59)).shouldShowTimer(now),
        isTrue);
    expect(parse(const Duration(hours: 49)).shouldShowTimer(now), isFalse);
    expect(
        parse(const Duration(hours: 24), enabled: false).shouldShowTimer(now),
        isFalse);
    expect(parse(const Duration(seconds: -1)).shouldShowTimer(now), isFalse);
  });

  testWidgets('countdown uses the period-specific wording', (tester) async {
    final now = DateTime.parse('2026-12-16T10:00:00+05:30').toLocal();
    final subscription = MiniPosSubscriptionAccess.fromStatus(
        subscriptionStatus(
            showCountdown: true,
            periodKind: 'free',
            target: now.add(const Duration(hours: 36)).toIso8601String()));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MiniPosSubscriptionCountdown(
            subscription: subscription, now: () => now),
      ),
    ));
    expect(find.text('Your free access ends in 36:00:00'), findsOneWidget);
  });

  testWidgets('countdown refreshes access when it expires', (tester) async {
    var now = DateTime.parse('2026-12-16T10:00:00+05:30').toLocal();
    var expiries = 0;
    final subscription = MiniPosSubscriptionAccess.fromStatus(
        subscriptionStatus(
            showCountdown: true,
            target: now.add(const Duration(seconds: 1)).toIso8601String()));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MiniPosSubscriptionCountdown(
          subscription: subscription,
          now: () => now,
          onExpired: () => expiries++,
        ),
      ),
    ));
    expect(find.textContaining('Your plan ends in'), findsOneWidget);
    now = now.add(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(expiries, 1);
  });

  testWidgets('elapsed cached countdown refreshes access after first frame',
      (tester) async {
    final now = DateTime.parse('2026-12-16T10:00:00+05:30').toLocal();
    var expiries = 0;
    final subscription = MiniPosSubscriptionAccess.fromStatus(
        subscriptionStatus(
            showCountdown: true,
            target:
                now.subtract(const Duration(seconds: 1)).toIso8601String()));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MiniPosSubscriptionCountdown(
          subscription: subscription,
          now: () => now,
          onExpired: () => expiries++,
        ),
      ),
    ));
    await tester.pump();

    expect(expiries, 1);
    expect(find.textContaining('Your plan ends in'), findsNothing);
  });

  testWidgets('expired dashboard only offers subscription payment',
      (tester) async {
    final status = subscriptionStatus(allowed: false);
    String? postedPath;
    String? launchedOrder;

    await tester.pumpWidget(MaterialApp(
      home: MiniPosPage(
        initialStatus: status,
        statusLoader: (_) async => status,
        requestPost: (path, _) async {
          postedPath = path;
          return {
            'subscription_payment_id': 'sub_1',
            'cashfree_order_id': 'SUB_1',
            'payment_session_id': 'session_1',
            'environment': 'sandbox',
          };
        },
        subscriptionCashfreeLauncher: (order, _, __) async {
          launchedOrder = order;
        },
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('EMI POS subscription expired'), findsOneWidget);
    expect(find.text('Orders'), findsNothing);
    expect(find.text('Subscription'), findsOneWidget);
    expect(find.text('₹100.00'), findsOneWidget);
    expect(find.text('GST'), findsOneWidget);
    expect(find.text('₹18.00'), findsOneWidget);
    expect(find.text('₹118.00'), findsOneWidget);

    await tester.tap(find.text('Pay subscription'));
    await tester.pumpAndSettle();
    expect(postedPath, 'minipos/subscription/checkout');
    expect(launchedOrder, 'SUB_1');
  });

  testWidgets(
      'already-paid checkout refreshes access without reopening gateway',
      (tester) async {
    final blocked = subscriptionStatus(allowed: false);
    final active = subscriptionStatus();
    var statusLoads = 0;
    var gatewayLaunches = 0;

    await tester.pumpWidget(MaterialApp(
      home: MiniPosPage(
        initialStatus: blocked,
        statusLoader: (_) async {
          statusLoads++;
          return statusLoads > 1 ? active : blocked;
        },
        requestPost: (_, __) async => {
          'paid': true,
          'subscription': active['subscription'],
        },
        subscriptionCashfreeLauncher: (_, __, ___) async => gatewayLaunches++,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pay subscription'));
    await tester.pumpAndSettle();

    expect(gatewayLaunches, 0);
    expect(find.text('EMI POS subscription expired'), findsNothing);
    expect(find.text('Quick Actions'), findsOneWidget);
  });

  testWidgets('grace dashboard offers renewal without blocking EMI POS',
      (tester) async {
    final status = subscriptionStatus(
      periodKind: 'grace',
      showCountdown: false,
    );
    var gatewayLaunches = 0;

    await tester.pumpWidget(MaterialApp(
      home: MiniPosPage(
        initialStatus: status,
        statusLoader: (_) async => status,
        requestPost: (_, __) async => {
          'subscription_order_id': 'MPSUB_1',
          'cashfree_order_id': 'MPSUB_1',
          'payment_session_id': 'session_1',
          'environment': 'sandbox',
        },
        subscriptionCashfreeLauncher: (_, __, ___) async => gatewayLaunches++,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Renew subscription'), findsOneWidget);
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.text('EMI POS subscription expired'), findsNothing);
    expect(find.textContaining('Access ends in'), findsNothing);

    await tester.tap(find.text('Renew subscription'));
    await tester.pumpAndSettle();
    expect(gatewayLaunches, 1);
  });

  testWidgets('active paid and trial dashboards do not offer early renewal',
      (tester) async {
    for (final period in ['plan', 'free']) {
      final status = subscriptionStatus(periodKind: period);
      await tester.pumpWidget(MaterialApp(
        home: MiniPosPage(
          key: ValueKey(period),
          initialStatus: status,
          statusLoader: (_) async => status,
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Renew subscription'), findsNothing);
    }
  });

  testWidgets('grace renewal is disabled while checkout is being created',
      (tester) async {
    final status = subscriptionStatus(periodKind: 'grace');
    final checkout = Completer<Map<String, dynamic>>();

    await tester.pumpWidget(MaterialApp(
      home: MiniPosPage(
        initialStatus: status,
        statusLoader: (_) async => status,
        requestPost: (_, __) => checkout.future,
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Renew subscription'));
    await tester.pump();

    expect(find.text('Opening gateway…'), findsOneWidget);
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);

    checkout.completeError(Exception('test checkout stopped'));
    await tester.pumpAndSettle();
  });

  testWidgets('terminated subscription payment is cleared for a fresh retry',
      (tester) async {
    final status = subscriptionStatus(allowed: false);
    var statusChecks = 0;

    await tester.pumpWidget(MaterialApp(
      home: MiniPosPage(
        initialStatus: status,
        statusLoader: (_) async => status,
        requestPost: (_, __) async => {
          'subscription_order_id': 'MPSUB_TERMINATED',
          'cashfree_order_id': 'MPSUB_TERMINATED',
          'payment_session_id': 'session_terminated',
          'environment': 'sandbox',
        },
        requestGet: (_) async {
          statusChecks++;
          return {'paid': false, 'status': 'TERMINATED'};
        },
        subscriptionCashfreeLauncher: (_, __, ___) async {},
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pay subscription'));
    await tester.pumpAndSettle();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(statusChecks, 1);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(statusChecks, 1,
        reason: 'the terminated payment must not be verified again');
    expect(find.text('Pay subscription'), findsOneWidget);
  });

  testWidgets('connected vendor can open scanner after refreshed status check',
      (tester) async {
    final active = subscriptionStatus();
    var scans = 0;

    await tester.pumpWidget(MaterialApp(
      home: MiniPosPage(
        initialStatus: active,
        statusLoader: (_) async => active,
        scanLauncher: () async => scans++,
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Scan product IMEI'));
    await tester.pumpAndSettle();

    expect(scans, 1);
    expect(
        find.text('Connect your vendor account to use EMI POS.'), findsNothing);
  });
}
