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
import 'package:waioz/ui/minipos/minipos_no_cost_summary.dart';
import 'package:waioz/ui/minipos/minipos_temp_cart.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';
import 'package:waioz/utility/app_colors.dart';

enum MiniPosCardProfile { corporate, personal }

enum MiniPosPaymentMode { finance, emi, card }

enum MiniPosCheckoutStage { customerMobile, review, customerInfo }

typedef MiniPosCashfreeLauncher = Future<void> Function(
  String orderId,
  String paymentSessionId,
  String environment,
);

/// Server-authoritative quote review followed by Cashfree hosted checkout.
/// Card details and financial calculations never happen in this widget.
class MiniPosCheckoutPage extends StatefulWidget {
  final int total;
  final List<Map<String, dynamic>> items;
  final String checkoutToken;
  final Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)?
      requestPost;
  final Future<Map<String, dynamic>> Function(String)? requestGet;
  final MiniPosCashfreeLauncher? cashfreeLauncher;

  const MiniPosCheckoutPage({
    super.key,
    required this.total,
    required this.items,
    required this.checkoutToken,
    this.requestPost,
    this.requestGet,
    this.cashfreeLauncher,
  });

  @override
  State<MiniPosCheckoutPage> createState() => _MiniPosCheckoutPageState();
}

