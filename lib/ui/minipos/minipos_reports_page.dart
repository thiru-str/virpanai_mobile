import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:waioz/api/minipos_service.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';
import 'package:waioz/utility/app_colors.dart';

class MiniPosReportsPage extends StatefulWidget {
  const MiniPosReportsPage({super.key});

  @override
  State<MiniPosReportsPage> createState() => _MiniPosReportsPageState();
}

class _MiniPosReportsPageState extends State<MiniPosReportsPage> {
  static const _pageSize = 20;
  final List<Map<String, dynamic>> _rows = [];
  Map<String, dynamic> _summary = const {};
  late DateTime _from;
  late DateTime _to;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _from = DateTime(now.year, now.month, 1);
    _to = DateTime(now.year, now.month, now.day);
    _load();
  }

  String _apiDate(DateTime value) => DateFormat('yyyy-MM-dd').format(value);

  Future<Map<String, dynamic>> _request(int offset) =>
      MiniPosService.instance.get('minipos/reports/orders', query: {
        'from': _apiDate(_from),
        'to': _apiDate(_to),
        'limit': _pageSize,
        'offset': offset,
      });

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _request(0);
      final rows = List<Map<String, dynamic>>.from(data['rows'] ?? []);
      final summary = Map<String, dynamic>.from(data['summary'] ?? const {});
      if (!mounted) return;
      setState(() {
        _rows
          ..clear()
          ..addAll(rows);
        _summary = summary;
        _hasMore = _rows.length < ((data['count'] as num?)?.toInt() ?? 0);
      });
    } catch (error) {
      debugPrint('[EMI POS reports] Failed to load report: $error');
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final data = await _request(_rows.length);
      final rows = List<Map<String, dynamic>>.from(data['rows'] ?? []);
      if (!mounted) return;
      setState(() {
        _rows.addAll(rows);
        _hasMore = _rows.length < ((data['count'] as num?)?.toInt() ?? 0);
      });
    } catch (error) {
      if (mounted) miniPosMessage(context, error);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _pickDate(bool isFrom) async {
    final initial = isFrom ? _from : _to;
    final selected = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: isFrom ? 'Select start date' : 'Select end date',
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (isFrom) {
        _from = selected;
        if (_to.isBefore(_from)) _to = selected;
      } else {
        _to = selected;
        if (_from.isAfter(_to)) _from = selected;
      }
    });
  }

  @override
  Widget build(BuildContext context) => MiniPosScaffold(
        appBar: AppBar(title: const Text('EZY EMI reports')),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? MiniPosUnavailable(message: _error!, onRetry: _load)
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                      children: [
                        _DateFilter(
                          from: _from,
                          to: _to,
                          onPickFrom: () => _pickDate(true),
                          onPickTo: () => _pickDate(false),
                          onApply: _load,
                        ),
                        const SizedBox(height: 14),
                        MiniPosReportSummary(summary: _summary),
                        const SizedBox(height: 20),
                        Text('Sales',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        if (_rows.isEmpty)
                          const MiniPosEmpty(
                            icon: Icons.bar_chart_outlined,
                            title: 'No sales found',
                            message:
                                'No paid EZY EMI orders were found for this date range.',
                          )
                        else ...[
                          for (final row in _rows) _ReportOrderCard(row: row),
                          if (_hasMore)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: OutlinedButton(
                                onPressed: _loadingMore ? null : _loadMore,
                                child: _loadingMore
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2))
                                    : const Text('Load more'),
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
      );
}

class _DateFilter extends StatelessWidget {
  final DateTime from;
  final DateTime to;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;
  final VoidCallback onApply;

  const _DateFilter({
    required this.from,
    required this.to,
    required this.onPickFrom,
    required this.onPickTo,
    required this.onApply,
  });

  @override
  Widget build(BuildContext context) {
    final formatter = DateFormat('dd MMM yyyy');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Date range',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        LayoutBuilder(builder: (context, constraints) {
          final stack = constraints.maxWidth < 290 ||
              MediaQuery.textScalerOf(context).scale(14) > 20;
          final buttons = [
            _DateButton(
                label: 'From',
                value: formatter.format(from),
                onTap: onPickFrom),
            _DateButton(
                label: 'To', value: formatter.format(to), onTap: onPickTo),
          ];
          if (stack) {
            return Column(children: [
              buttons[0],
              const SizedBox(height: 10),
              buttons[1],
            ]);
          }
          return Row(children: [
            Expanded(child: buttons[0]),
            const SizedBox(width: 10),
            Expanded(child: buttons[1]),
          ]);
        }),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: onApply,
            icon: const Icon(Icons.filter_alt_outlined, size: 19),
            label: const Text('Apply date filter'),
          ),
        ),
      ]),
    );
  }
}

class _DateButton extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;
  const _DateButton(
      {required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          alignment: Alignment.centerLeft,
        ),
        child: Row(children: [
          const Icon(Icons.calendar_today_outlined, size: 17),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style:
                        const TextStyle(fontSize: 10, color: Colors.black54)),
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ]),
      );
}

