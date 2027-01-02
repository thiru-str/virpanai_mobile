import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:waioz/api/minipos_service.dart';
import 'package:waioz/ui/minipos/minipos_invoice_download.dart';
import 'package:waioz/ui/minipos/minipos_invoice_view_page.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';
import 'package:waioz/utility/app_colors.dart';

class MiniPosInvoicesPage extends StatefulWidget {
  final bool embedded;
  const MiniPosInvoicesPage({super.key, this.embedded = false});

  @override
  State<MiniPosInvoicesPage> createState() => _MiniPosInvoicesPageState();
}

class _MiniPosInvoicesPageState extends State<MiniPosInvoicesPage> {
  final List<Map<String, dynamic>> _invoices = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _configurationRequired = false;
  int _count = 0;
  String? _error;
  String? _downloading;
  static const _limit = 20;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
      });
    } else {
      if (_loadingMore) return;
      setState(() => _loadingMore = true);
    }
    try {
      final offset = reset ? 0 : _invoices.length;
      final data =
          await MiniPosService.instance.get('minipos/invoices', query: {
        'limit': _limit,
        'offset': offset,
      });
      final rows = List<Map<String, dynamic>>.from(data['invoices'] ?? []);
      if (!mounted) return;
      setState(() {
        if (reset) _invoices.clear();
        _invoices.addAll(rows);
        _count = int.tryParse('${data['count']}') ?? _invoices.length;
        _configurationRequired = data['configuration_required'] == true;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _download(Map<String, dynamic> invoice) async {
    final id = '${invoice['id']}';
    if (_downloading != null) return;
    setState(() => _downloading = id);
    try {
      final saved = await downloadMiniPosInvoicePdf(invoice);
      if (saved && mounted) {
        miniPosMessage(context, 'GST invoice downloaded successfully.');
      }
    } catch (error) {
      if (mounted) miniPosMessage(context, error);
    } finally {
      if (mounted) setState(() => _downloading = null);
    }
  }

  Future<void> _view(Map<String, dynamic> invoice) =>
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MiniPosInvoiceViewPage(invoice: invoice),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final body = _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
            ? MiniPosUnavailable(
                message: _error!, onRetry: () => _load(reset: true))
            : RefreshIndicator(
                onRefresh: () => _load(reset: true),
                child: _content(),
              );
    return widget.embedded
        ? body
        : MiniPosScaffold(
            appBar: AppBar(title: const Text('GST invoices')),
            body: body,
          );
  }

  Widget _content() {
    if (_configurationRequired && _invoices.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: const [
          MiniPosEmpty(
            icon: Icons.receipt_long_outlined,
            title: 'GST invoices are being configured',
            message:
                'Ask the administrator to complete the GST invoice details in EZY EMI settings.',
          ),
        ],
      );
    }
    if (_invoices.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: const [
          MiniPosEmpty(
            icon: Icons.receipt_long_outlined,
            title: 'No GST invoices yet',
            message:
                'A platform-fee GST invoice appears here after a successful EZY EMI payment.',
          ),
        ],
      );
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      itemCount: _invoices.length + (_invoices.length < _count ? 1 : 0),
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        if (index == _invoices.length) {
          return OutlinedButton(
            onPressed: _loadingMore ? null : () => _load(reset: false),
            child: _loadingMore
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Load more'),
          );
        }
        return _invoiceCard(_invoices[index]);
      },
    );
  }

  Widget _invoiceCard(Map<String, dynamic> invoice) {
    final date =
        DateTime.tryParse('${invoice['invoice_date'] ?? ''}')?.toLocal();
    final order = invoice['order_display_id'];
    final id = '${invoice['id']}';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFDDE4E3)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: .09),
                borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.receipt_long_outlined, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('${invoice['invoice_number'] ?? 'GST invoice'}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 4),
                Text(
                    [
                      if (order != null) 'Order #$order',
                      if (date != null) DateFormat('dd MMM yyyy').format(date),
                    ].join(' · '),
                    style:
                        const TextStyle(fontSize: 12, color: Colors.black54)),
              ])),
          Text(miniPosMoney(invoice['total_paise']),
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: AppColors.primary)),
        ]),
        const SizedBox(height: 14),
        const Divider(height: 1, color: Color(0xFFE5E7EC)),
        const SizedBox(height: 10),
        Text('Includes GST ${miniPosMoney(invoice['total_tax_paise'])}',
            style: const TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              key: ValueKey('view-invoice-$id'),
              onPressed: () => _view(invoice),
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('View invoice'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              key: ValueKey('download-invoice-$id'),
              onPressed: _downloading == null ? () => _download(invoice) : null,
              icon: _downloading == id
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.download_outlined, size: 18),
              label: const Text('Download'),
            ),
          ),
        ]),
      ]),
    );
  }
}
