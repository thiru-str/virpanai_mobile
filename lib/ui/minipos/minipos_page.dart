import 'dart:async';

import 'package:waioz/ui/minipos/minipos_scan_flow.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cashfree_pg_sdk/api/cferrorresponse/cferrorresponse.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpayment/cfwebcheckoutpayment.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpaymentgateway/cfpaymentgatewayservice.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfsession/cfsession.dart';
import 'package:flutter_cashfree_pg_sdk/utils/cfenums.dart';
import 'package:flutter_cashfree_pg_sdk/utils/cfexceptions.dart';
import 'package:waioz/api/minipos_service.dart';
import 'package:waioz/ui/minipos/minipos_cart_page.dart';
import 'package:waioz/ui/minipos/minipos_direct_sales_page.dart';
import 'package:waioz/ui/minipos/minipos_interest_dialog.dart';
import 'package:waioz/ui/minipos/minipos_reports_page.dart';
import 'package:waioz/ui/minipos/minipos_sales_page.dart';
import 'package:waioz/ui/minipos/minipos_settings_page.dart';
import 'package:waioz/ui/minipos/minipos_subscription.dart';
import 'package:waioz/ui/minipos/minipos_temp_cart.dart';
import 'package:waioz/ui/minipos/minipos_vendor_page.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';
import 'package:waioz/utility/app_colors.dart';

/// MiniPOS home: vendor connection status and quick actions.
typedef MiniPosSubscriptionCashfreeLauncher = Future<void> Function(
  String orderId,
  String paymentSessionId,
  String environment,
);

class MiniPosPage extends StatefulWidget {
  /// Called by the back arrow when the page is shown inside the bottom-nav shell.
  final VoidCallback? onBack;
  final Map<String, dynamic>? initialStatus;
  final Future<Map<String, dynamic>> Function(bool forceRefresh)? statusLoader;
  final Future<Map<String, dynamic>> Function(
      String path, Map<String, dynamic> data)? requestPost;
  final Future<Map<String, dynamic>> Function(String path)? requestGet;
  final MiniPosSubscriptionCashfreeLauncher? subscriptionCashfreeLauncher;
  final Future<void> Function()? scanLauncher;
  final DateTime Function() now;
  const MiniPosPage({
    super.key,
    this.onBack,
    this.initialStatus,
    this.statusLoader,
    this.requestPost,
    this.requestGet,
    this.subscriptionCashfreeLauncher,
    this.scanLauncher,
    this.now = DateTime.now,
  });
  @override
  State<MiniPosPage> createState() => _MiniPosPageState();
}

class _MiniPosPageState extends State<MiniPosPage> with WidgetsBindingObserver {
  final _api = MiniPosService.instance;
  final _cashfree = CFPaymentGatewayService();
  bool _loading = true;
  bool _scanning = false;
  bool _checkingConnection = false;
  bool _canCheckout = false;
  bool _payingSubscription = false;
  bool _verifyingSubscription = false;
  MiniPosSubscriptionAccess _subscription =
      const MiniPosSubscriptionAccess.unconfigured();
  String? _subscriptionPaymentId;
  String? _subscriptionCashfreeOrderId;
  String? _subscriptionPaymentSessionId;
  String _subscriptionPaymentEnvironment = 'sandbox';

  bool get _hasSalesAccess =>
      _connected && _canCheckout && !_subscription.blocked && _error == null;

