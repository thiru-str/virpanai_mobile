import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:waioz/api/minipos_service.dart';
import 'package:waioz/ui/minipos/minipos_widgets.dart';
import 'package:waioz/utility/app_colors.dart';

class MiniPosInvoiceViewPage extends StatefulWidget {
  final Map<String, dynamic> invoice;

  const MiniPosInvoiceViewPage({super.key, required this.invoice});

  @override
  State<MiniPosInvoiceViewPage> createState() => _MiniPosInvoiceViewPageState();
}

class _MiniPosInvoiceViewPageState extends State<MiniPosInvoiceViewPage> {
  late Future<Uint8List> _pdf;

  @override
  void initState() {
    super.initState();
    _pdf = _load();
  }

  Future<Uint8List> _load() async {
    final id = '${widget.invoice['id'] ?? ''}'.trim();
    if (id.isEmpty) {
      throw const MiniPosException('GST invoice is unavailable.');
    }
    final bytes =
        await MiniPosService.instance.download('minipos/invoices/$id/pdf');
    if (bytes.isEmpty) {
      throw const MiniPosException('The GST invoice PDF is empty.');
    }
    return bytes;
  }

  void _retry() => setState(() => _pdf = _load());

  @override
  Widget build(BuildContext context) {
    final invoiceNumber =
        '${widget.invoice['invoice_number'] ?? 'GST invoice'}'.trim();
    return MiniPosScaffold(
      appBar: AppBar(title: const Text('View GST invoice')),
      body: FutureBuilder<Uint8List>(
        future: _pdf,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || snapshot.data == null) {
            return MiniPosUnavailable(
              message: '${snapshot.error ?? 'GST invoice is unavailable.'}',
              onRetry: _retry,
            );
          }
          return PdfPreview(
            key: ValueKey('invoice-preview-${widget.invoice['id']}'),
            build: (_) async => snapshot.data!,
            pdfFileName: '$invoiceNumber.pdf',
            useActions: false,
            allowPrinting: false,
            allowSharing: false,
            canChangePageFormat: false,
            canChangeOrientation: false,
            canDebug: false,
            dynamicLayout: false,
            maxPageWidth: 720,
            padding: const EdgeInsets.all(12),
            scrollViewDecoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: .06),
            ),
            pdfPreviewPageDecoration: BoxDecoration(
              color: Colors.white,
              boxShadow: const [
                BoxShadow(
                  color: Color(0x26000000),
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ],
              borderRadius: BorderRadius.circular(4),
            ),
            onError: (context, error) => MiniPosUnavailable(
              message: 'The GST invoice could not be displayed.',
              onRetry: _retry,
            ),
          );
        },
      ),
    );
  }
}
