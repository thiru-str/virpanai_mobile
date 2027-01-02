import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cashfree_pg_sdk/api/cferrorresponse/cferrorresponse.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpayment/cfwebcheckoutpayment.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfpaymentgateway/cfpaymentgatewayservice.dart';
import 'package:flutter_cashfree_pg_sdk/api/cfsession/cfsession.dart';
import 'package:flutter_cashfree_pg_sdk/utils/cfenums.dart';
import 'package:flutter_cashfree_pg_sdk/utils/cfexceptions.dart';
import 'package:waioz/api/minipos_service.dart';
import 'package:waioz/ui/minipos/minipos_order_detail_page.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';
import 'package:waioz/utility/app_colors.dart';
import 'package:uuid/uuid.dart';

typedef MiniPosDirectSaleCashfreeLauncher = Future<void> Function(
  String orderId,
  String paymentSessionId,
  String environment,
);

enum _DirectSaleStage { amount, orderInfo }

const _maximumDirectSalePaise = 2147483647;

class MiniPosDirectSaleDraft {
  final Map<String, dynamic> quote;
  final String checkoutToken;

  const MiniPosDirectSaleDraft({
    required this.quote,
    required this.checkoutToken,
  });
}

Future<MiniPosDirectSaleDraft?> showMiniPosDirectSaleAmountSheet(
  BuildContext context, {
  Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)?
      requestPost,
}) =>
    showModalBottomSheet<MiniPosDirectSaleDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MiniPosTheme(
        child: _DirectSaleAmountSheet(requestPost: requestPost),
      ),
    );

/// A standalone, server-priced sale which does not reserve an IMEI or touch the
/// normal EMI/cart quote state.
class MiniPosDirectSalesPage extends StatefulWidget {
  final Future<Map<String, dynamic>> Function(
      String path, Map<String, dynamic> body)? requestPost;
  final Future<Map<String, dynamic>> Function(String path)? requestGet;
  final MiniPosDirectSaleCashfreeLauncher? cashfreeLauncher;
  final MiniPosDirectSaleDraft? initialDraft;

  const MiniPosDirectSalesPage({
    super.key,
    this.requestPost,
    this.requestGet,
    this.cashfreeLauncher,
    this.initialDraft,
  });

  @override
  State<MiniPosDirectSalesPage> createState() => _MiniPosDirectSalesPageState();
}