  bool get _salesEnabled =>
      _hasSalesAccess && !_loading && !_checkingConnection && !_scanning;
  String? _error;
  String _vendorStatus = 'not_submitted';
  String _tutorialVideoUrl = '';
  bool _interestLead = false;
  bool _connected = false;
  int _cartCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cashfree.setCallback(
        _subscriptionCashfreeSuccess, _subscriptionCashfreeFailure);
    final initialStatus = widget.initialStatus;
    if (initialStatus != null && initialStatus['enabled'] == true) {
      // The account binding below owns the cart count; do not briefly expose
      // an in-memory cart left by a previously signed-in account.
      _applyStatus(initialStatus, includeCartCount: false);
      _loading = false;
    }
    _load(showLoader: initialStatus == null);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _subscriptionPaymentId != null &&
        !_verifyingSubscription) {
      _cashfree.setCallback(
          _subscriptionCashfreeSuccess, _subscriptionCashfreeFailure);
      unawaited(_verifySubscriptionPayment(silent: true));
    }
  }

  void _applyStatus(
    Map<String, dynamic> status, {
    bool includeCartCount = true,
  }) {
    _vendorStatus = '${status['vendor_status'] ?? 'not_submitted'}';
    _tutorialVideoUrl = '${status['tutorial_video_url'] ?? ''}'.trim();
    _interestLead = _vendorStatus == 'pending_admin' &&
        status['vendor_interest_source'] == 'home_prompt';
    _subscription = MiniPosSubscriptionAccess.fromStatus(status);
    _canCheckout = status['can_checkout'] == true;
    _connected = _vendorStatus == 'active' || _canCheckout;
    if (!_connected) {
      MiniPosTempCart.instance.clear();
      _cartCount = 0;
      return;
    }
    MiniPosTempCart.instance.setPlatformFee(
        int.tryParse('${status['platform_fee_paise'] ?? 0}') ?? 0);
    _cartCount = includeCartCount ? MiniPosTempCart.instance.itemCount : 0;
  }

  Future<Map<String, dynamic>> _status(bool forceRefresh) =>
      widget.statusLoader?.call(forceRefresh) ??
      _api.getMiniPosStatus(forceRefresh: forceRefresh);

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> data) =>
      widget.requestPost?.call(path, data) ?? _api.post(path, data);

  Future<Map<String, dynamic>> _get(String path) =>
      widget.requestGet?.call(path) ?? _api.get(path);

  Future<void> _load({
    bool forceRefresh = false,
    bool showLoader = true,
  }) async {
    if (showLoader) {
      setState(() {
        _loading = true;
        _error = null;
        _connected = false;
        _cartCount = 0;
      });
    }
    try {
      await MiniPosTempCart.instance.bindToCurrentAccount();
      final status = await _status(forceRefresh);
      if (status['enabled'] != true) {
        MiniPosTempCart.instance.clear();
        throw const MiniPosException('EZY EMI is not enabled');
      }
      if (!mounted) return;
      setState(() => _applyStatus(status));
    } catch (e) {
      if (mounted && showLoader) {
        setState(() => _error = e.toString());
      } else {
        debugPrint('[EMI POS home] Background status refresh failed: $e');
      }
    } finally {
      if (mounted && showLoader) setState(() => _loading = false);
    }
  }

  Future<bool> _canProceed() async {
    if (!_salesEnabled) return false;
    setState(() => _checkingConnection = true);
    try {
      final status = await _status(true);
      if (!mounted) return false;
      setState(() => _applyStatus(status));
      if (_subscription.blocked) {
        miniPosMessage(context, 'Renew your subscription to use EZY EMI.');
        return false;
      }
      // `_checkingConnection` is intentionally true at this point. Checking
      // `_salesEnabled` here would therefore reject a connected vendor every
      // time. Validate the refreshed account/access state without transient UI
      // busy flags.
      if (!_hasSalesAccess) {
        miniPosMessage(context, 'Connect your vendor account to use EZY EMI.');
        return false;
      }
      return true;
    } catch (e) {
      if (mounted) {
        miniPosMessage(context, e);
        await _load();
      }
      return false;
    } finally {
      if (mounted) setState(() => _checkingConnection = false);
    }
  }

  Future<void> _openSales(Widget page) async {
    if (await _canProceed() && mounted) await _open(page);
  }

  Future<void> _openDirectSales() async {
    if (!await _canProceed() || !mounted) return;
    final draft = await showMiniPosDirectSaleAmountSheet(
      context,
      requestPost: widget.requestPost,
    );
    if (draft == null || !mounted) return;
    await _open(MiniPosDirectSalesPage(
      initialDraft: draft,
      requestPost: widget.requestPost,
      requestGet: widget.requestGet,
    ));
  }

  Future<void> _scan() async {
    if (_scanning || !await _canProceed() || !mounted) return;
    setState(() => _scanning = true);
    try {
      if (widget.scanLauncher != null) {
        await widget.scanLauncher!();
        return;
      }
      await MiniPosTempCart.instance.bindToCurrentAccount();
      if (!mounted) return;
      if (MiniPosTempCart.instance.itemCount > 0) {
        await _open(const MiniPosCartPage());
        return;
      }
      final cart = await scanMiniPosPhone(context);
      if (!mounted || cart == null) return;
      await _open(const MiniPosCartPage());
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    // Keep the dashboard visible while refreshing changed status/cart data.
    if (mounted) {
      _load(forceRefresh: true, showLoader: false);
    }
  }

  Future<void> _watchTutorial() async {
    final uri = Uri.tryParse(_tutorialVideoUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return;
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => MiniPosVideoPage(
        url: uri.toString(),
        title: 'Tutorial video',
        autoPlay: true,
      ),
    ));
  }

  Future<void> _paySubscription() async {
    if (_payingSubscription || _verifyingSubscription) return;
    setState(() => _payingSubscription = true);
    try {
      _cashfree.setCallback(
          _subscriptionCashfreeSuccess, _subscriptionCashfreeFailure);
      final data = await _post('minipos/subscription/checkout', const {});
      if (data['paid'] == true) {
        _clearSubscriptionPayment();
        _api.clearMiniPosStatusCache();
        await _load(forceRefresh: true, showLoader: false);
        if (mounted) miniPosMessage(context, 'Subscription activated.');
        return;
      }
      final payment = data['payment'] is Map
          ? Map<String, dynamic>.from(data['payment'] as Map)
          : data;
      _subscriptionPaymentId =
          '${payment['subscription_order_id'] ?? payment['subscription_payment_id'] ?? payment['id'] ?? ''}'
              .trim();
      _subscriptionCashfreeOrderId =
          '${payment['cashfree_order_id'] ?? payment['order_id'] ?? ''}'.trim();
      _subscriptionPaymentSessionId =
          '${payment['payment_session_id'] ?? data['payment_session_id'] ?? ''}'
              .trim();
      _subscriptionPaymentEnvironment =
          '${payment['environment'] ?? data['environment'] ?? 'sandbox'}';
      if (_subscriptionPaymentId!.isEmpty ||
          _subscriptionCashfreeOrderId!.isEmpty ||
          _subscriptionPaymentSessionId!.isEmpty) {
        throw const MiniPosException(
            'Subscription payment session is incomplete.');
      }
      await _openSubscriptionCheckout();
    } catch (error) {
      if (mounted) miniPosMessage(context, error);
    } finally {
      if (mounted) setState(() => _payingSubscription = false);
    }
  }

  Future<void> _openSubscriptionCheckout() async {
    final orderId = _subscriptionCashfreeOrderId;
    final sessionId = _subscriptionPaymentSessionId;
    if (orderId == null || sessionId == null) return;
    final launcher = widget.subscriptionCashfreeLauncher;
    if (launcher != null) {
      await launcher(orderId, sessionId, _subscriptionPaymentEnvironment);
      return;
    }
    try {
      final session = CFSessionBuilder()
          .setEnvironment(_subscriptionPaymentEnvironment == 'production'
              ? CFEnvironment.PRODUCTION
              : CFEnvironment.SANDBOX)
          .setOrderId(orderId)
          .setPaymentSessionId(sessionId)
          .build();
      _cashfree
          .doPayment(CFWebCheckoutPaymentBuilder().setSession(session).build());
    } on CFException catch (error) {
      throw MiniPosException(error.message);
    }
  }

  void _subscriptionCashfreeSuccess(String orderId) {
    if (orderId != _subscriptionCashfreeOrderId) {
      if (mounted) {
        miniPosMessage(context,
            'The gateway returned a different subscription payment. Please try again.');
      }
      return;
    }
    unawaited(_verifySubscriptionPayment());
  }

  void _subscriptionCashfreeFailure(CFErrorResponse error, String orderId) {
    final reportedOrder = orderId.isNotEmpty && orderId != 'order_id_not_found';
    if (reportedOrder && orderId != _subscriptionCashfreeOrderId) return;
    // The SDK can fail locally after the provider captured payment. Always ask
    // the backend before telling the vendor that payment was not completed.
    unawaited(_verifySubscriptionPayment());
  }

  void _clearSubscriptionPayment() {
    _subscriptionPaymentId = null;
    _subscriptionCashfreeOrderId = null;
    _subscriptionPaymentSessionId = null;
  }

  Future<void> _verifySubscriptionPayment({bool silent = false}) async {
    final paymentId = _subscriptionPaymentId;
    if (_verifyingSubscription || paymentId == null || paymentId.isEmpty) {
      return;
    }
    setState(() => _verifyingSubscription = true);
    try {
      final data = await _get(
          'minipos/subscription/payments/${Uri.encodeComponent(paymentId)}/status');
      final payment = data['payment'] is Map
          ? Map<String, dynamic>.from(data['payment'] as Map)
          : const <String, dynamic>{};
      final status =
          '${data['status'] ?? payment['status'] ?? ''}'.trim().toLowerCase();
      if (data['paid'] == true || status == 'paid' || status == 'success') {
        _clearSubscriptionPayment();
        _api.clearMiniPosStatusCache();
        await _load(forceRefresh: true, showLoader: false);
        if (mounted) miniPosMessage(context, 'Subscription activated.');
      } else if ({'failed', 'expired', 'terminated', 'cancelled', 'canceled'}
          .contains(status)) {
        _clearSubscriptionPayment();
        if (!silent && mounted) {
          miniPosMessage(context,
              'Subscription payment failed or expired. Please try again.');
        }
      } else if ({'pending', 'open', 'created', 'active'}.contains(status)) {
        if (!silent && mounted) {
          miniPosMessage(context,
              'Subscription payment is still pending. Complete it in the gateway and try again.');
        }
      } else if (!silent && mounted) {
        miniPosMessage(context,
            'Unable to confirm the subscription payment. Please try again.');
      }
    } catch (error) {
      if (!silent && mounted) miniPosMessage(context, error);
    } finally {
      if (mounted) setState(() => _verifyingSubscription = false);
    }
  }

  void _back() {
    // Read onBack at tap time; a callback captured at build time can be stale.
    final onBack = widget.onBack;
    if (onBack != null) {
      onBack();
    } else {
      Navigator.maybePop(context);
    }
  }

  @override
  Widget build(BuildContext context) => MiniPosScaffold(
        appBar: AppBar(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            systemOverlayStyle: SystemUiOverlayStyle.light,
            leading: IconButton(
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back),
                onPressed: _back),
            title: const Text('GWM EZY POS',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w700)),
            actions: [
              if (_salesEnabled) ...[
                IconButton(
                    tooltip: 'Scan product IMEI',
                    onPressed: !_salesEnabled || _scanning ? null : _scan,
                    icon: const Icon(Icons.qr_code_scanner)),
                Badge(
                    isLabelVisible: _cartCount > 0,
                    label: Text('$_cartCount'),
                    child: IconButton(
                        tooltip: 'EZY POS cart',
                        onPressed: _salesEnabled
                            ? () => _openSales(const MiniPosCartPage())
                            : null,
                        icon: const Icon(Icons.shopping_cart_outlined))),
                const SizedBox(width: 8),
              ],
            ]),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? MiniPosUnavailable(
                    message: _error!,
                    onRetry: () => _load(forceRefresh: true),
                  )
                : _subscription.blocked
                    ? MiniPosSubscriptionPaywall(
                        subscription: _subscription,
                        paying: _payingSubscription || _verifyingSubscription,
                        onPay: _paySubscription,
                      )
                    : RefreshIndicator(
                        onRefresh: () =>
                            _load(forceRefresh: true, showLoader: false),
                        child: MiniPosHomeContent(
                          status: _vendorStatus,
                          connected: _connected,
                          interestLead: _interestLead,
                          subscription: _subscription,
                          now: widget.now,
                          onSubscriptionExpired: () =>
                              _load(forceRefresh: true, showLoader: false),
                          subscriptionPaying:
                              _payingSubscription || _verifyingSubscription,
                          onRenewSubscription:
                              _subscription.canRenew ? _paySubscription : null,
                          onVendor: () => _open(const MiniPosVendorPage()),
                          onSales: _salesEnabled
                              ? () => _open(const MiniPosSalesPage())
                              : null,
                          onDirectSales:
                              _salesEnabled ? _openDirectSales : null,
                          onReports: _salesEnabled
                              ? () => _open(const MiniPosReportsPage())
                              : null,
                          onSettings: _salesEnabled
                              ? () => _open(const MiniPosSettingsPage())
                              : null,
                          onScanner: _salesEnabled && !_scanning ? _scan : null,
                          onTutorial: _tutorialVideoUrl.isNotEmpty
                              ? _watchTutorial
                              : null,
                        ),
                      ),
      );
}

