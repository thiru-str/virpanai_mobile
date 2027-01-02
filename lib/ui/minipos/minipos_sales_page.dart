import 'package:flutter/material.dart';
import 'package:waioz/api/minipos_service.dart';
import 'package:waioz/ui/minipos/minipos_invoices_page.dart';
import 'package:waioz/ui/minipos/minipos_orders_page.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';
import 'package:waioz/utility/app_colors.dart';

/// One place for paid sales and their platform-fee GST invoices.
/// The allocation summary is independent of the two existing lists so a
/// reporting error cannot prevent a shopkeeper from opening an order/invoice.
class MiniPosSalesPage extends StatefulWidget {
  final Future<Map<String, dynamic>> Function(
      String path, Map<String, dynamic> query)? requestGet;
  final Widget? ordersBody;
  final Widget? invoicesBody;

  const MiniPosSalesPage({
    super.key,
    this.requestGet,
    this.ordersBody,
    this.invoicesBody,
  });

  @override
  State<MiniPosSalesPage> createState() => _MiniPosSalesPageState();
}

class _MiniPosSalesPageState extends State<MiniPosSalesPage> {
  Map<String, dynamic>? _summary;
  Map<String, dynamic>? _latest;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadAllocation();
  }

  Future<void> _loadAllocation() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = <String, dynamic>{'limit': 1, 'offset': 0};
      final result = await (widget.requestGet
              ?.call('minipos/reports/orders', query) ??
          MiniPosService.instance.get('minipos/reports/orders', query: query));
      if (!mounted) return;
      final rows = List<Map<String, dynamic>>.from(result['rows'] ?? const []);
      setState(() {
        _summary = Map<String, dynamic>.from(result['summary'] ?? const {});
        _latest = rows.isEmpty ? null : rows.first;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: MiniPosScaffold(
          appBar: AppBar(title: const Text('EZY Sales')),
          body: Column(children: [
            _allocationCard(),
            TabBar(
              labelColor: AppColors.primary,
              indicatorColor: AppColors.primary,
              tabs: const [
                Tab(text: 'Orders'),
                Tab(text: 'GST Invoices'),
              ],
            ),
            Expanded(
              child: TabBarView(children: [
                widget.ordersBody ?? const MiniPosOrdersPage(embedded: true),
                widget.invoicesBody ??
                    const MiniPosInvoicesPage(embedded: true),
              ]),
            ),
          ]),
        ),
      );

  Widget _allocationCard() {
    final summary = _summary;
    final latest = _latest;
    final customerPaid =
        (summary?['customer_paid_paise'] as num?)?.toInt() ?? 0;
    final directPaid = (summary?['direct_payment_paise'] as num?)?.toInt() ?? 0;
    final gatewayPaid = (summary?['gateway_paid_paise'] as num?)?.toInt() ?? 0;
    final shopkeeperReceipt =
        (summary?['shopkeeper_payout_paise'] as num?)?.toInt() ?? 0;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.primary.withValues(alpha: .3)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text('Allocation details',
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700)),
          ),
          IconButton(
            key: const ValueKey('refresh-sales-allocation'),
            tooltip: 'Refresh allocation',
            visualDensity: VisualDensity.compact,
            onPressed: _loading ? null : _loadAllocation,
            icon: const Icon(Icons.refresh),
          ),
        ]),
        if (_loading)
          const LinearProgressIndicator()
        else if (_error != null)
          const Text(
              'Allocation details are unavailable. Orders and invoices remain accessible.')
        else if (summary == null || (summary['order_count'] as num? ?? 0) == 0)
          const Text('Paid sales and allocations will appear here.')
        else ...[
          _amountRow('Customer payments', customerPaid),
          if (directPaid > 0) _amountRow('Received directly', directPaid),
          _amountRow('Gateway payments', gatewayPaid),
          _amountRow('Quoted shopkeeper receipt', shopkeeperReceipt),
          if (latest != null) ...[
            const Divider(height: 16),
            Text(
              'Latest order ${miniPosOrderLabel(latest)} · Allocation: ${_allocationStatus(latest['split_status'])}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ],
      ]),
    );
  }

  Widget _amountRow(String label, int amount) => Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
          Text(miniPosMoney(amount),
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );

  String _allocationStatus(dynamic value) => switch ('$value'.toLowerCase()) {
        'success' || 'completed' => 'Completed',
        'pending' || 'queued' || 'processing' => 'Pending',
        'failed' => 'Failed',
        _ => 'Not available',
      };
}