class _MiniPosDirectSalesPageState extends State<MiniPosDirectSalesPage>
    with WidgetsBindingObserver {
  final _api = MiniPosService.instance;
  final _cashfree = CFPaymentGatewayService();
  final _amount = TextEditingController();
  final _phone = TextEditingController();
  final _invoiceNo = TextEditingController();
  final _remarks = TextEditingController();
  final _orderForm = GlobalKey<FormState>();

  _DirectSaleStage _stage = _DirectSaleStage.amount;
  Map<String, dynamic>? _quote;
  String? _checkoutToken;
  String? _amountError;
  bool _quoting = false;
  bool _startingPayment = false;
  bool _verifyingPayment = false;
  bool _cancellingPayment = false;
  String? _appOrderId;
  String? _cashfreeOrderId;
  String? _paymentSessionId;
  String _paymentEnvironment = 'sandbox';

  bool get _hasPendingPayment =>
      _appOrderId != null && _paymentSessionId != null;

  @override
  void initState() {
    super.initState();
    final draft = widget.initialDraft;
    if (draft != null) {
      _stage = _DirectSaleStage.orderInfo;
      _quote = Map<String, dynamic>.from(draft.quote);
      _checkoutToken = draft.checkoutToken;
      _amount.text =
          ((int.tryParse('${draft.quote['customer_amount_paise']}') ?? 0) / 100)
              .toStringAsFixed(2);
    }
    WidgetsBinding.instance.addObserver(this);
    _cashfree.setCallback(_cashfreeSuccess, _cashfreeFailure);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _amount.dispose();
    _phone.dispose();
    _invoiceNo.dispose();
    _remarks.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _hasPendingPayment) {
      unawaited(_verifyPayment(silent: true));
    }
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) =>
      (widget.requestPost ?? _api.post)(path, body);

  Future<Map<String, dynamic>> _get(String path) =>
      (widget.requestGet ?? _api.get)(path);

  String _message(Object error, String fallback) =>
      error is MiniPosException ? error.message : fallback;

  int? _enteredAmountPaise() {
    final value = double.tryParse(_amount.text.trim());
    if (value == null || !value.isFinite || value <= 0) return null;
    final paise = (value * 100).round();
    return paise > 0 && paise <= _maximumDirectSalePaise ? paise : null;
  }

  void _amountChanged(String _) {
    if (_quote == null && _amountError == null) return;
    setState(() {
      _quote = null;
      _checkoutToken = null;
      _amountError = null;
    });
  }

  Future<Map<String, dynamic>?> _loadQuote() async {
    final amountPaise = _enteredAmountPaise();
    if (amountPaise == null) {
      setState(() => _amountError = 'Enter a valid amount to pay.');
      return null;
    }
    if (_quote != null &&
        int.tryParse('${_quote!['customer_amount_paise']}') == amountPaise) {
      return _quote;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _quoting = true;
      _amountError = null;
    });
    try {
      final data = await _post(
          'minipos/direct-sales/quote', {'amount_paise': amountPaise});
      final raw = data['quote'];
      if (raw is! Map) {
        throw const MiniPosException('Unable to calculate the sale charges.');
      }
      final quote = Map<String, dynamic>.from(raw);
      if ('${quote['quote_token'] ?? ''}'.trim().isEmpty) {
        throw const MiniPosException('The direct sale quote is incomplete.');
      }
      if (!mounted) return null;
      setState(() {
        _quote = quote;
        // Stable for this quote/payment attempt and independent of IMEI/cart.
        _checkoutToken ??= const Uuid().v4();
      });
      return quote;
    } catch (error) {
      if (mounted) {
        setState(() => _amountError =
            _message(error, 'Unable to calculate the sale charges.'));
      }
      return null;
    } finally {
      if (mounted) setState(() => _quoting = false);
    }
  }

  Future<void> _showBreakdown() async {
    final quote = await _loadQuote();
    if (!mounted || quote == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => MiniPosTheme(
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: _DirectSaleBreakdown(quote: quote),
          ),
        ),
      ),
    );
  }

  Future<void> _continueToOrderInfo() async {
    if (await _loadQuote() == null || !mounted) return;
    setState(() => _stage = _DirectSaleStage.orderInfo);
  }

  Future<void> _handleBack() async {
    if (_stage == _DirectSaleStage.orderInfo) {
      if (_hasPendingPayment) {
        miniPosMessage(context,
            'Check or cancel the current payment attempt before changing the amount.');
        return;
      }
      if (widget.initialDraft != null) {
        Navigator.maybePop(context);
        return;
      }
      setState(() => _stage = _DirectSaleStage.amount);
      return;
    }
    if (_hasPendingPayment) {
      miniPosMessage(context,
          'Check or cancel the current payment attempt before leaving.');
      return;
    }
    if (mounted) Navigator.maybePop(context);
  }

  Future<void> _startPayment() async {
    if (_startingPayment || _quote == null) return;
    if (_hasPendingPayment) {
      try {
        await _openHostedCheckout();
      } catch (_) {
        await _cancelPayment(requireConfirmation: false);
      }
      return;
    }
    if (_orderForm.currentState?.validate() != true) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _startingPayment = true);
    try {
      final data = await _post('minipos/direct-sales/checkout', {
        'quote_token': '${_quote!['quote_token']}',
        'checkout_token': _checkoutToken ?? '',
        'phone': _phone.text.trim(),
        'invoice_no': _invoiceNo.text.trim(),
        'remarks': _remarks.text.trim(),
      });
      final order = data['order'] is Map ? data['order'] as Map : data;
      final payment = data['payment'] is Map ? data['payment'] as Map : data;
      _appOrderId = '${order['id'] ?? data['order_id'] ?? ''}'.trim();
      _cashfreeOrderId =
          '${payment['cashfree_order_id'] ?? payment['order_id'] ?? ''}'.trim();
      _paymentSessionId =
          '${payment['payment_session_id'] ?? data['payment_session_id'] ?? ''}'
              .trim();
      _paymentEnvironment =
          '${payment['environment'] ?? data['environment'] ?? 'sandbox'}';
      if (_appOrderId!.isEmpty ||
          _cashfreeOrderId!.isEmpty ||
          _paymentSessionId!.isEmpty) {
        throw const MiniPosException('Payment gateway session is incomplete.');
      }
      await _openHostedCheckout();
    } catch (error) {
      if (_hasPendingPayment) {
        await _cancelPayment(requireConfirmation: false);
      } else if (mounted) {
        miniPosMessage(
            context, _message(error, 'Unable to open the payment gateway.'));
      }
    } finally {
      if (mounted) setState(() => _startingPayment = false);
    }
  }

  Future<void> _openHostedCheckout() async {
    final orderId = _cashfreeOrderId;
    final sessionId = _paymentSessionId;
    if (orderId == null || sessionId == null) return;
    if (widget.cashfreeLauncher != null) {
      await widget.cashfreeLauncher!(orderId, sessionId, _paymentEnvironment);
      return;
    }
    try {
      final session = CFSessionBuilder()
          .setEnvironment(_paymentEnvironment == 'production'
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

  void _cashfreeSuccess(String orderId) {
    if (orderId != _cashfreeOrderId) {
      miniPosMessage(context,
          'The payment gateway returned a different order. Check the payment status.');
      return;
    }
    unawaited(_verifyPayment());
  }

  void _cashfreeFailure(CFErrorResponse _, String orderId) {
    final hasOrder = orderId.isNotEmpty && orderId != 'order_id_not_found';
    if (hasOrder && orderId != _cashfreeOrderId) {
      miniPosMessage(context,
          'The payment gateway returned a different order. Check the payment status.');
      return;
    }
    unawaited(_cancelPayment(requireConfirmation: false));
  }

  Future<void> _verifyPayment({bool silent = false}) async {
    if (_verifyingPayment || _appOrderId == null) return;
    setState(() => _verifyingPayment = true);
    try {
      final data = await _get(
          'minipos/payments/${Uri.encodeComponent(_appOrderId!)}/status');
      if (data['paid'] == true || '${data['payment_status']}' == 'paid') {
        if (!mounted) return;
        await Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => MiniPosOrderDetailPage(
              orderId: _appOrderId!, paymentCompleted: true),
        ));
      } else if (!silent && mounted) {
        miniPosMessage(context,
            'Payment is still pending. Complete it, retry, or cancel this attempt.');
      }
    } catch (error) {
      if (!silent && mounted) {
        miniPosMessage(
            context, _message(error, 'Unable to verify payment status.'));
      }
    } finally {
      if (mounted) setState(() => _verifyingPayment = false);
    }
  }

  Future<void> _cancelPayment({bool requireConfirmation = true}) async {
    if (_cancellingPayment || _appOrderId == null || !mounted) return;
    if (requireConfirmation) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => MiniPosTheme(
          child: AlertDialog(
            title: const Text('Cancel payment attempt?'),
            content: const Text(
                'The payment status will be checked first. A successful payment cannot be cancelled here.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Keep payment')),
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Cancel attempt')),
            ],
          ),
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _cancellingPayment = true);
    try {
      final data = await _post(
          'minipos/payments/${Uri.encodeComponent(_appOrderId!)}/cancel', {});
      if (data['paid'] == true) {
        await _verifyPayment();
        return;
      }
      final status = '${data['payment_status']}'.toLowerCase();
      final orderStatus = '${data['order_status']}'.toLowerCase();
      if (orderStatus != 'cancelled' &&
          !const {'cancelled', 'failed', 'expired', 'terminated'}
              .contains(status)) {
        throw const MiniPosException(
            'The unpaid payment is still active. Check again shortly.');
      }
      if (!mounted) return;
      setState(() {
        _appOrderId = null;
        _cashfreeOrderId = null;
        _paymentSessionId = null;
        // A quote is frozen to one payment attempt. Never reuse it after a
        // terminal cancellation; the next attempt must get fresh charges.
        _quote = null;
        _checkoutToken = null;
        _stage = _DirectSaleStage.amount;
      });
      miniPosMessage(context, 'Payment attempt cancelled.');
      if (widget.initialDraft != null && mounted) {
        Navigator.maybePop(context);
      }
    } catch (error) {
      if (mounted) {
        miniPosMessage(
            context, _message(error, 'Unable to cancel the payment attempt.'));
      }
    } finally {
      if (mounted) setState(() => _cancellingPayment = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    Key? key,
    TextInputType? keyboard,
    List<TextInputFormatter>? formatters,
    String? Function(String?)? validator,
    int maxLines = 1,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          key: key,
          controller: controller,
          keyboardType: keyboard,
          inputFormatters: formatters,
          validator: validator,
          maxLines: maxLines,
          decoration: InputDecoration(
              labelText: label, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_hasPendingPayment &&
            (_stage == _DirectSaleStage.amount || widget.initialDraft != null),
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_handleBack());
        },
        child: MiniPosScaffold(
          appBar: AppBar(
            leading: IconButton(
              key: const ValueKey('direct-sale-back'),
              onPressed: _handleBack,
              icon: const Icon(Icons.arrow_back),
            ),
            title: Text(_stage == _DirectSaleStage.amount
                ? 'EZY Card Swipe'
                : 'Order info'),
          ),
          body: SafeArea(
            top: false,
            child: _stage == _DirectSaleStage.amount
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text('Card payment',
                          style: Theme.of(context).textTheme.titleLarge),
                      const SizedBox(height: 6),
                      const Text(
                        'Enter the amount to collect from the customer.',
                        style: TextStyle(color: Colors.black54),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5FAFB),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.primary),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              const Expanded(
                                child: Text('EZY Card Swipe',
                                    style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700)),
                              ),
                              IconButton(
                                key: const ValueKey('direct-sale-info'),
                                tooltip: 'View estimated payout',
                                onPressed: _quoting ? null : _showBreakdown,
                                icon: const Icon(Icons.info_outline),
                              ),
                            ]),
                            const SizedBox(height: 8),
                            TextField(
                              key: const ValueKey('direct-sale-amount'),
                              controller: _amount,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'^\d{0,8}(\.\d{0,2})?')),
                              ],
                              onChanged: _amountChanged,
                              decoration: InputDecoration(
                                labelText: 'Amount to pay',
                                prefixText: '₹ ',
                                errorText: _amountError,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.icon(
                                key: const ValueKey('direct-sale-continue'),
                                onPressed:
                                    _quoting ? null : _continueToOrderInfo,
                                icon: _quoting
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      )
                                    : const Icon(Icons.arrow_forward),
                                label: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  child: Text(
                                      _quoting ? 'Calculating…' : 'Continue'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : Form(
                    key: _orderForm,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        Text('Order information',
                            style: Theme.of(context).textTheme.titleMedium),
                        const SizedBox(height: 12),
                        _field(
                          _phone,
                          'Mobile number',
                          key: const ValueKey('direct-sale-phone'),
                          keyboard: TextInputType.phone,
                          formatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(10),
                          ],
                          validator: (value) =>
                              RegExp(r'^[6-9]\d{9}$').hasMatch(value ?? '')
                                  ? null
                                  : 'Enter a valid 10-digit mobile number',
                        ),
                        _field(
                          _invoiceNo,
                          'Invoice No. (optional)',
                          key: const ValueKey('direct-sale-invoice'),
                          formatters: [LengthLimitingTextInputFormatter(80)],
                        ),
                        _field(
                          _remarks,
                          'Remarks (optional)',
                          key: const ValueKey('direct-sale-remarks'),
                          keyboard: TextInputType.multiline,
                          maxLines: 3,
                          formatters: [LengthLimitingTextInputFormatter(500)],
                        ),
                        OutlinedButton.icon(
                          key: const ValueKey('direct-sale-breakdown'),
                          onPressed: _showBreakdown,
                          icon: const Icon(Icons.receipt_long_outlined),
                          label: const Text('View payment breakdown'),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            key: const ValueKey('direct-sale-pay'),
                            onPressed: _startingPayment || _verifyingPayment
                                ? null
                                : _startPayment,
                            icon: const Icon(Icons.lock_outline),
                            label: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(_startingPayment
                                  ? 'Opening gateway…'
                                  : _hasPendingPayment
                                      ? 'Retry gateway checkout'
                                      : 'Continue to Payment'),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'The customer completes the card payment securely in the gateway.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.black54),
                        ),
                        if (_hasPendingPayment) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            children: [
                              OutlinedButton(
                                key:
                                    const ValueKey('direct-sale-check-payment'),
                                onPressed: _verifyingPayment
                                    ? null
                                    : () => _verifyPayment(),
                                child: Text(_verifyingPayment
                                    ? 'Checking…'
                                    : 'Check payment status'),
                              ),
                              TextButton(
                                key: const ValueKey(
                                    'direct-sale-cancel-payment'),
                                onPressed:
                                    _cancellingPayment ? null : _cancelPayment,
                                child: Text(_cancellingPayment
                                    ? 'Cancelling…'
                                    : 'Cancel payment attempt'),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ),
      );
}

class _DirectSaleAmountSheet extends StatefulWidget {
  final Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)?
      requestPost;
  const _DirectSaleAmountSheet({this.requestPost});

  @override
  State<_DirectSaleAmountSheet> createState() => _DirectSaleAmountSheetState();
}