/// Content-driven production layout, independently testable without API calls.
class MiniPosHomeContent extends StatelessWidget {
  final String status;
  final bool connected;
  final bool interestLead;
  final MiniPosSubscriptionAccess subscription;
  final DateTime Function() now;
  final VoidCallback? onSubscriptionExpired;
  final bool subscriptionPaying;
  final VoidCallback? onRenewSubscription;
  final VoidCallback onVendor;
  final VoidCallback? onDirectSales,
      onSales,
      onReports,
      onSettings,
      onScanner,
      onTutorial;
  const MiniPosHomeContent({
    super.key,
    required this.status,
    required this.connected,
    this.interestLead = false,
    this.subscription = const MiniPosSubscriptionAccess.unconfigured(),
    this.now = DateTime.now,
    this.onSubscriptionExpired,
    this.subscriptionPaying = false,
    this.onRenewSubscription,
    required this.onVendor,
    this.onDirectSales,
    this.onSales,
    this.onReports,
    this.onSettings,
    this.onScanner,
    this.onTutorial,
  });

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            _VendorBanner(
                status: status,
                connected: connected,
                interestLead: interestLead,
                onTap: onVendor),
            if (!connected) ...[
              const SizedBox(height: 12),
              _VendorConnectionTip(status: status, interestLead: interestLead),
            ],
            if (subscription.shouldShowTimer(now())) ...[
              const SizedBox(height: 12),
              MiniPosSubscriptionCountdown(
                subscription: subscription,
                now: now,
                onExpired: onSubscriptionExpired,
              ),
            ],
            if (subscription.canRenew && onRenewSubscription != null) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: subscriptionPaying ? null : onRenewSubscription,
                  icon: subscriptionPaying
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.autorenew_rounded),
                  label: Text(subscriptionPaying
                      ? 'Opening gateway…'
                      : 'Renew subscription'),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Text('EZY Actions',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            _ActionRow(tiles: [
              _ActionTile(
                  icon: Icons.point_of_sale_outlined,
                  title: 'EZY Card Swipe',
                  onTap: onDirectSales),
              _ActionTile(
                  icon: Icons.qr_code_scanner,
                  title: 'EZY EMI',
                  onTap: onScanner),
              _ActionTile(
                  icon: Icons.assignment_outlined,
                  title: 'EZY Sales',
                  onTap: onSales),
              _ActionTile(
                  icon: Icons.bar_chart_outlined,
                  title: 'Reports',
                  onTap: onReports),
              _ActionTile(
                  icon: Icons.settings_outlined,
                  title: 'EZY Setup',
                  onTap: onSettings),
              if (onTutorial != null)
                _ActionTile(
                    icon: Icons.play_circle_outline,
                    title: 'Tutorial video',
                    onTap: onTutorial),
            ]),
          ],
        ),
      );
}

