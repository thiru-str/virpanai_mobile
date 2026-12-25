import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:waioz/api/api_service.dart';
import 'package:waioz/utility/app_colors.dart';
import 'package:waioz/utility/app_utils.dart';
import 'package:waioz/utility/currency_util.dart';
import 'package:waioz/utility/ui_typography.dart';

const Color _kScaffoldBg = Color(0xFFF9F9FB);
const Color _kHairline = Color(0xFFE5E7EC);

/// The shopper's subscribe-and-save subscriptions (backend extension
/// `subscriptions`): pause, resume, skip, change or cancel, pay a delivery
/// that waits for payment, and approve Razorpay autopay.
class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage({super.key});

  @override
  State<SubscriptionsPage> createState() => _SubscriptionsPageState();
}

class _SubscriptionsPageState extends State<SubscriptionsPage> {
  List<Map<String, dynamic>> _subs = [];
  Map<String, dynamic> _options = {};
  bool _loading = true;
  String? _error;
  bool _showCancelled = false;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _subs.isEmpty;
      _error = null;
    });
    try {
      final body = await ApiService().listSubscriptions(context);
      if (!mounted) return;
      setState(() {
        _subs = ((body['subscriptions'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList();
        _options = body['options'] is Map
            ? Map<String, dynamic>.from(body['options'])
            : {};
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? e.message : 'Could not load your subscriptions';
      });
    }
  }

  Future<void> _act(Map<String, dynamic> sub, Map<String, dynamic> body,
      String done) async {
    final id = '${sub['id']}';
    setState(() => _busy.add(id));
    try {
      await ApiService().subscriptionAction(context, id, body);
      AppUtils.showToast(done);
      await _load();
    } catch (e) {
      AppUtils.showToast(e is ApiException ? e.message : 'That did not work, try again');
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      AppUtils.showToast('Could not open the payment page');
    }
  }

  Future<void> _startAutopay(Map<String, dynamic> sub) async {
    final id = '${sub['id']}';
    setState(() => _busy.add(id));
    try {
      final body = await ApiService().startSubscriptionAutopay(context, id);
      final url = (body['short_url'] ?? body['autopay_url'])?.toString();
      if (url != null && url.isNotEmpty) await _open(url);
      await _load();
    } catch (e) {
      AppUtils.showToast(e is ApiException ? e.message : 'Could not start autopay');
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _refreshAutopay(Map<String, dynamic> sub) async {
    final id = '${sub['id']}';
    setState(() => _busy.add(id));
    try {
      await ApiService().refreshSubscriptionAutopay(context, id);
      await _load();
    } catch (e) {
      AppUtils.showToast(e is ApiException ? e.message : 'Could not check autopay');
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = _subs.where((s) => s['status'] != 'cancelled').toList();
    final cancelled = _subs.where((s) => s['status'] == 'cancelled').toList();
    return Scaffold(
      backgroundColor: _kScaffoldBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: AppColors.primary),
        title: Text(
          'My subscriptions',
          style: UiTypography.cardTitle(color: Colors.black87)
              .copyWith(fontSize: 20, height: 1.25, letterSpacing: -0.2),
        ),
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: _load,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  if (_error != null)
                    _message(_error!)
                  else if (_subs.isEmpty)
                    _message(
                        'You have no subscriptions yet. Choose "Subscribe" on a product page to get it delivered on repeat.')
                  else ...[
                    if (live.isEmpty)
                      _message('You have no active subscriptions.'),
                    for (final s in live) _card(s),
                    if (cancelled.isNotEmpty)
                      TextButton(
                        onPressed: () =>
                            setState(() => _showCancelled = !_showCancelled),
                        child: Text(
                          _showCancelled
                              ? 'Hide cancelled (${cancelled.length})'
                              : 'Show cancelled (${cancelled.length})',
                          style: TextStyle(color: AppColors.primary),
                        ),
                      ),
                    if (_showCancelled)
                      for (final s in cancelled) _card(s),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _message(String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 8),
        child: Text(text,
            textAlign: TextAlign.center,
            style: UiTypography.cardSubtitle(color: Colors.black54)
                .copyWith(fontSize: 15, height: 1.5)),
      );

  String _date(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}');
    return d == null ? '' : DateFormat('d MMM yyyy').format(d.toLocal());
  }

  String _payment(Map<String, dynamic> s) {
    if (s['payment_mode'] == 'autopay') {
      return s['autopay_status'] == 'active'
          ? 'Razorpay autopay'
          : 'Razorpay autopay, waiting for approval';
    }
    switch (s['payment_method']) {
      case 'wallet':
        return 'Wallet balance';
      case 'link':
        return 'Payment link for each delivery';
      default:
        return 'Cash on delivery';
    }
  }

  String _cycleStatus(String? status) {
    switch (status) {
      case 'placed':
      case 'paid':
        return 'Order placed';
      case 'awaiting_payment':
        return 'Waiting for payment';
      case 'skipped':
        return 'Skipped';
      case 'failed':
        return 'Could not be placed';
      case 'expired':
        return 'Payment link expired';
      default:
        return status ?? '';
    }
  }

  String _address(dynamic a) {
    if (a is! Map) return '';
    return [a['address_1'], a['address_2'], a['city'], a['postal_code']]
        .where((x) => x != null && '$x'.trim().isNotEmpty)
        .join(', ');
  }

  Widget _card(Map<String, dynamic> s) {
    final id = '${s['id']}';
    final status = '${s['status']}';
    final active = status == 'active';
    final paused = status == 'paused';
    final busy = _busy.contains(id);
    final autopay = s['payment_mode'] == 'autopay';
    final cycles = ((s['cycles'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final awaiting = cycles.firstWhere(
        (c) => c['status'] == 'awaiting_payment' && c['pay_link'] != null,
        orElse: () => {});
    final discount = (s['discount_percent'] as num?) ?? 0;
    final badge = active
        ? ('Active', const Color(0xFFE7F7F0), const Color(0xFF1A7F55))
        : paused
            ? ('Paused', const Color(0xFFFFF4E0), const Color(0xFF9A6200))
            : ('Cancelled', const Color(0xFFF1F2F4), Colors.black54);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  width: 64,
                  height: 64,
                  color: const Color(0xFFF4F5F7),
                  child: (s['thumbnail'] ?? '').toString().isEmpty
                      ? null
                      : Image.network('${s['thumbnail']}',
                          fit: BoxFit.contain,
                          cacheWidth: 192,
                          errorBuilder: (_, __, ___) => const SizedBox()),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${s['product_title'] ?? ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UiTypography.cardTitle(color: Colors.black87)),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if ((s['variant_title'] ?? '').toString().isNotEmpty &&
                            s['variant_title'] != 'Default variant')
                          s['variant_title'],
                        'Qty ${s['quantity']}',
                        '${s['frequency_label'] ?? ''}'.toLowerCase(),
                        if (discount > 0)
                          '${discount % 1 == 0 ? discount.toInt() : discount}% off',
                      ].join(', '),
                      style: UiTypography.cardSubtitle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: badge.$2, borderRadius: BorderRadius.circular(6)),
                child: Text(badge.$1,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: badge.$3)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (active && s['next_order_at'] != null)
            _row('Next delivery', _date(s['next_order_at'])),
          if (paused)
            _row(
                'Paused',
                s['paused_until'] != null
                    ? 'until ${_date(s['paused_until'])}'
                    : 'until you resume'),
          if (status == 'cancelled' && s['cancelled_at'] != null)
            _row('Cancelled on', _date(s['cancelled_at'])),
          _row('Payment', _payment(s)),
          if (_address(s['shipping_address']).isNotEmpty)
            _row('Deliver to', _address(s['shipping_address'])),
          if ((s['last_error'] ?? '').toString().isNotEmpty && active)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('${s['last_error']}',
                  style: const TextStyle(color: Color(0xFFB42318), fontSize: 13)),
            ),
          if (awaiting.isNotEmpty) ...[
            const SizedBox(height: 10),
            _primary(
                'Pay ${awaiting['amount'] == null ? '' : CurrencyUtil.appendCurrency('${awaiting['amount']}')} for this delivery'
                    .replaceAll('  ', ' '),
                busy ? null : () => _open('${awaiting['pay_link']}')),
          ],
          if (autopay && s['autopay_status'] == 'pending' && status != 'cancelled') ...[
            const SizedBox(height: 10),
            _primary('Approve autopay',
                busy ? null : () => _startAutopay(s)),
            TextButton(
              onPressed: busy ? null : () => _refreshAutopay(s),
              child: Text("I've approved it",
                  style: TextStyle(color: AppColors.primary)),
            ),
          ],
          if (status != 'cancelled') ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (active && !autopay)
                  _secondary('Skip next', busy, () async {
                    if (await _confirm('Skip the next delivery?',
                        'Your next delivery moves on by one cycle.', 'Skip')) {
                      _act(s, {'action': 'skip'}, 'Next delivery skipped');
                    }
                  }),
                if (active)
                  _secondary('Pause', busy,
                      () => _act(s, {'action': 'pause'}, 'Subscription paused')),
                if (paused)
                  _secondary('Resume', busy,
                      () => _act(s, {'action': 'resume'}, 'Subscription resumed')),
                _secondary('Change', busy, () => _change(s)),
                _secondary('Cancel', busy, () async {
                  if (await _confirm('Cancel this subscription?',
                      'No more deliveries will be placed. Orders already placed are not affected.',
                      'Cancel subscription')) {
                    _act(s, {'action': 'cancel'}, 'Subscription cancelled');
                  }
                }, danger: true),
              ],
            ),
          ],
          if (cycles.isNotEmpty) _history(cycles),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 108,
              child: Text(label,
                  style: UiTypography.cardSubtitle(color: Colors.black54)),
            ),
            Expanded(
              child: Text(value,
                  style: UiTypography.cardSubtitle(color: Colors.black87)),
            ),
          ],
        ),
      );

  Widget _primary(String label, VoidCallback? onTap) => SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            elevation: 0,
            minimumSize: const Size.fromHeight(46),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      );

  Widget _secondary(String label, bool busy, VoidCallback onTap,
          {bool danger = false}) =>
      OutlinedButton(
        onPressed: busy ? null : onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: danger ? const Color(0xFFB42318) : Colors.black87,
          side: const BorderSide(color: _kHairline),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
        child: Text(label),
      );

  Widget _history(List<Map<String, dynamic>> cycles) => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          title: Text('Delivery history',
              style: UiTypography.cardSubtitle(color: Colors.black87)
                  .copyWith(fontWeight: FontWeight.w600)),
          children: [
            for (final c in cycles)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(_date(c['scheduled_for']),
                          style: UiTypography.cardSubtitle(color: Colors.black87)),
                    ),
                    Text(
                      [
                        _cycleStatus(c['status'] as String?),
                        if (c['amount'] != null)
                          CurrencyUtil.appendCurrency('${c['amount']}'),
                      ].join(', '),
                      style: UiTypography.cardSubtitle(color: Colors.black54),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );

  Future<bool> _confirm(String title, String body, String yes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep it')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(yes, style: TextStyle(color: AppColors.primary))),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _change(Map<String, dynamic> s) async {
    final frequencies = ((_options['frequencies'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    final current = '${s['interval']}:${s['interval_count']}';
    if (!frequencies.any((f) => f['value'] == current)) {
      frequencies.insert(0, {
        'value': current,
        'label': s['frequency_label'] ?? current,
      });
    }
    final methods = <String>{
      ...((_options['payment_methods'] as List?) ?? const []).map((m) => '$m'),
      if (s['payment_mode'] != 'autopay') '${s['payment_method']}',
    }.toList();
    final maxQty = (_options['max_quantity'] as num?)?.toInt() ?? 20;
    int qty = (s['quantity'] as num?)?.toInt() ?? 1;
    String freq = current;
    String method = s['payment_mode'] == 'autopay'
        ? (methods.isEmpty ? 'cod' : methods.first)
        : '${s['payment_method']}';
    const methodLabels = {
      'cod': 'Cash on delivery',
      'wallet': 'Wallet balance',
      'link': 'Payment link for each delivery',
    };

    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Change subscription',
                    style: UiTypography.cardTitle(color: Colors.black87)
                        .copyWith(fontSize: 18)),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(child: Text('Quantity')),
                    IconButton(
                      onPressed: qty > 1 ? () => setSheet(() => qty--) : null,
                      icon: const Icon(Icons.remove_rounded),
                    ),
                    Text('$qty',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600)),
                    IconButton(
                      onPressed:
                          qty < maxQty ? () => setSheet(() => qty++) : null,
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text('Deliver'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in frequencies)
                      ChoiceChip(
                        label: Text('${f['label']}'),
                        selected: freq == f['value'],
                        showCheckmark: false,
                        selectedColor: AppColors.primary.withOpacity(0.12),
                        side: BorderSide(
                            color: freq == f['value']
                                ? AppColors.primary
                                : _kHairline),
                        onSelected: (_) =>
                            setSheet(() => freq = '${f['value']}'),
                      ),
                  ],
                ),
                if (methods.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const Text('Pay by'),
                  for (final m in methods)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: m,
                      groupValue: method,
                      activeColor: AppColors.primary,
                      title: Text(methodLabels[m] ?? m),
                      onChanged: (v) => setSheet(() => method = v ?? method),
                    ),
                ],
                if (s['payment_mode'] == 'autopay')
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'Saving a change stops Razorpay autopay. Each delivery is then paid the way you pick here.',
                      style: TextStyle(fontSize: 13, color: Colors.black54),
                    ),
                  ),
                const SizedBox(height: 16),
                _primary('Save changes', () {
                  final parts = freq.split(':');
                  Navigator.pop(ctx, {
                    'action': 'update',
                    'quantity': qty,
                    'interval': parts.first,
                    'interval_count': int.tryParse(parts.last) ?? 1,
                    if (methods.isNotEmpty) 'payment_method': method,
                  });
                }),
              ],
            ),
          ),
        ),
      ),
    );
    if (result != null) await _act(s, result, 'Changes saved');
  }
}
