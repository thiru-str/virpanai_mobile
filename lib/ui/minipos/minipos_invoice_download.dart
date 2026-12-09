import 'package:file_saver/file_saver.dart';
import 'package:waioz/api/minipos_service.dart';

Future<bool> downloadMiniPosInvoicePdf(Map<String, dynamic> invoice) async {
  final id = '${invoice['id'] ?? ''}'.trim();
  if (id.isEmpty) throw const MiniPosException('GST invoice is unavailable.');
  final bytes =
      await MiniPosService.instance.download('minipos/invoices/$id/pdf');
  if (bytes.isEmpty)
    throw const MiniPosException('The GST invoice PDF is empty.');
  final rawNumber = '${invoice['invoice_number'] ?? 'EMI-POS-Invoice'}';
  final fileName = rawNumber.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '-');
  final savedPath = await FileSaver.instance.saveAs(
    name: fileName,
    bytes: bytes,
    fileExtension: 'pdf',
    mimeType: MimeType.pdf,
  );
  return savedPath?.trim().isNotEmpty == true;
}