const _cardRadius = BorderRadius.all(Radius.circular(16));

BoxDecoration _cardDecoration() => BoxDecoration(
      borderRadius: _cardRadius,
      border: Border.all(color: AppColors.primary),
    );

/// Explains why sales are unavailable without asking verifying vendors to reapply.
class _VendorConnectionTip extends StatelessWidget {
  final String status;
  final bool interestLead;
  const _VendorConnectionTip(
      {required this.status, required this.interestLead});

  @override
  Widget build(BuildContext context) {
    final verifying =
        ['pending_admin', 'submitting', 'processing'].contains(status);
    final color = AppColors.primary;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(color.withValues(alpha: 0.08), Colors.white),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              verifying
                  ? Icons.hourglass_top_rounded
                  : Icons.info_outline_rounded,
              color: color,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  interestLead
                      ? 'EZY EMI request received'
                      : verifying
                          ? 'Vendor verification in progress'
                          : 'Connect your vendor account',
                  style: TextStyle(
                      color: color, fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 5),
                Text(
                  interestLead
                      ? 'Our team will contact you for bank details and complete setup.'
                      : verifying
                          ? 'Your vendor details are being verified. Orders and sales will unlock once connected.'
                          : 'Add your vendor details to unlock orders and sales in EZY EMI.',
                  style: const TextStyle(
                      color: Color(0xFF454545), fontSize: 13, height: 1.45),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Brand-coloured vendor connection banner.
class _VendorBanner extends StatelessWidget {
  final String status;
  final bool connected;
  final bool interestLead;
  final VoidCallback onTap;
  const _VendorBanner(
      {required this.status,
      required this.connected,
      required this.interestLead,
      required this.onTap});

  (String, String, IconData, Color) get _state {
    if (connected) {
      return (
        'Connected',
        'Payments settle to your bank account',
        Icons.check_circle,
        const Color(0xFF1E8E3E)
      );
    }
    if (interestLead) {
      return (
        'Setup requested',
        'Our team will contact you for bank details',
        Icons.schedule_rounded,
        const Color(0xFFB26A00)
      );
    }
    switch (status) {
      case 'pending_admin':
      case 'submitting':
      case 'processing':
        return (
          'Verifying',
          'Your vendor details are being verified',
          Icons.hourglass_top_rounded,
          const Color(0xFFB26A00)
        );
      default:
        return (
          'Not connected',
          'Add your vendor details to accept payments',
          Icons.link_off,
          const Color(0xFF5F6368)
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final (label, hint, icon, color) = _state;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: _cardRadius,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 168),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: _cardRadius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppColors.primary,
                  Color.lerp(AppColors.primary, Colors.black, 0.25)!,
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.25),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              Expanded(
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.badge_outlined,
                              color: Colors.white),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                            child: Text('My EZY Account',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800))),
                      ]),
                      const SizedBox(height: 14),
                      // Connection badge sits on the left under the title.
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(icon, size: 16, color: color),
                          const SizedBox(width: 4),
                          Flexible(
                              child: Text(label,
                                  style: TextStyle(
                                      color: color,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700))),
                        ]),
                      ),
                      const SizedBox(height: 10),
                      Text(hint,
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: 13)),
                    ]),
              ),
              const SizedBox(width: 12),
              // Round arrow: tap to open vendor details.
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.chevron_right_rounded,
                    size: 28, color: AppColors.primary),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Grow to fit labels instead of deriving a fixed height from the viewport.
class _ActionRow extends StatelessWidget {
  final List<Widget> tiles;
  const _ActionRow({required this.tiles});

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(16) > 24;
        if (constraints.maxWidth < 280 || largeText) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 160),
                      child: tiles[i]),
                ],
              ]);
        }
        // Keep two actions per row on phones so adding new actions never makes
        // the cards too narrow to read or tap.
        final width = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final tile in tiles)
              SizedBox(
                width: width,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 160),
                  child: tile,
                ),
              ),
          ],
        );
      });
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback? onTap;
  const _ActionTile(
      {required this.icon, required this.title, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: _cardRadius,
          onTap: onTap,
          child: Ink(
            decoration: _cardDecoration(),
            padding: const EdgeInsets.all(16),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      color: onTap == null
                          ? Colors.grey.shade400
                          : AppColors.primary,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Icon(icon, color: Colors.white, size: 40),
                  ),
                  const SizedBox(height: 14),
                  Text(title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ]),
          ),
        ),
      );
}
