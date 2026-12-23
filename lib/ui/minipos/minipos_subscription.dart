import 'dart:async';

import 'package:flutter/material.dart';
import 'package:waioz/utility/app_colors.dart';

/// Server-authoritative EMI POS subscription summary returned by
/// `GET /minipos/status`. Missing data preserves the pre-subscription flow.
class MiniPosSubscriptionAccess {
  final bool configured;
  final bool accessAllowed;
  final String status;
  final String periodKind;
  final bool showCountdown;
  final DateTime? countdownTargetAt;
  final int feePaise;
  final int gstPaise;
  final int totalPaise;

  const MiniPosSubscriptionAccess({
    required this.configured,
    required this.accessAllowed,
    required this.status,
    required this.periodKind,
    required this.showCountdown,
    required this.countdownTargetAt,
    required this.feePaise,
    required this.gstPaise,
    required this.totalPaise,
  });

  const MiniPosSubscriptionAccess.unconfigured()
      : configured = false,
        accessAllowed = true,
        status = 'unconfigured',
        periodKind = '',
        showCountdown = false,
        countdownTargetAt = null,
        feePaise = 0,
        gstPaise = 0,
        totalPaise = 0;

  bool get blocked => configured && !accessAllowed;
  bool get canRenew =>
      configured &&
      accessAllowed &&
      (status == 'grace' || periodKind == 'grace');

  factory MiniPosSubscriptionAccess.fromStatus(Map<String, dynamic> value) {
    final raw = value['subscription'];
    if (raw is! Map) return const MiniPosSubscriptionAccess.unconfigured();
    final data = Map<String, dynamic>.from(raw);
    return MiniPosSubscriptionAccess(
      configured: true,
      accessAllowed: data['access_allowed'] != false,
      status: '${data['status'] ?? ''}'.trim().toLowerCase(),
      periodKind: '${data['period_kind'] ?? ''}'.trim().toLowerCase(),
      showCountdown: data['show_countdown'] == true,
      countdownTargetAt: _date(data['countdown_target_at']),
      feePaise: _integer(data['subscription_fee_paise']),
      gstPaise: _integer(data['gst_paise']),
      totalPaise: _integer(data['total_paise']),
    );
  }

  Duration? remaining(DateTime now) => countdownTargetAt?.difference(now);

  /// Honour the backend flag and additionally cap display to the final 48h.
  bool shouldShowTimer(DateTime now) {
    final value = remaining(now);
    return configured &&
        accessAllowed &&
        showCountdown &&
        value != null &&
        value > Duration.zero &&
        value <= const Duration(hours: 48);
  }

  String get timerPrefix => switch (periodKind) {
        'free' || 'trial' => 'Your free access ends in',
        'grace' => 'Payment due. Access ends in',
        _ => 'Your plan ends in',
      };

  static DateTime? _date(dynamic value) {
    if (value == null || '$value'.trim().isEmpty) return null;
    return DateTime.tryParse('$value')?.toLocal();
  }

  static int _integer(dynamic value) =>
      value is num ? value.round() : int.tryParse('$value') ?? 0;
}

class MiniPosSubscriptionCountdown extends StatefulWidget {
  final MiniPosSubscriptionAccess subscription;
  final DateTime Function() now;
  final VoidCallback? onExpired;
  const MiniPosSubscriptionCountdown({
    super.key,
    required this.subscription,
    this.now = DateTime.now,
    this.onExpired,
  });

  @override
  State<MiniPosSubscriptionCountdown> createState() =>
      _MiniPosSubscriptionCountdownState();
}

class _MiniPosSubscriptionCountdownState
    extends State<MiniPosSubscriptionCountdown> {
  Timer? _timer;
  bool _reportedExpired = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(covariant MiniPosSubscriptionCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subscription.countdownTargetAt !=
            widget.subscription.countdownTargetAt ||
        oldWidget.subscription.showCountdown !=
            widget.subscription.showCountdown) {
      _reportedExpired = false;
      _schedule();
    }
  }

  void _schedule() {
    _timer?.cancel();
    final now = widget.now();
    if (widget.subscription.shouldShowTimer(now)) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (!widget.subscription.shouldShowTimer(widget.now())) {
          _timer?.cancel();
          widget.onExpired?.call();
          return;
        }
        setState(() {});
      });
      return;
    }
    final target = widget.subscription.countdownTargetAt;
    if (!_reportedExpired &&
        widget.subscription.configured &&
        widget.subscription.accessAllowed &&
        widget.subscription.showCountdown &&
        target != null &&
        !target.isAfter(now)) {
      _reportedExpired = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onExpired?.call();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final remaining = widget.subscription.remaining(now);
    if (!widget.subscription.shouldShowTimer(now) || remaining == null) {
      return const SizedBox.shrink();
    }
    final hours = remaining.inHours;
    final minutes = remaining.inMinutes.remainder(60);
    final seconds = remaining.inSeconds.remainder(60);
    final timer = '${hours.toString().padLeft(2, '0')}:'
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Row(children: [
        Icon(Icons.schedule_rounded, color: AppColors.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text('${widget.subscription.timerPrefix} $timer',
              style: TextStyle(
                  color: AppColors.primary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700)),
        ),
      ]),
    );
  }
}

class MiniPosSubscriptionPaywall extends StatelessWidget {
  final MiniPosSubscriptionAccess subscription;
  final bool paying;
  final VoidCallback onPay;
  const MiniPosSubscriptionPaywall({
    super.key,
    required this.subscription,
    required this.paying,
    required this.onPay,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 28),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.25)),
              ),
              child: Column(children: [
                Container(
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                      color: AppColors.primary, shape: BoxShape.circle),
                  child: const Icon(Icons.lock_clock_outlined,
                      color: Colors.white, size: 28),
                ),
                const SizedBox(height: 16),
                Text('EZY EMI subscription expired',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700, color: AppColors.primary)),
                const SizedBox(height: 8),
                const Text(
                  'Renew your subscription to continue using EZY EMI.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF555555), height: 1.4),
                ),
                const SizedBox(height: 22),
                _SubscriptionAmountRow('Subscription', subscription.feePaise),
                const SizedBox(height: 8),
                _SubscriptionAmountRow('GST', subscription.gstPaise),
                const Divider(height: 24),
                _SubscriptionAmountRow('Total', subscription.totalPaise,
                    strong: true),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: paying ? null : onPay,
                    icon: paying
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.lock_outline_rounded),
                    label:
                        Text(paying ? 'Opening gateway…' : 'Pay subscription'),
                  ),
                ),
              ]),
            ),
          ],
        ),
      );
}

class _SubscriptionAmountRow extends StatelessWidget {
  final String label;
  final int amount;
  final bool strong;
  const _SubscriptionAmountRow(this.label, this.amount, {this.strong = false});

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(label)),
        Text('₹${(amount / 100).toStringAsFixed(2)}',
            style: TextStyle(fontWeight: strong ? FontWeight.w700 : null)),
      ]);
}