class _DirectSaleAmountSheetState extends State<_DirectSaleAmountSheet> {
  final _amount = TextEditingController();
  bool _loading = false;
  String? _error;
  Map<String, dynamic>? _quote;
  String? _checkoutToken;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _loadQuote() async {
    final value = double.tryParse(_amount.text.trim());
    final paise = value == null || !value.isFinite ? 0 : (value * 100).round();
    if (paise <= 0 || paise > _maximumDirectSalePaise) {
      setState(() => _error = paise > _maximumDirectSalePaise
          ? 'Amount cannot be more than ${miniPosMoney(_maximumDirectSalePaise)}.'
          : 'Enter a valid amount to pay.');
      return null;
    }
    if (_quote != null &&
        int.tryParse('${_quote!['customer_amount_paise']}') == paise) {
      return _quote;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final post = widget.requestPost ?? MiniPosService.instance.post;
      final data =
          await post('minipos/direct-sales/quote', {'amount_paise': paise});
      if (data['quote'] is! Map) {
        throw const MiniPosException('Unable to calculate the sale charges.');
      }
      final quote = Map<String, dynamic>.from(data['quote'] as Map);
      if ('${quote['quote_token'] ?? ''}'.trim().isEmpty) {
        throw const MiniPosException('The direct sale quote is incomplete.');
      }
      if (!mounted) return null;
      setState(() {
        _quote = quote;
        _checkoutToken = const Uuid().v4();
      });
      return quote;
    } catch (error) {
      if (mounted) {
        setState(() => _error = error is MiniPosException
            ? error.message
            : 'Unable to calculate the sale charges.');
      }
      return null;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _info() async {
    final quote = await _loadQuote();
    if (!mounted || quote == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => MiniPosTheme(
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: _DirectSaleBreakdown(quote: quote),
          ),
        ),
      ),
    );
  }