class _MiniPosCheckoutPageState extends State<MiniPosCheckoutPage>
    with WidgetsBindingObserver {
  final _form = GlobalKey<FormState>();
  final _api = MiniPosService.instance;
  final _cashfree = CFPaymentGatewayService();
  final _invoiceNo = TextEditingController();
  final _remarks = TextEditingController();
  final _phone = TextEditingController();
  final _cardAmount = TextEditingController();
  final _reducedMopAmount = TextEditingController();
  final _directPaymentAmount = TextEditingController();

  MiniPosCardProfile _profile = MiniPosCardProfile.corporate;
  MiniPosPaymentMode _paymentMode = MiniPosPaymentMode.emi;
  MiniPosCheckoutStage _stage = MiniPosCheckoutStage.customerMobile;
  bool _loadingQuote = false;
  bool _selecting = false;
  bool _startingPayment = false;
  bool _verifyingPayment = false;
  bool _cancellingPayment = false;
  bool _recalculatingCardAmount = false;
  bool _recalculatingMop = false;
  bool _recalculatingDirectPayment = false;
  bool _recalculationScheduled = false;
  bool _allowMopReduction = false;
  bool _allowPartialPayments = false;
  bool _automaticCashbackEnabled = true;
  bool _directPaymentConfirmed = false;
  bool _showDealerMargins = false;
  String? _quoteToken;
  String? _selectedOfferId;
  Map<String, dynamic>? _product;
  Map<String, dynamic>? _selectedOffer;
  String? _reducedMopError;
  List<Map<String, dynamic>> _offers = const [];
  bool _hostedEmiBindingAvailable = true;
  int _dealerCashbackPaise = 0;
  int? _maximumDealerCashbackPaise;
  int _directPaymentPaise = 0;
  int? _maximumDirectPaymentPaise;
  String? _appOrderId;
  String? _cashfreeOrderId;
  String? _paymentSessionId;
  String _paymentEnvironment = 'sandbox';
  Timer? _paymentOptionsDebounce;
  int _quoteRequestVersion = 0;

  String get _profileValue => _profile.name;
  String get _imei => '${widget.items.single['imei'] ?? ''}'.trim();
  bool get _hasPendingPayment =>
      _appOrderId != null && _paymentSessionId != null;
  List<Map<String, dynamic>> get _visibleOffers => _offers.where((row) {
        final type = _planType(row);
        final providerMethod = _providerPaymentMethod(row);
        final isConservativeProfile =
            '${row['card_profile']}'.toLowerCase() == 'corporate';
        if (!isConservativeProfile) return false;
        return switch (_paymentMode) {
          MiniPosPaymentMode.finance =>
            type != 'CARD' && providerMethod == 'cardless_emi',
          MiniPosPaymentMode.emi =>
            type != 'CARD' && providerMethod != 'cardless_emi',
          MiniPosPaymentMode.card => type == 'CARD',
        };
      }).toList(growable: false);

  bool get _isEmiMode => _paymentMode != MiniPosPaymentMode.card;
  bool get _hasFinanceOffers => _offers.any((offer) =>
      _planType(offer) != 'CARD' &&
      _providerPaymentMethod(offer) == 'cardless_emi');

  bool get _canToggleDealerMargins =>
      _stage == MiniPosCheckoutStage.review &&
      _quoteToken?.isNotEmpty == true &&
      !_loadingQuote &&
      _visibleOffers.any((offer) => [
            'dealer_profit_paise',
            'dealer_profit_margin_percent',
            'dealer_profit_margin_bps',
            'dealer_margin_bps',
          ].any((key) => offer[key] != null));

  String get _selectedProfileValue {
    final selected = _offers.cast<Map<String, dynamic>?>().firstWhere(
          (row) => row?['offer_id'] == _selectedOfferId,
          orElse: () => null,
        );
    final value = '${selected?['card_profile'] ?? _profileValue}'.toLowerCase();
    return value == 'personal' ? 'personal' : 'corporate';
  }

  String? _singleCardOfferId(List<Map<String, dynamic>> offers) {
    final cards = offers
        .where((offer) =>
            '${offer['card_profile']}'.toLowerCase() == 'corporate' &&
            _planType(offer) == 'CARD')
        .toList(growable: false);
    return cards.length == 1 ? '${cards.single['offer_id']}' : null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cashfree.setCallback(_cashfreeSuccess, _cashfreeFailure);
  }

  @override
  void dispose() {
    _paymentOptionsDebounce?.cancel();
    _quoteRequestVersion++;
    WidgetsBinding.instance.removeObserver(this);
    _invoiceNo.dispose();
    _remarks.dispose();
    _phone.dispose();
    _cardAmount.dispose();
    _reducedMopAmount.dispose();
    _directPaymentAmount.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _hasPendingPayment) {
      unawaited(_verifyPayment(silent: true));
      return;
    }
    if (state != AppLifecycleState.resumed) {
      if (mounted && _showDealerMargins) {
        setState(() => _showDealerMargins = false);
      }
    }
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) =>
      (widget.requestPost ?? _api.post)(path, body);
  Future<Map<String, dynamic>> _get(String path) =>
      (widget.requestGet ?? _api.get)(path);
  String _message(Object error, String fallback) =>
      error is MiniPosException ? error.message : fallback;

  void _reportError(String message) {
    if (!mounted) return;
    miniPosMessage(context, message);
  }

  Future<bool> _verifyProfitPin() async {
    final controller = TextEditingController();
    String? validationMessage;
    bool verifying = false;
    final verified = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => MiniPosTheme(
        child: StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Enter PIN'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Enter your 4-digit PIN to view profit details.',
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const ValueKey('profit-pin-input'),
                  controller: controller,
                  autofocus: true,
                  obscureText: true,
                  enableSuggestions: false,
                  autocorrect: false,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  decoration: InputDecoration(
                    labelText: 'PIN',
                    counterText: '',
                    errorText: validationMessage,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setDialogState(
                    () => validationMessage = null,
                  ),
                  onSubmitted: (_) {
                    if (!verifying) {
                      FocusManager.instance.primaryFocus?.unfocus();
                    }
                  },
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: verifying
                    ? null
                    : () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey('profit-pin-submit'),
                onPressed: verifying
                    ? null
                    : () async {
                        final pin = controller.text.trim();
                        if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
                          setDialogState(() =>
                              validationMessage = 'Enter your 4-digit PIN.');
                          return;
                        }
                        setDialogState(() => verifying = true);
                        try {
                          final response = await _post(
                            'minipos/owner-pin/verify',
                            {'pin': pin},
                          );
                          if (response['verified'] != true) {
                            throw const MiniPosException(
                                'Unable to verify the PIN.');
                          }
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop(true);
                          }
                        } catch (error) {
                          if (dialogContext.mounted) {
                            setDialogState(() {
                              verifying = false;
                              validationMessage = _message(
                                error,
                                'Unable to verify the PIN.',
                              );
                            });
                          }
                        }
                      },
                child: Text(verifying ? 'Verifying…' : 'Verify'),
              ),
            ],
          ),
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    controller.clear();
    controller.dispose();
    return verified == true;
  }

  Future<void> _toggleDealerMargins() async {
    if (_showDealerMargins) {
      setState(() => _showDealerMargins = false);
      return;
    }
    if (!await _verifyProfitPin() || !mounted) return;
    setState(() => _showDealerMargins = true);
  }

  Future<bool> _calculateOffers({
    int? dealerCashbackPaise,
    int? sellingPricePaise,
    int? directPaymentPaise,
  }) async {
    if (widget.items.length != 1 || !RegExp(r'^\d{15}$').hasMatch(_imei)) {
      miniPosMessage(context,
          'Checkout supports one scanned device at a time. Keep one phone in the cart.');
      return false;
    }
    final requestVersion = ++_quoteRequestVersion;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _loadingQuote = true);
    try {
      final data = await _post('minipos/emi/quotes/start', {
        'imei': _imei,
        if (RegExp(r'^[6-9]\d{9}$').hasMatch(_phone.text.trim()))
          'customer_phone': _phone.text.trim(),
        'card_profile': _profileValue,
        'payment_type':
            _paymentMode == MiniPosPaymentMode.card ? 'card' : 'emi',
        if (dealerCashbackPaise != null)
          'dealer_cashback_paise': dealerCashbackPaise,
        if (sellingPricePaise != null) 'selling_price_paise': sellingPricePaise,
        if (_allowPartialPayments ||
            directPaymentPaise != null ||
            _directPaymentPaise > 0)
          'direct_payment_paise': directPaymentPaise ?? _directPaymentPaise,
      });
      if (!mounted || requestVersion != _quoteRequestVersion) return false;
      _applyQuote(data, replaceOffers: true);
      if (_quoteToken?.isNotEmpty != true || _offers.isEmpty) {
        throw const MiniPosException(
            'No payment option is available for this device.');
      }
      return true;
    } catch (error) {
      if (!mounted || requestVersion != _quoteRequestVersion) return false;
      _reportError(_message(
          error, 'Unable to calculate payment options. Please try again.'));
      return false;
    } finally {
      if (mounted && requestVersion == _quoteRequestVersion) {
        setState(() => _loadingQuote = false);
      }
    }
  }

  Future<void> _continueToPaymentOptions() async {
    if (_loadingQuote || !(_form.currentState?.validate() ?? false)) return;
    final loaded = await _calculateOffers();
    if (!mounted || !loaded) return;
    setState(() => _stage = MiniPosCheckoutStage.review);
  }

  void _applyQuote(Map<String, dynamic> data, {bool replaceOffers = false}) {
    final parsed = _parseOffers(data);
    final cardOffer = parsed.cast<Map<String, dynamic>?>().firstWhere(
          (offer) =>
              '${offer?['card_profile']}'.toLowerCase() == 'corporate' &&
              offer != null &&
              _planType(offer) == 'CARD',
          orElse: () => null,
        );
    setState(() {
      _quoteToken = '${data['quote_token'] ?? _quoteToken ?? ''}';
      if (data['product'] is Map) {
        _product = Map<String, dynamic>.from(data['product'] as Map);
      }
      if (data.containsKey('allow_mop_reduction')) {
        _allowMopReduction = data['allow_mop_reduction'] == true;
      }
      if (data.containsKey('allow_partial_payments')) {
        _allowPartialPayments = data['allow_partial_payments'] == true;
      }
      if (data.containsKey('automatic_cashback_enabled')) {
        _automaticCashbackEnabled = data['automatic_cashback_enabled'] != false;
      }
      if (replaceOffers || parsed.isNotEmpty) _offers = parsed;
      if (_paymentMode == MiniPosPaymentMode.finance &&
          !parsed.any((offer) =>
              _planType(offer) != 'CARD' &&
              _providerPaymentMethod(offer) == 'cardless_emi')) {
        _paymentMode = MiniPosPaymentMode.emi;
      }
      if (_paymentMode == MiniPosPaymentMode.card) {
        _selectedOfferId = _singleCardOfferId(_offers);
      }
      _dealerCashbackPaise =
          int.tryParse('${data['dealer_cashback_paise'] ?? 0}') ?? 0;
      final mopPaise = int.tryParse('${_product?['mop_paise'] ?? ''}');
      if (mopPaise != null) {
        final quotedSellingPrice =
            int.tryParse('${data['selling_price_paise'] ?? ''}') ?? mopPaise;
        _reducedMopAmount.text =
            ((quotedSellingPrice - _dealerCashbackPaise) / 100)
                .toStringAsFixed(2);
        _reducedMopError = null;
      }
      _maximumDealerCashbackPaise = int.tryParse(
            '${data['maximum_dealer_cashback_paise'] ?? ''}',
          ) ??
          _maximumDealerCashbackPaise;
      final nextDirectPayment = data.containsKey('direct_payment_paise')
          ? int.tryParse('${data['direct_payment_paise'] ?? 0}') ?? 0
          : _directPaymentPaise;
      if (replaceOffers || nextDirectPayment != _directPaymentPaise) {
        _directPaymentConfirmed = false;
      }
      _directPaymentPaise = nextDirectPayment;
      _directPaymentAmount.text =
          (_directPaymentPaise / 100).toStringAsFixed(2);
      _maximumDirectPaymentPaise = int.tryParse(
            '${data['maximum_direct_payment_paise'] ?? ''}',
          ) ??
          _maximumDirectPaymentPaise;
      _hostedEmiBindingAvailable =
          data['hosted_emi_binding_available'] != false;
      if (cardOffer != null) {
        final payable = _cardPayableAmount(cardOffer);
        _cardAmount.text = (payable / 100).toStringAsFixed(2);
      }
    });
  }

  List<Map<String, dynamic>> _parseOffers(Map<String, dynamic> data) {
    final rows = <Map<String, dynamic>>[];
    final profiles = data['profiles'];
    if (profiles is Map) {
      for (final profile in const ['corporate', 'personal']) {
        final value = profiles[profile];
        final offers = value is Map ? value['offers'] : value;
        if (offers is List) {
          for (final raw in offers.whereType<Map>()) {
            final offer = Map<String, dynamic>.from(raw);
            offer['card_profile'] ??= profile;
            if (_validOffer(offer)) rows.add(offer);
          }
        }
      }
    }
    for (final key in const ['offers', 'customer_offers']) {
      final values = data[key];
      if (values is! List) continue;
      for (final raw in values.whereType<Map>()) {
        final offer = Map<String, dynamic>.from(raw);
        offer['card_profile'] ??= _profileValue;
        if (_validOffer(offer) &&
            !rows.any((item) => item['offer_id'] == offer['offer_id'])) {
          rows.add(offer);
        }
      }
    }
    return rows;
  }

  String _planType(Map<String, dynamic> offer) {
    final value = '${offer['plan_type'] ?? offer['type'] ?? ''}'
        .trim()
        .toUpperCase()
        .replaceAll(' ', '_');
    if (value == 'CARD' || value == 'FULL_CARD') return 'CARD';
    if (value == 'NO_COST' || value == 'NO_COST_EMI') return 'NO_COST';
    if (value == 'LOW_COST' || value == 'LOW_COST_EMI') return 'LOW_COST';
    return 'BANK_EMI';
  }

  String _providerPaymentMethod(Map<String, dynamic> offer) {
    final value =
        '${offer['provider_payment_method'] ?? ''}'.trim().toLowerCase();
    if (value == 'cardless_emi') return value;
    if (value == 'debit_card_emi') return value;
    if (value == 'credit_card_emi') return value;
    return _planType(offer) == 'CARD' ? 'card' : 'credit_card_emi';
  }

  String _offerBankName(Map<String, dynamic> offer) {
    for (final key in const [
      'provider_bank_name',
      'bank_name',
      'issuer_name',
      'provider_name',
    ]) {
      final value = '${offer[key] ?? ''}'.trim();
      if (value.isNotEmpty) return value;
    }
    return 'Card EMI';
  }

  String _offerBankKey(Map<String, dynamic> offer) {
    for (final key in const [
      'provider_bank_id',
      'bank_id',
      'bank_code',
      'provider_payment_code',
      'payment_code',
    ]) {
      final value = '${offer[key] ?? ''}'.trim();
      if (value.isNotEmpty) return '$key:$value';
    }
    return 'name:${_offerBankName(offer).toLowerCase()}';
  }

  Map<String, List<Map<String, dynamic>>> _groupOffersByBank(
      List<Map<String, dynamic>> offers) {
    final banks = <String, List<Map<String, dynamic>>>{};
    for (final offer in offers) {
      banks.putIfAbsent(_offerBankKey(offer), () => []).add(offer);
    }
    return banks;
  }

  bool _validOffer(Map<String, dynamic> offer) {
    if ('${offer['offer_id'] ?? ''}'.isEmpty || offer['selectable'] == false) {
      return false;
    }
    final profile = '${offer['card_profile'] ?? ''}'.toLowerCase();
    if (profile != 'corporate' && profile != 'personal') return false;
    final type = _planType(offer);
    final months = int.tryParse('${offer['tenure_months'] ?? 0}') ?? 0;
    if (type == 'CARD') return months == 0;
    if (const [3, 6, 9, 12].contains(months)) return true;
    if (months == 18) return type == 'NO_COST' || type == 'LOW_COST';
    if (const [24, 36].contains(months)) return type == 'LOW_COST';
    return false;
  }

  void _changePaymentMode(MiniPosPaymentMode mode) {
    if (_selecting || _selectedOffer != null || mode == _paymentMode) return;
    setState(() {
      _paymentMode = mode;
      _selectedOfferId =
          mode == MiniPosPaymentMode.card ? _singleCardOfferId(_offers) : null;
    });
  }

  Future<void> _chooseAndSelectOffer(
    Map<String, dynamic> offer,
  ) async {
    if (_selecting || _selectedOffer != null) {
      return;
    }
    final profile = '${offer['card_profile']}'.toLowerCase();
    setState(() {
      _profile = profile == 'personal'
          ? MiniPosCardProfile.personal
          : MiniPosCardProfile.corporate;
      _selectedOfferId = '${offer['offer_id']}';
    });
    await _selectOffer();
  }

  Future<void> _handleOfferSelection(Map<String, dynamic> offer) async {
    if (_selecting ||
        _recalculationScheduled ||
        _loadingQuote ||
        _selectedOffer != null) {
      return;
    }
    await _chooseAndSelectOffer(offer);
  }

  Future<bool> _confirmDirectPaymentReceived() async {
    if (_directPaymentPaise <= 0 || _directPaymentConfirmed) return true;
    var accepted = false;
    final confirmed = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => MiniPosTheme(
            child: StatefulBuilder(
              builder: (dialogContext, setDialogState) => AlertDialog(
                key: const ValueKey('confirm-direct-payment-dialog'),
                title: const Text('Confirm amount received'),
                content: CheckboxListTile(
                  key: const ValueKey('direct-payment-acceptance'),
                  value: accepted,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    'I confirm that ${miniPosMoney(_directPaymentPaise)} has been received directly from the customer.',
                  ),
                  onChanged: (value) =>
                      setDialogState(() => accepted = value == true),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    key: const ValueKey('confirm-direct-payment'),
                    onPressed: accepted
                        ? () => Navigator.of(dialogContext).pop(true)
                        : null,
                    child: const Text('Continue'),
                  ),
                ],
              ),
            ),
          ),
        ) ??
        false;
    if (confirmed && mounted) {
      setState(() => _directPaymentConfirmed = true);
    }
    return confirmed;
  }

  int _cardPayableAmount(Map<String, dynamic> offer) =>
      int.tryParse(
        '${offer['gateway_amount_paise'] ?? offer['card_amount_paise'] ?? 0}',
      ) ??
      0;

  int _maximumCardAmount(Map<String, dynamic> offer) {
    final payable = _cardPayableAmount(offer);
    final cashback =
        int.tryParse('${offer['dealer_cashback_paise'] ?? 0}') ?? 0;
    final sellingMaximum = int.tryParse(
          '${offer['card_amount_before_dealer_cashback_paise'] ?? ''}',
        ) ??
        payable + cashback;
    final directPayment =
        int.tryParse('${offer['direct_payment_paise'] ?? 0}') ?? 0;
    return sellingMaximum - directPayment;
  }

  Future<void> _continueCardPayment(Map<String, dynamic> offer) async {
    if (_selecting ||
        _recalculationScheduled ||
        _loadingQuote ||
        _recalculatingCardAmount ||
        _selectedOffer != null) {
      return;
    }
    final raw = _cardAmount.text.trim();
    final rupees = raw.isEmpty ? null : double.tryParse(raw);
    final amountPaise = rupees == null ? null : (rupees * 100).round();
    final maximumAmount = _maximumCardAmount(offer);
    final maximumCashback = _maximumDealerCashbackPaise ?? 0;
    if (amountPaise == null || amountPaise <= 0) {
      _reportError('Enter a valid amount to pay.');
      return;
    }
    if (amountPaise > maximumAmount) {
      _reportError(
          'Amount cannot be more than ${miniPosMoney(maximumAmount)}.');
      return;
    }
    final cashbackPaise = maximumAmount - amountPaise;
    if (cashbackPaise > maximumCashback) {
      _reportError(
          'Minimum amount to pay is ${miniPosMoney(maximumAmount - maximumCashback)}.');
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _recalculatingCardAmount = true);
    try {
      var selected = offer;
      if (_cardPayableAmount(offer) != amountPaise ||
          (int.tryParse('${offer['dealer_cashback_paise'] ?? 0}') ?? 0) !=
              cashbackPaise) {
        final data = await _post('minipos/emi/quotes/start', {
          'imei': _imei,
          if (RegExp(r'^[6-9]\d{9}$').hasMatch(_phone.text.trim()))
            'customer_phone': _phone.text.trim(),
          'card_profile': _profileValue,
          'payment_type': 'card',
          'dealer_cashback_paise': cashbackPaise,
          if (_allowPartialPayments)
            'direct_payment_paise': _directPaymentPaise,
        });
        if (!mounted) return;
        _applyQuote(data, replaceOffers: true);
        final updated = _offers.cast<Map<String, dynamic>?>().firstWhere(
              (row) =>
                  row?['card_profile'] == _profileValue &&
                  row != null &&
                  _planType(row) == 'CARD',
              orElse: () => null,
            );
        if (updated == null) {
          throw const MiniPosException(
              'Card payment is not available for this amount.');
        }
        selected = updated;
      }

      if (!await _confirmDirectPaymentReceived() || !mounted) return;
      await _chooseAndSelectOffer(selected);
    } catch (error) {
      if (mounted) {
        _reportError(_message(error, 'Unable to calculate the card payment.'));
      }
    } finally {
      if (mounted) setState(() => _recalculatingCardAmount = false);
    }
  }

  Future<void> _selectOffer() async {
    if (_selecting || _selectedOfferId == null) return;
    setState(() => _selecting = true);
    try {
      final data = await _post('minipos/emi/quotes/select', {
        'quote_token': _quoteToken,
        'offer_id': _selectedOfferId,
        'card_profile': _selectedProfileValue,
        'terms_accepted': true,
        if (_directPaymentPaise > 0)
          'direct_payment_confirmed': _directPaymentConfirmed,
      });
      if (data['selected_offer'] is! Map || data['frozen'] != true) {
        throw const MiniPosException(
            'Unable to confirm this option. Please calculate it again.');
      }
      if (!mounted) return;
      final selected = Map<String, dynamic>.from(data['selected_offer'] as Map);
      final quoted = _offers.cast<Map<String, dynamic>?>().firstWhere(
            (row) => row?['offer_id'] == selected['offer_id'],
            orElse: () => null,
          );
      setState(() {
        _quoteToken = '${data['quote_token'] ?? _quoteToken}';
        // `/select` intentionally returns a customer-safe subset. Preserve the
        // matching server quote row already shown to the authenticated
        // shopkeeper so its dealer review does not disappear after freezing.
        _selectedOffer = {...?quoted, ...selected};
        _stage = MiniPosCheckoutStage.customerInfo;
      });
    } catch (error) {
      _reportError(_message(error, 'Unable to confirm this payment option.'));
    } finally {
      if (mounted) setState(() => _selecting = false);
    }
  }

  String _withDirectPaymentNotice(String message) {
    if (_directPaymentPaise <= 0) return message;
    return '$message ${miniPosMoney(_directPaymentPaise)} received directly remains with the shopkeeper and must be reconciled or refunded manually.';
  }

  Future<void> _startPayment() async {
    if (_startingPayment || _selectedOffer == null) {
      return;
    }
    if (_hasPendingPayment) {
      try {
        await _openHostedCheckout();
      } catch (error) {
        await _cancelPayment(
          requireConfirmation: false,
          cancelledMessage: _withDirectPaymentNotice(
              'Payment was not completed. The payment session was closed and the phone is available again.'),
          failureMessage: _withDirectPaymentNotice(
              'The gateway could not be reopened and the unpaid payment could not be closed automatically.'),
        );
      }
      return;
    }
    if (_form.currentState?.validate() != true) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _startingPayment = true);
    try {
      final data = await _post('minipos/checkout', {
        'imei': _imei,
        'checkout_token': widget.checkoutToken,
        'quote_token': _quoteToken,
        'offer_id': _selectedOfferId,
        'card_profile': _selectedProfileValue,
        'invoice_no': _invoiceNo.text.trim(),
        'remarks': _remarks.text.trim(),
        'phone': _phone.text.trim(),
      });
      final order = data['order'] is Map ? data['order'] as Map : data;
      final payment = data['payment'] is Map ? data['payment'] as Map : data;
      _appOrderId = '${order['id'] ?? data['order_id'] ?? ''}';
      _cashfreeOrderId =
          '${payment['cashfree_order_id'] ?? payment['order_id'] ?? ''}';
      _paymentSessionId =
          '${payment['payment_session_id'] ?? data['payment_session_id'] ?? ''}';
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
        await _cancelPayment(
          requireConfirmation: false,
          cancelledMessage: _withDirectPaymentNotice(
              'Payment was not completed. The payment session was closed and the phone is available again.'),
          failureMessage: _withDirectPaymentNotice(
              'The gateway could not be opened and the unpaid payment could not be closed automatically.'),
        );
      } else {
        _reportError(_message(error, 'Unable to open the payment gateway.'));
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
      _reportError(
          'The payment gateway returned a different order. Check payment status before retrying.');
      return;
    }
    unawaited(_verifyPayment());
  }

  void _cashfreeFailure(CFErrorResponse _, String orderId) {
    final hasReportedOrder =
        orderId.isNotEmpty && orderId != 'order_id_not_found';
    if (hasReportedOrder && orderId != _cashfreeOrderId) {
      _reportError(
          'The payment gateway returned a different order. Check payment status before retrying.');
      return;
    }
    unawaited(_cancelPayment(
      requireConfirmation: false,
      cancelledMessage: _withDirectPaymentNotice(
          'Payment was not completed. The payment session was closed and the phone is available again.'),
      failureMessage: _withDirectPaymentNotice(
          'The gateway was closed, but the unpaid payment could not be cancelled automatically.'),
    ));
  }

  Future<void> _handleCheckoutBack() async {
    if (_stage == MiniPosCheckoutStage.customerInfo) {
      if (_hasPendingPayment) {
        miniPosMessage(context,
            'A gateway payment is pending. Check its status or cancel the attempt before changing the payment option.');
        return;
      }
      final dealerCashbackPaise = _dealerCashbackPaise;
      setState(() {
        _stage = MiniPosCheckoutStage.review;
        _quoteToken = null;
        _selectedOfferId = null;
        _selectedOffer = null;
        _offers = const [];
      });
      await _calculateOffers(dealerCashbackPaise: dealerCashbackPaise);
      return;
    }
    if (_stage == MiniPosCheckoutStage.review) {
      _paymentOptionsDebounce?.cancel();
      _paymentOptionsDebounce = null;
      _quoteRequestVersion++;
      setState(() {
        _recalculationScheduled = false;
        _recalculatingMop = false;
        _recalculatingDirectPayment = false;
        _loadingQuote = false;
        _stage = MiniPosCheckoutStage.customerMobile;
        _quoteToken = null;
        _selectedOfferId = null;
        _selectedOffer = null;
        _offers = const [];
        _product = null;
        _showDealerMargins = false;
      });
      return;
    }
    if (_hasPendingPayment) {
      miniPosMessage(context,
          'A gateway payment is pending. Check its status or cancel the attempt before leaving.');
      return;
    }
    if (mounted) Navigator.maybePop(context);
  }

  Future<void> _verifyPayment({bool silent = false}) async {
    if (_verifyingPayment || _appOrderId == null) return;
    setState(() => _verifyingPayment = true);
    try {
      final data = await _get(
          'minipos/payments/${Uri.encodeComponent(_appOrderId!)}/status');
      if (data['paid'] == true || '${data['payment_status']}' == 'paid') {
        MiniPosTempCart.instance.clear();
        if (!mounted) return;
        await Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => MiniPosOrderDetailPage(
              orderId: _appOrderId!, paymentCompleted: true),
        ));
      } else if (!silent && mounted) {
        _reportError(
            'Payment is still pending. Complete it in the gateway, retry, or cancel this attempt.');
      }
    } catch (error) {
      if (!silent && mounted) {
        _reportError(_message(error, 'Unable to verify payment status.'));
      }
    } finally {
      if (mounted) setState(() => _verifyingPayment = false);
    }
  }

  Future<void> _cancelPayment({
    bool requireConfirmation = true,
    String cancelledMessage =
        'Payment attempt cancelled. The selected plan is retained.',
    String failureMessage = 'Unable to cancel this payment attempt.',
  }) async {
    if (_cancellingPayment || _appOrderId == null || !mounted) return;
    if (requireConfirmation) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Cancel payment attempt?'),
          content: const Text(
              'The payment gateway will be checked first. A successful payment cannot be cancelled here.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep payment')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Cancel attempt')),
          ],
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
      final paymentStatus = '${data['payment_status']}'.toLowerCase();
      final orderStatus = '${data['order_status']}'.toLowerCase();
      final cancelled = orderStatus == 'cancelled' ||
          const {'cancelled', 'failed', 'expired', 'terminated'}
              .contains(paymentStatus);
      if (!cancelled) {
        throw const MiniPosException(
            'The unpaid payment is still active in the gateway. It will be checked again automatically.');
      }
      if (mounted) {
        setState(() {
          _appOrderId = null;
          _cashfreeOrderId = null;
          _paymentSessionId = null;
        });
        miniPosMessage(context, cancelledMessage);
      }
    } catch (error) {
      _reportError(_message(error, failureMessage));
    } finally {
      if (mounted) setState(() => _cancellingPayment = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _stage == MiniPosCheckoutStage.customerMobile &&
            !_hasPendingPayment,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            unawaited(_handleCheckoutBack());
          }
        },
        child: MiniPosScaffold(
          appBar: AppBar(
            leading: IconButton(
              key: const ValueKey('checkout-back'),
              tooltip: 'Back',
              onPressed: _handleCheckoutBack,
              icon: const Icon(Icons.arrow_back),
            ),
            title: Text(switch (_stage) {
              MiniPosCheckoutStage.customerMobile => 'Customer mobile',
              MiniPosCheckoutStage.review => 'Review payment',
              MiniPosCheckoutStage.customerInfo => 'Order info',
            }),
            actions: _stage == MiniPosCheckoutStage.review
                ? [
                    IconButton(
                      key: const ValueKey('dealer-margin-visibility'),
                      tooltip: !_canToggleDealerMargins
                          ? 'Shopkeeper profit margin is not available'
                          : _showDealerMargins
                              ? 'Hide shopkeeper profit margins'
                              : 'Show shopkeeper profit margins',
                      style: IconButton.styleFrom(
                        foregroundColor: Colors.white,
                        disabledForegroundColor:
                            Colors.white.withValues(alpha: .42),
                        backgroundColor: Colors.white.withValues(alpha: .14),
                        disabledBackgroundColor:
                            Colors.white.withValues(alpha: .06),
                      ),
                      onPressed:
                          _canToggleDealerMargins ? _toggleDealerMargins : null,
                      icon: Icon(
                        _showDealerMargins
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                    ),
                  ]
                : null,
          ),
          body: SafeArea(
            top: false,
            child: Form(
              key: _form,
              child: ListView(
                key: const ValueKey('minipos-checkout-list'),
                padding: const EdgeInsets.all(16),
                children: [
                  if (_stage == MiniPosCheckoutStage.customerMobile) ...[
                    Text('Check payment options',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 6),
                    const Text(
                      'Enter the customer mobile number to get the available plans.',
                      style: TextStyle(color: Colors.black54),
                    ),
                    const SizedBox(height: 16),
                    _field(_phone, 'Mobile number',
                        keyName: 'customer-phone',
                        keyboard: TextInputType.phone,
                        prefix: '+91 ',
                        formatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(10),
                        ],
                        validator: (value) =>
                            RegExp(r'^[6-9]\d{9}$').hasMatch(value ?? '')
                                ? null
                                : 'Enter a valid 10-digit mobile number'),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        key: const ValueKey('check-payment-options'),
                        onPressed:
                            _loadingQuote ? null : _continueToPaymentOptions,
                        icon: _loadingQuote
                            ? const SizedBox.square(
                                dimension: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.arrow_forward),
                        label: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(_loadingQuote
                              ? 'Checking options…'
                              : 'View payment options'),
                        ),
                      ),
                    ),
                  ] else if (_stage == MiniPosCheckoutStage.review) ...[
                    if (_quoteToken == null) ...[
                      if (_loadingQuote) ...[
                        const Center(child: CircularProgressIndicator()),
                        const SizedBox(height: 12),
                        const Center(
                            child: Text('Calculating payment options…')),
                      ] else
                        FilledButton.icon(
                          key: const ValueKey('calculate-options'),
                          onPressed: _calculateOffers,
                          icon: const Icon(Icons.refresh),
                          label: const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: Text('Retry payment options'),
                          ),
                        ),
                    ] else ...[
                      if (_product != null) _productSummary(),
                      _paymentModeSelector(),
                      const SizedBox(height: 12),
                      _planList(),
                    ],
                  ] else ...[
                    Text('Order information',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 12),
                    _field(
                      _phone,
                      'Mobile number',
                      keyName: 'customer-phone-summary',
                      keyboard: TextInputType.phone,
                      prefix: '+91 ',
                      enabled: false,
                    ),
                    _field(
                      _invoiceNo,
                      'Invoice No. (optional)',
                      keyName: 'customer-invoice-no',
                      formatters: [LengthLimitingTextInputFormatter(80)],
                    ),
                    _field(
                      _remarks,
                      'Remarks (optional)',
                      keyName: 'customer-remarks',
                      keyboard: TextInputType.multiline,
                      maxLines: 3,
                      formatters: [LengthLimitingTextInputFormatter(500)],
                    ),
                    _paymentActions(),
                  ],
                ],
              ),
            ),
          ),
        ),
      );

  void _schedulePaymentOptionsRecalculation() {
    if (_selectedOffer != null || _stage != MiniPosCheckoutStage.review) return;
    _paymentOptionsDebounce?.cancel();
    if (!_recalculationScheduled) {
      setState(() => _recalculationScheduled = true);
    }
    _paymentOptionsDebounce =
        Timer(const Duration(milliseconds: 700), () async {
      if (!mounted) return;
      setState(() => _recalculationScheduled = false);
      await _recalculatePaymentOptions();
    });
  }

  Future<void> _recalculatePaymentOptions() async {
    if (_loadingQuote ||
        _recalculatingMop ||
        _recalculatingDirectPayment ||
        _selectedOffer != null) {
      return;
    }

    var dealerCashbackPaise = _dealerCashbackPaise;
    int? sellingPricePaise;
    String? reducedMopError;
    final mopPaise = int.tryParse('${_product?['mop_paise'] ?? ''}');
    final rupees = double.tryParse(_reducedMopAmount.text.trim());
    final amountPaise = rupees == null ? null : (rupees * 100).round();
    if (mopPaise == null || amountPaise == null || amountPaise <= 0) {
      reducedMopError = 'Enter a valid amount to pay.';
    } else if (amountPaise > mopPaise) {
      sellingPricePaise = amountPaise;
      dealerCashbackPaise = 0;
    } else if (amountPaise < mopPaise &&
        _paymentMode != MiniPosPaymentMode.card &&
        !_allowMopReduction) {
      reducedMopError = 'Reducing the amount below MOP is disabled.';
    } else {
      dealerCashbackPaise = mopPaise - amountPaise;
      final maximumReduction = _maximumDealerCashbackPaise;
      if (maximumReduction != null && dealerCashbackPaise > maximumReduction) {
        reducedMopError =
            'Minimum reduced MOP is ${miniPosMoney(mopPaise - maximumReduction)}.';
      }
    }

    if (reducedMopError != null) {
      setState(() {
        _reducedMopError = reducedMopError;
      });
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _recalculatingMop = true;
      _recalculatingDirectPayment = true;
      _reducedMopError = null;
    });
    try {
      await _calculateOffers(
        dealerCashbackPaise: dealerCashbackPaise,
        sellingPricePaise: sellingPricePaise,
        // The simplified flow sends the complete entered amount through the
        // selected gateway method; no separate direct receipt is created.
        directPaymentPaise: 0,
      );
    } finally {
      if (mounted) {
        setState(() {
          _recalculatingMop = false;
          _recalculatingDirectPayment = false;
        });
      }
    }
  }

  Widget _productSummary() => Container(
        key: const ValueKey('quote-product-summary'),
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: const Color(0xFFF5FAFB),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.primary.withValues(alpha: .22)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${_product!['product_title'] ?? 'Device'}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700)),
          if ('${_product!['variant_title'] ?? ''}'.trim().isNotEmpty)
            Text('${_product!['variant_title']}',
                maxLines: 2, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 6),
          _summaryRow('MOP', _product!['mop_paise'], strong: true),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('reduced-mop-input'),
            controller: _reducedMopAmount,
            enabled:
                !_loadingQuote && !_recalculatingMop && _selectedOffer == null,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                RegExp(r'^\d{0,7}(\.\d{0,2})?'),
              ),
            ],
            decoration: InputDecoration(
              labelText: 'Amount to pay',
              helperText:
                  'Payment options update automatically after you stop typing.',
              prefixText: '₹ ',
              errorText: _reducedMopError,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) {
              if (_reducedMopError != null) {
                setState(() => _reducedMopError = null);
              }
              _schedulePaymentOptionsRecalculation();
            },
          ),
          if (_recalculationScheduled ||
              _recalculatingMop ||
              _recalculatingDirectPayment ||
              _loadingQuote) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(
              key: ValueKey('automatic-recalculation-progress'),
              minHeight: 3,
            ),
            const SizedBox(height: 6),
            const Text(
              'Updating payment options…',
              style: TextStyle(color: Colors.black54, fontSize: 12),
            ),
          ],
        ]),
      );

  Widget _paymentModeSelector() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Payment type', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<MiniPosPaymentMode>(
              key: const ValueKey('payment-mode-selector'),
              segments: [
                ButtonSegment(
                  value: MiniPosPaymentMode.emi,
                  label: Text(
                    'Card EMI',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, height: 1.05),
                  ),
                ),
                const ButtonSegment(
                    value: MiniPosPaymentMode.card, label: Text('Full Swipe')),
                if (_hasFinanceOffers)
                  const ButtonSegment(
                      value: MiniPosPaymentMode.finance,
                      label: Text('Cardless EMI',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 11))),
              ],
              selected: {_paymentMode},
              style: ButtonStyle(
                backgroundColor: WidgetStateProperty.resolveWith((states) =>
                    states.contains(WidgetState.selected)
                        ? AppColors.primary
                        : Colors.white),
                foregroundColor: WidgetStateProperty.resolveWith((states) =>
                    states.contains(WidgetState.selected)
                        ? Colors.white
                        : AppColors.primary),
                side: WidgetStatePropertyAll(
                  BorderSide(color: AppColors.primary),
                ),
              ),
              onSelectionChanged: _selectedOffer == null &&
                      !_recalculationScheduled &&
                      !_loadingQuote
                  ? (value) => _changePaymentMode(value.first)
                  : null,
              showSelectedIcon: false,
            ),
          ),
          const SizedBox(height: 6),
        ],
      );

  Widget _planList() {
    final rows = _visibleOffers;
    if (rows.isEmpty) {
      if (_paymentMode == MiniPosPaymentMode.finance) {
        return Container(
          key: const ValueKey('cardless-emi-empty'),
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFF5FAFB),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.primary.withValues(alpha: .22),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.account_balance_outlined,
                  color: AppColors.primary, size: 28),
              const SizedBox(height: 8),
              const Text(
                'No Cardless EMI plans',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              const Text(
                'No Cardless EMI plan is available right now. You can try EMI or Card.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.black54),
              ),
            ],
          ),
        );
      }
      if (_isEmiMode && !_hostedEmiBindingAvailable) {
        return Container(
          key: const ValueKey('hosted-emi-unavailable'),
          width: double.infinity,
          margin: const EdgeInsets.symmetric(vertical: 16),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF3E0),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFFCC80)),
          ),
          child: const Text(
            'EMI plans are not available for this payment right now. You can continue with Card payment.',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        );
      }
      return Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Text(switch (_paymentMode) {
          MiniPosPaymentMode.card => 'Card payment is not available right now.',
          MiniPosPaymentMode.emi =>
            'No Cost EMI plan is available for this payment.',
          MiniPosPaymentMode.finance =>
            'No Cardless EMI plan is available for this payment.',
        }),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Payment options', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      Text(
        switch (_paymentMode) {
          MiniPosPaymentMode.card =>
            'Enter the amount to collect from the customer.',
          MiniPosPaymentMode.emi => _automaticCashbackEnabled
              ? 'Choose a No Cost EMI estimate with an interest offset. Final eligibility is confirmed in the gateway.'
              : 'Choose a No Cost EMI estimate. Final eligibility is confirmed in the gateway.',
          MiniPosPaymentMode.finance =>
            'Choose a Cardless EMI estimate. Final eligibility is confirmed in the gateway.',
        },
        style: const TextStyle(color: Colors.black54),
      ),
      if (_isEmiMode && !_hostedEmiBindingAvailable)
        Container(
          key: const ValueKey('hosted-emi-unavailable'),
          width: double.infinity,
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF3E0),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFFFCC80)),
          ),
          child: const Text(
            'EMI plans are not available for this payment right now. You can continue with Card payment.',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      const SizedBox(height: 8),
      if (_isEmiMode)
        ..._emiBankCards(rows)
      else
        for (final offer in rows) _planCard(offer),
    ]);
  }

  List<Widget> _emiBankCards(List<Map<String, dynamic>> offers) {
    final banks = _groupOffersByBank(offers).entries.toList(growable: false);
    return [
      for (var index = 0; index < banks.length; index++)
        Builder(builder: (context) {
          final bankOffers = banks[index].value;
          final monthlyValues = bankOffers
              .map((offer) =>
                  int.tryParse('${offer['monthly_emi_paise'] ?? ''}'))
              .whereType<int>()
              .where((value) => value > 0)
              .toList(growable: false);
          final lowestMonthly = monthlyValues.isEmpty
              ? null
              : monthlyValues.reduce((a, b) => a < b ? a : b);
          return Card(
            key: ValueKey('emi-bank-${_offerBankName(bankOffers.first)}'),
            margin: const EdgeInsets.only(bottom: 10),
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
              side: const BorderSide(color: Color(0xFFDCE3E6)),
              borderRadius: BorderRadius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              key: PageStorageKey<String>('emi-bank-${banks[index].key}'),
              // Keep No Cost EMI banks collapsed on first load so the dealer
              // can scan the full bank list before choosing one. Preserve the
              // existing Cardless EMI convenience of opening its first result.
              initiallyExpanded:
                  _paymentMode == MiniPosPaymentMode.finance && index == 0,
              leading: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: .10),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.account_balance_outlined,
                    color: AppColors.primary, size: 21),
              ),
              title: Text(
                _offerBankName(bankOffers.first),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                lowestMonthly == null
                    ? '${bankOffers.length} ${bankOffers.length == 1 ? 'plan' : 'plans'}'
                    : 'EMI from ${miniPosMoney(lowestMonthly)} / month',
                style: const TextStyle(color: Colors.black54, fontSize: 12),
              ),
              iconColor: AppColors.primary,
              collapsedIconColor: AppColors.primary,
              shape: const Border(),
              collapsedShape: const Border(),
              tilePadding: const EdgeInsets.symmetric(horizontal: 14),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              children: [
                for (final offer in bankOffers)
                  _planCard(offer, showBankName: false),
              ],
            ),
          );
        }),
    ];
  }

  Widget _emiPlanTile(Map<String, dynamic> offer) {
    final id = '${offer['offer_id']}';
    final selected = id == _selectedOfferId;
    final months = int.tryParse('${offer['tenure_months'] ?? 0}') ?? 0;
    final monthly = offer['monthly_emi_paise'];
    final interestRate = _interestRateText(offer);
    final cashback = int.tryParse('${offer['cashback_paise'] ?? 0}') ?? 0;
    final disabled = _selecting ||
        _recalculationScheduled ||
        _loadingQuote ||
        _recalculatingMop ||
        _recalculatingDirectPayment;

    return Card(
      key: ValueKey('offer-$id'),
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: selected
              ? AppColors.primary
              : AppColors.primary.withValues(alpha: .20),
          width: selected ? 1.4 : 1,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        label: '$months month EMI plan',
        child: InkWell(
          key: ValueKey('use-estimate-$id'),
          onTap: disabled ? null : () => _handleOfferSelection(offer),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        '${miniPosMoney(monthly)} × $months Months',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    IconButton(
                      key: ValueKey('offer-info-$id'),
                      visualDensity: VisualDensity.compact,
                      tooltip: 'View payout and charges',
                      onPressed: () => _showChargeBreakdown(offer),
                      icon: const Icon(Icons.info_outline, size: 20),
                    ),
                    if (_selecting && selected)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: SizedBox.square(
                          dimension: 17,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else
                      Icon(Icons.chevron_right_rounded,
                          color: disabled ? Colors.black26 : AppColors.primary),
                  ],
                ),
                if (interestRate != null)
                  Text(
                    'Interest @ $interestRate',
                    key: ValueKey('interest-badge-$id'),
                    style: const TextStyle(
                      color: Colors.black54,
                      fontSize: 12,
                    ),
                  ),
                if (_automaticCashbackEnabled && cashback > 0) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _planBenefitChip('Interest cashback', cashback),
                    ],
                  ),
                ],
                if (_showDealerMargins) ...[
                  const SizedBox(height: 8),
                  _dealerProfitHighlight(id, offer),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _planBenefitChip(String label, int amountPaise) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: AppColors.primary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              miniPosMoney(amountPaise),
              style: TextStyle(
                color: AppColors.primary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );

  Widget _planCard(
    Map<String, dynamic> offer, {
    bool showBankName = true,
  }) {
    final id = '${offer['offer_id']}';
    final selected = id == _selectedOfferId;
    final type = _planType(offer);
    final months = int.tryParse('${offer['tenure_months'] ?? 0}') ?? 0;
    final isEmiPlan = months > 0;
    if (isEmiPlan) return _emiPlanTile(offer);
    final interestRate = _interestRateText(offer);
    final title = type == 'CARD' ? 'Card payment' : '$months-month estimate';
    final planSubtitle =
        '${offer['provider_plan_label'] ?? offer['plan_label'] ?? ''}'.trim();
    final normalizedTitle =
        title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
    final normalizedSubtitle =
        planSubtitle.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
    final showPlanSubtitle = planSubtitle.isNotEmpty &&
        !normalizedSubtitle.startsWith(normalizedTitle);
    return Card(
      key: ValueKey('offer-$id'),
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: isEmiPlan
          ? Colors.transparent
          : selected
              ? const Color(0xFFF0F8F8)
              : Colors.white,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: selected
              ? AppColors.primary
              : isEmiPlan
                  ? AppColors.primary.withValues(alpha: .45)
                  : const Color(0xFFDCE3E6),
          width: selected ? 1.5 : 1,
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              IconButton(
                key: ValueKey('offer-info-$id'),
                visualDensity: VisualDensity.compact,
                tooltip: 'View payout and charges',
                onPressed: () => _showChargeBreakdown(offer),
                icon: const Icon(Icons.info_outline, size: 21),
              ),
            ]),
            if (months > 0 && interestRate != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  key: ValueKey('interest-badge-$id'),
                  margin: const EdgeInsets.only(bottom: 5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: .12),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: .55),
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    interestRate,
                    style: TextStyle(
                      color: AppColors.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            if (showBankName &&
                '${offer['provider_bank_name'] ?? offer['bank_name'] ?? ''}'
                    .trim()
                    .isNotEmpty)
              Text(
                '${offer['provider_bank_name'] ?? offer['bank_name']}',
                style: const TextStyle(color: Colors.black54),
              ),
            if (showPlanSubtitle)
              Text(
                planSubtitle,
                style: const TextStyle(color: Colors.black54),
              ),
            const SizedBox(height: 6),
            if (type == 'CARD')
              _summaryRow(
                'Amount to pay',
                offer['gateway_amount_paise'] ??
                    offer['card_amount_paise'] ??
                    offer['customer_payable_paise'],
                strong: true,
              )
            else
              _summaryRow(
                'Card amount',
                offer['card_amount_paise'] ?? offer['customer_payable_paise'],
                strong: true,
              ),
            if (months > 0 && offer['monthly_emi_paise'] != null)
              _summaryRow('Monthly payment', offer['monthly_emi_paise']),
            if (_automaticCashbackEnabled &&
                type != 'CARD' &&
                offer['cashback_paise'] != null)
              _summaryRow('Cashback', offer['cashback_paise']),
            if (_showDealerMargins) _dealerProfitHighlight(id, offer),
            if (_selectedOffer == null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  key: ValueKey('use-estimate-$id'),
                  onPressed: _selecting ||
                          _recalculationScheduled ||
                          _loadingQuote ||
                          _recalculatingMop ||
                          _recalculatingDirectPayment ||
                          _recalculatingCardAmount
                      ? null
                      : () => type == 'CARD'
                          ? _continueCardPayment(offer)
                          : _handleOfferSelection(offer),
                  icon: (_selecting || _recalculatingCardAmount) && selected
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_circle_outline, size: 18),
                  label:
                      Text((_selecting || _recalculatingCardAmount) && selected
                          ? 'Selecting…'
                          : type == 'CARD'
                              ? 'Continue'
                              : 'Select Plan'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _paymentActions() => Padding(
        padding: const EdgeInsets.only(top: 18),
        child: Column(children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('pay-now'),
              onPressed:
                  _startingPayment || _verifyingPayment ? null : _startPayment,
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
            'The customer selects the final card, bank and EMI tenure securely in the gateway. This estimate does not preselect a gateway plan.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.black54),
          ),
          if (_hasPendingPayment) ...[
            const SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
              OutlinedButton(
                key: const ValueKey('check-payment-status'),
                onPressed: _verifyingPayment ? null : () => _verifyPayment(),
                child: Text(
                    _verifyingPayment ? 'Checking…' : 'Check payment status'),
              ),
              TextButton(
                key: const ValueKey('cancel-payment-attempt'),
                onPressed: _cancellingPayment ? null : _cancelPayment,
                child: Text(_cancellingPayment
                    ? 'Cancelling…'
                    : 'Cancel payment attempt'),
              ),
            ]),
          ],
        ]),
      );

  Widget _summaryRow(
    String label,
    dynamic paise, {
    bool strong = false,
    bool masked = false,
    Key? valueKey,
  }) {
    if (paise == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(masked ? '••••' : miniPosMoney(paise),
              key: valueKey,
              textAlign: TextAlign.end,
              style: TextStyle(
                  fontWeight: strong ? FontWeight.w700 : FontWeight.w500)),
        ),
      ]),
    );
  }

  Widget _breakdownSummarySection({
    required String title,
    required List<Widget> children,
    Key? key,
  }) =>
      Container(
        key: key,
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .72),
          border: Border.all(
            color: AppColors.primary.withValues(alpha: .16),
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                color: AppColors.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 7),
            ...children,
          ],
        ),
      );

  Widget _dealerProfitHighlight(
    String offerId,
    Map<String, dynamic> offer, {
    String label = 'Shopkeeper profit margin',
    bool revealed = true,
    VoidCallback? onVisibilityPressed,
  }) =>
      Container(
        key: ValueKey('dealer-profit-highlight-$offerId'),
        width: double.infinity,
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: AppColors.primary.withValues(alpha: .09),
          border: Border.all(
            color: AppColors.primary.withValues(alpha: .28),
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                revealed ? _dealerProfitText(offer) : '••••',
                key: ValueKey('dealer-profit-value-$offerId'),
                textAlign: TextAlign.end,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (onVisibilityPressed != null) ...[
              const SizedBox(width: 4),
              IconButton(
                key: ValueKey('dealer-profit-visibility-$offerId'),
                tooltip: revealed ? 'Hide your profit' : 'Show your profit',
                visualDensity: VisualDensity.compact,
                onPressed: onVisibilityPressed,
                icon: Icon(
                  revealed
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 20,
                ),
              ),
            ],
          ],
        ),
      );

  int? _convenienceFeePaise(Map<String, dynamic> offer) {
    final explicit =
        num.tryParse('${offer['convenience_fee_paise'] ?? ''}'.trim());
    if (explicit != null) return explicit.round();
    // Compatibility for quotes created before the backend exposed the
    // separated field. Total GPF already includes the platform component.
    final total = num.tryParse('${offer['total_gpf_paise'] ?? ''}'.trim());
    final platform =
        num.tryParse('${offer['gowelmart_margin_paise'] ?? ''}'.trim());
    if (total == null || platform == null) return null;
    return (total - platform).clamp(0, double.maxFinite).round();
  }

  String _dealerProfitText(Map<String, dynamic> offer) {
    final profitPaise =
        num.tryParse('${offer['dealer_profit_paise'] ?? ''}'.trim());
    final percentage =
        num.tryParse('${offer['dealer_profit_margin_percent'] ?? ''}'.trim());
    if (percentage != null) {
      final margin = '${percentage.toStringAsFixed(2)}%';
      return profitPaise == null
          ? margin
          : '${miniPosMoney(profitPaise)} ($margin)';
    }

    final basisPoints = num.tryParse(
      '${offer['dealer_profit_margin_bps'] ?? offer['dealer_margin_bps'] ?? ''}'
          .trim(),
    );
    final margin = basisPoints == null
        ? null
        : '${(basisPoints / 100).toStringAsFixed(2)}%';
    if (profitPaise == null) return margin ?? 'Not available';
    if (margin == null) return miniPosMoney(profitPaise);
    return '${miniPosMoney(profitPaise)} ($margin)';
  }

  String? _interestRateText(Map<String, dynamic> offer) {
    final selectedRate = offer['selected_rate'];
    final basisPoints = num.tryParse(
      '${offer['annual_interest_bps'] ?? (selectedRate is Map ? selectedRate['annual_interest_bps'] : null) ?? ''}'
          .trim(),
    );
    if (basisPoints == null) return null;
    return '${(basisPoints / 100).toStringAsFixed(2)}% p.a.';
  }

  Future<void> _showChargeBreakdown(Map<String, dynamic> offer) async {
    final months = int.tryParse('${offer['tenure_months'] ?? 0}') ?? 0;
    final interestRate = _interestRateText(offer);
    final noCost = MiniPosNoCostSummary.fromOffer(
      offer,
      automaticCashbackEnabled: _automaticCashbackEnabled,
    );
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (sheetContext) => MiniPosTheme(
        child: StatefulBuilder(
          builder: (sheetContext, _) => FractionallySizedBox(
            heightFactor: .72,
            child: Container(
              key: const ValueKey('charge-breakdown-drawer'),
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
              decoration: const BoxDecoration(
                gradient: AppColors.linearGradient,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: .45),
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        margin: const EdgeInsets.only(right: 10),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.receipt_long_outlined,
                            color: AppColors.primary, size: 22),
                      ),
                      Expanded(
                        child: Text('Payment summary',
                            style: Theme.of(sheetContext)
                                .textTheme
                                .titleLarge
                                ?.copyWith(
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w700)),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: Icon(Icons.close, color: AppColors.primary),
                      ),
                    ]),
                    const Text(
                      'Private shopkeeper view. Use this to understand the payout and charges.',
                      style: TextStyle(color: Colors.black54),
                    ),
                    if (months > 0 && interestRate != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        key: ValueKey(
                          'breakdown-interest-badge-${offer['offer_id']}',
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: .12),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: .55),
                          ),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          interestRate,
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(children: [
                          if (noCost != null)
                            _breakdownSummarySection(
                              key:
                                  const ValueKey('no-cost-emi-summary-section'),
                              title: 'No Cost EMI estimate',
                              children: [
                                _summaryRow(
                                    'Sale amount', noCost.saleAmountPaise),
                                _summaryRow(
                                    'Loan amount', noCost.loanAmountPaise),
                                _summaryRow(
                                    'Estimated interest', noCost.interestPaise),
                                _summaryRow(
                                    'Amount due in ${noCost.tenureMonths} months',
                                    noCost.totalRepaymentPaise),
                                _summaryRow(
                                    'Monthly payment', noCost.monthlyEmiPaise),
                                _summaryRow('EMI interest cashback (upfront)',
                                    noCost.emiBenefitPaise),
                                _summaryRow(
                                    'Effective cost', noCost.effectiveCostPaise,
                                    strong: true),
                                const SizedBox(height: 4),
                                const Text(
                                  'The EMI benefit reduces the loan amount; it is not paid again as cashback. The bank confirms the final EMI at checkout.',
                                  style: TextStyle(
                                      color: Colors.black54, fontSize: 11),
                                ),
                              ],
                            )
                          else ...[
                            _summaryRow(
                              'Customer pays',
                              offer['card_amount_paise'] ??
                                  offer['customer_payable_paise'],
                              strong: true,
                            ),
                            if (months > 0 &&
                                offer['monthly_emi_paise'] != null)
                              _summaryRow('Monthly payment',
                                  offer['monthly_emi_paise']),
                          ],
                          const SizedBox(height: 14),
                          _breakdownSummarySection(
                            key: const ValueKey('payout-summary-section'),
                            title: 'Payout summary',
                            children: [
                              _summaryRow(
                                'Final payout',
                                offer['final_dealer_payout_paise'] ??
                                    offer['quoted_dealer_payout_paise'] ??
                                    offer['dealer_payout_paise'],
                                strong: true,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _breakdownSummarySection(
                            key: const ValueKey('charges-summary-section'),
                            title: 'Charges summary',
                            children: [
                              _summaryRow('Convenience fee',
                                  _convenienceFeePaise(offer)),
                              _summaryRow(
                                'Platform fee (GST inclusive)',
                                offer['gowelmart_margin_paise'],
                              ),
                            ],
                          ),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Done'),
                      ),
                    ),
                  ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? keyName,
    TextInputType? keyboard,
    String? prefix,
    int maxLines = 1,
    List<TextInputFormatter>? formatters,
    String? Function(String?)? validator,
    bool? enabled,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          key: ValueKey(keyName ?? 'field-$label'),
          enabled: enabled ??
              ((_stage == MiniPosCheckoutStage.customerMobile ||
                      _stage == MiniPosCheckoutStage.customerInfo) &&
                  !_startingPayment &&
                  !_hasPendingPayment),
          controller: controller,
          keyboardType: keyboard,
          maxLines: maxLines,
          inputFormatters: formatters,
          validator: validator,
          textCapitalization: keyboard == TextInputType.phone
              ? TextCapitalization.none
              : TextCapitalization.words,
          decoration: InputDecoration(
              labelText: label,
              prefixText: prefix,
              counterText: '',
              border: const OutlineInputBorder()),
        ),
      );
}