class MiniPosReportSummary extends StatelessWidget {
  final Map<String, dynamic> summary;
  const MiniPosReportSummary({super.key, required this.summary});

  int _number(String key) => (summary[key] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    final directPayment = _number('direct_payment_paise');
    final gatewayPaid = _number('gateway_paid_paise');
    final items = [
      (
        'Orders / units',
        '${_number('order_count')} / ${_number('units')}',
        Icons.receipt_long_outlined
      ),
      (
        'Customer payments',
        miniPosMoney(_number('customer_paid_paise')),
        Icons.payments_outlined
      ),
      if (directPayment > 0)
        (
          'Received directly',
          miniPosMoney(directPayment),
          Icons.storefront_outlined
        ),
      if (directPayment > 0)
        (
          'Gateway payments',
          miniPosMoney(gatewayPaid),
          Icons.credit_card_outlined
        ),
      (
        'Final payout',
        miniPosMoney(_number('shopkeeper_payout_paise')),
        Icons.account_balance_wallet_outlined
      ),
      (
        'Cashback',
        miniPosMoney(_number('cashback_paise')),
        Icons.card_giftcard_outlined
      ),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final oneColumn = constraints.maxWidth < 280 ||
          MediaQuery.textScalerOf(context).scale(14) > 21;
      final width =
          oneColumn ? constraints.maxWidth : (constraints.maxWidth - 10) / 2;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final item in items)
            SizedBox(
              width: width,
              child: Container(
                constraints: const BoxConstraints(minHeight: 104),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.35)),
                ),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(item.$3, size: 20, color: AppColors.primary),
                      const SizedBox(height: 8),
                      Text(item.$1,
                          style: const TextStyle(
                              color: Colors.black54, fontSize: 11)),
                      const SizedBox(height: 3),
                      Text(item.$2,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700)),
                    ]),
              ),
            ),
        ],
      );
    });
  }
}

class _ReportOrderCard extends StatelessWidget {
  final Map<String, dynamic> row;
  const _ReportOrderCard({required this.row});

  String get _splitStatus {
    final value = '${row['split_status'] ?? 'pending'}'.toLowerCase();
    switch (value) {
      case 'completed':
        return 'Completed';
      case 'failed':
        return 'Failed';
      case 'processing':
        return 'Processing';
      case 'not_ready':
        return 'Not ready';
      default:
        return 'Pending';
    }
  }

  Color get _statusColor => _splitStatus == 'Completed'
      ? Colors.green.shade700
      : _splitStatus == 'Failed'
          ? Colors.red.shade700
          : Colors.orange.shade800;

  @override
  Widget build(BuildContext context) {
    final paidAt = DateTime.tryParse('${row['paid_at'] ?? ''}')?.toLocal();
    final invoice = '${row['invoice_no'] ?? ''}'.trim();
    final phone = '${row['end_customer_phone'] ?? ''}'.trim();
    final models = '${row['models'] ?? ''}'.trim();
    final cashback = (row['cashback_paise'] as num?)?.toInt() ?? 0;
    final directPayment = (row['direct_payment_paise'] as num?)?.toInt() ?? 0;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 7),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.45)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Text('Order ${miniPosOrderLabel(row)}',
                style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: _statusColor.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(_splitStatus,
                style: TextStyle(
                    color: _statusColor,
                    fontSize: 10,
                    fontWeight: FontWeight.w600)),
          ),
        ]),
        if (paidAt != null) ...[
          const SizedBox(height: 5),
          Text(DateFormat('dd MMM yyyy, hh:mm a').format(paidAt),
              style: const TextStyle(fontSize: 11, color: Colors.black54)),
        ],
        if (models.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(models,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ],
        if (invoice.isNotEmpty || phone.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
              [
                if (invoice.isNotEmpty) 'Invoice $invoice',
                if (phone.isNotEmpty) phone,
              ].join(' · '),
              style: const TextStyle(fontSize: 11, color: Colors.black54)),
        ],
        const Divider(height: 22),
        _AmountRow(
            label: 'Customer paid',
            value: miniPosMoney(row['customer_paid_paise'])),
        if (directPayment > 0) ...[
          const SizedBox(height: 7),
          _AmountRow(
              label: 'Received directly', value: miniPosMoney(directPayment)),
          const SizedBox(height: 7),
          _AmountRow(
              label: 'Gateway paid',
              value: miniPosMoney(row['gateway_paid_paise'])),
        ],
        const SizedBox(height: 7),
        _AmountRow(
            label: 'Final payout',
            value: miniPosMoney(row['shopkeeper_payout_paise']),
            emphasize: true),
        if (cashback > 0) ...[
          const SizedBox(height: 7),
          _AmountRow(label: 'Cashback', value: miniPosMoney(cashback)),
        ],
      ]),
    );
  }
}

class _AmountRow extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasize;
  const _AmountRow(
      {required this.label, required this.value, this.emphasize = false});

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
        Text(value,
            style: TextStyle(
                color: emphasize ? AppColors.primary : AppColors.textColor,
                fontSize: 13,
                fontWeight: FontWeight.w700)),
      ]);
}