  Future<void> _continue() async {
    final quote = await _loadQuote();
    if (!mounted || quote == null || _checkoutToken == null) return;
    Navigator.pop(
      context,
      MiniPosDirectSaleDraft(
        quote: quote,
        checkoutToken: _checkoutToken!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              20, 4, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Expanded(
                  child: Text('EZY Card Swipe',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                IconButton(
                  key: const ValueKey('direct-sale-sheet-info'),
                  tooltip: 'View estimated payout',
                  onPressed: _loading ? null : _info,
                  icon: const Icon(Icons.info_outline),
                ),
              ]),
              const Text('Enter the amount to collect from the customer.',
                  style: TextStyle(color: Colors.black54)),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('direct-sale-sheet-amount'),
                controller: _amount,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                      RegExp(r'^\d{0,8}(\.\d{0,2})?')),
                ],
                onChanged: (_) => setState(() {
                  _quote = null;
                  _checkoutToken = null;
                  _error = null;
                }),
                decoration: InputDecoration(
                  labelText: 'Amount to pay',
                  prefixText: '₹ ',
                  errorText: _error,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('direct-sale-sheet-continue'),
                  onPressed: _loading ? null : _continue,
                  icon: _loading
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.arrow_forward),
                  label: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(_loading ? 'Calculating…' : 'Continue'),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class _DirectSaleBreakdown extends StatelessWidget {
  final Map<String, dynamic> quote;
  const _DirectSaleBreakdown({required this.quote});

  Widget _row(String label, String key, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(child: Text(label)),
          Text(
            miniPosMoney(quote[key]),
            key: ValueKey('direct-sale-$key'),
            style: TextStyle(
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Expanded(
              child: Text('Payment summary',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            ),
            IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ]),
          const Text(
            'Estimated charges and payout for this direct sale.',
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 12),
          _row('Amount to pay', 'customer_amount_paise', strong: true),
          const Divider(),
          _row('Convenience fee', 'gateway_charge_paise'),
          _row('Platform fee (inclusive GST)',
              'platform_fee_including_gst_paise'),
          const Divider(),
          _row('Approximate shopkeeper payout', 'estimated_vendor_payout_paise',
              strong: true),
        ],
      );
}
