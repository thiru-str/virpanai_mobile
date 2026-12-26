import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:waioz/api/api_service.dart';
import 'package:waioz/utility/app_colors.dart';
import 'package:waioz/utility/app_utils.dart';
import 'package:waioz/utility/store_image.dart';
import 'package:waioz/utility/ui_typography.dart';

const Color _kScaffoldBg = Color(0xFFF9F9FB);
const Color _kHairline = Color(0xFFE5E7EC);
const Color _kError = Color(0xFFE5484D);

/// A merchant-built enquiry form (backend extension `enquiry_forms`): bulk
/// orders, custom requests, quotes. The fields, their checks, the product
/// picker and file upload come from the form; answers go to the admin inbox.
class EnquiryPage extends StatefulWidget {
  const EnquiryPage({super.key, required this.slug, this.productId});

  final String slug;

  /// Opened from a product page: that product is added to the products field.
  final String? productId;

  @override
  State<EnquiryPage> createState() => _EnquiryPageState();
}

class _EnquiryPageState extends State<EnquiryPage> {
  Map<String, dynamic>? _form;
  bool _loading = true;
  bool _sending = false;
  bool _done = false;
  String? _doneTitle;
  String? _doneMessage;
  String? _formError;
  final Map<String, dynamic> _values = {};
  final Map<String, String> _errors = {};
  final Set<String> _uploading = {};

  List<Map<String, dynamic>> get _fields =>
      ((_form?['fields'] as List?) ?? const []).whereType<Map>().map((f) => Map<String, dynamic>.from(f)).toList();
  Map<String, dynamic> get _settings => Map<String, dynamic>.from((_form?['settings'] as Map?) ?? const {});

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final form = await ApiService().getEnquiryForm(widget.slug);
    if (!mounted) return;
    setState(() {
      _form = form;
      _loading = false;
    });
    if (form != null && widget.productId != null) _prefillProduct(widget.productId!);
  }

  Future<void> _prefillProduct(String productId) async {
    for (final f in _fields.where((f) => f['type'] == 'products')) {
      final scope = f['product_scope'];
      final allowed = ((f['product_ids'] as List?) ?? const []).map((e) => e.toString()).toList();
      if (scope == 'selected' && !allowed.contains(productId)) continue;
      Map<String, dynamic>? product;
      final listed = ((f['products'] as List?) ?? const []).whereType<Map>().map((p) => Map<String, dynamic>.from(p));
      product = listed.where((p) => p['id'] == productId).firstOrNull;
      product ??= (await ApiService().searchProductsById(productId));
      if (product == null || !mounted) return;
      setState(() => _values[f['id']] = [_pickFrom(product!, _minQty(f))]);
      return;
    }
  }

  // ---------------------------------------------------------------------------
  // Checks (same rules as the server, so most mistakes show before sending)

  static final _patterns = <String, (RegExp, String)>{
    'gstin': (RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$'), 'Enter a valid 15-character GSTIN'),
    'pincode': (RegExp(r'^[1-9][0-9]{5}$'), 'Enter a valid 6-digit pincode'),
    'pan': (RegExp(r'^[A-Z]{5}[0-9]{4}[A-Z]$'), 'Enter a valid PAN'),
    'alphanumeric': (RegExp(r'^[A-Za-z0-9 ]+$'), 'Use letters and numbers only'),
  };
  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  static bool _isBlock(String? t) => t == 'heading' || t == 'paragraph' || t == 'image' || t == 'divider';
  static int _minQty(Map<String, dynamic> f) => ((f['validation'] as Map?)?['min_quantity'] as num?)?.toInt() ?? 1;

  static String _today() =>
      DateFormat('yyyy-MM-dd').format(DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30)));

  String? _check(Map<String, dynamic> f, dynamic raw) {
    final v = Map<String, dynamic>.from((f['validation'] as Map?) ?? const {});
    final type = f['type'] as String?;
    final empty = raw == null || (raw is String && raw.trim().isEmpty) || (raw is List && raw.isEmpty);
    if (empty) {
      if (f['required'] != true) return null;
      return type == 'file' ? 'Add a file' : type == 'products' ? 'Add at least one product' : 'This is required';
    }
    switch (type) {
      case 'text':
      case 'textarea':
        final value = raw.toString().trim();
        final max = (v['max_length'] as num?)?.toInt() ?? (type == 'textarea' ? 5000 : 500);
        if (value.length > max) return 'Keep it under $max characters';
        final min = (v['min_length'] as num?)?.toInt();
        if (min != null && value.length < min) return 'Enter at least $min characters';
        final pattern = v['pattern'] as String?;
        if (pattern != null) {
          RegExp? regex;
          if (pattern == 'custom') {
            final src = v['custom_pattern']?.toString() ?? '';
            if (src.isNotEmpty && src.length <= 200) {
              try {
                regex = RegExp('^(?:$src)\$');
              } catch (_) {}
            }
          } else {
            regex = _patterns[pattern]?.$1;
          }
          final candidate = pattern == 'gstin' || pattern == 'pan' ? value.toUpperCase() : value;
          if (regex != null && !regex.hasMatch(candidate)) {
            return v['pattern_message']?.toString() ?? _patterns[pattern]?.$2 ?? 'Check the format';
          }
        }
        return null;
      case 'email':
        return _email.hasMatch(raw.toString().trim()) ? null : 'Enter a valid email address';
      case 'phone':
        final bare = raw
            .toString()
            .replaceAll(RegExp(r'[^\d+]'), '')
            .replaceFirst(RegExp(r'^\+?91(?=\d{10}$)'), '')
            .replaceFirst(RegExp(r'^0(?=\d{10}$)'), '');
        return RegExp(r'^\+?\d{6,15}$').hasMatch(bare) ? null : 'Enter a valid phone number';
      case 'number':
        final n = num.tryParse(raw.toString().replaceAll(',', ''));
        if (n == null) return 'Enter a number';
        final min = v['min'] as num?;
        final max = v['max'] as num?;
        if (min != null && n < min) return 'Enter $min or more';
        if (max != null && n > max) return 'Enter $max or less';
        return null;
      case 'checkboxes':
        final max = (v['max_selected'] as num?)?.toInt();
        return max != null && (raw as List).length > max ? 'Pick up to $max' : null;
      case 'date':
        return v['no_past'] == true && raw.toString().compareTo(_today()) < 0 ? 'Pick today or a later date' : null;
      case 'file':
        final max = (v['max_files'] as num?)?.toInt() ?? 3;
        return (raw as List).length > max ? 'Add up to $max files' : null;
      case 'products':
        final min = _minQty(f);
        final bad = (raw as List).any((p) => ((p['quantity'] as num?) ?? 0) < min);
        if (!bad) return null;
        return min > 1 ? 'Each product needs a quantity of $min or more' : 'Enter a quantity for each product';
    }
    return null;
  }

  void _set(Map<String, dynamic> f, dynamic value) {
    setState(() {
      _values[f['id']] = value;
      if (_errors.containsKey(f['id'])) {
        final err = _check(f, value);
        if (err == null) {
          _errors.remove(f['id']);
        } else {
          _errors[f['id']] = err;
        }
      }
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final errors = <String, String>{};
    for (final f in _fields.where((f) => !_isBlock(f['type']))) {
      final err = _check(f, _values[f['id']]);
      if (err != null) errors[f['id']] = err;
    }
    setState(() {
      _errors
        ..clear()
        ..addAll(errors);
      _formError = errors.isEmpty ? null : 'Check the highlighted fields';
    });
    if (errors.isNotEmpty || _uploading.isNotEmpty) {
      if (_uploading.isNotEmpty) AppUtils.showToast('Wait for the files to finish uploading');
      return;
    }

    final out = <String, dynamic>{};
    for (final f in _fields.where((f) => !_isBlock(f['type']))) {
      final v = _values[f['id']];
      if (v == null) continue;
      if (f['type'] == 'products') {
        out[f['id']] = (v as List)
            .map((p) => {'product_id': p['product_id'], 'variant_id': p['variant_id'], 'quantity': p['quantity']})
            .toList();
      } else if (f['type'] == 'file') {
        out[f['id']] = (v as List)
            .map((x) => {'url': x['url'], 'name': x['name'], 'type': x['type'], 'token': x['token']})
            .toList();
      } else {
        out[f['id']] = v;
      }
    }

    setState(() => _sending = true);
    try {
      final body = await ApiService().submitEnquiry(context, widget.slug, {
        'values': out,
        if (widget.productId != null) 'product_id': widget.productId,
      });
      if (!mounted) return;
      setState(() {
        _done = true;
        _doneTitle = body['success_title']?.toString() ?? _settings['success_title']?.toString();
        _doneMessage = body['success_message']?.toString() ?? _settings['success_message']?.toString();
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      final serverErrors = e.body is Map ? (e.body['errors'] as Map?) : null;
      setState(() {
        if (serverErrors != null) {
          _errors
            ..clear()
            ..addAll(serverErrors.map((k, v) => MapEntry(k.toString(), v.toString())));
        }
        _formError = e.message;
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final title = _form?['title']?.toString() ?? 'Enquiry';
    return Scaffold(
      backgroundColor: _kScaffoldBg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: AppColors.primary),
        title: Text(title,
            style: UiTypography.cardTitle(color: Colors.black87).copyWith(fontSize: 20, height: 1.25, letterSpacing: -0.2)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _form == null
              ? _message('This form is not available', 'It may have been switched off. Please try again later.')
              : _done
                  ? _message(_doneTitle ?? 'Thanks, we have your enquiry', _doneMessage ?? '',
                      action: _primary('Done', () => Navigator.of(context).maybePop()))
                  : _formBody(),
    );
  }

  Widget _message(String title, String body, {Widget? action}) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 40, 20, 32),
        children: [
          Text(title, style: UiTypography.cardTitle(color: Colors.black87).copyWith(fontSize: 20, height: 1.3)),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(body, style: UiTypography.cardSubtitle(color: AppColors.textColor50).copyWith(fontSize: 15, height: 1.5)),
          ],
          if (action != null) ...[const SizedBox(height: 24), action],
        ],
      );

  Widget _formBody() {
    final banner = _settings['banner_image']?.toString();
    final description = _form?['description']?.toString();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (banner != null && banner.isNotEmpty) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: AspectRatio(aspectRatio: 16 / 7, child: StoreImage(imageUrl: banner, fit: BoxFit.cover)),
          ),
          const SizedBox(height: 16),
        ],
        if (description != null && description.isNotEmpty) ...[
          Text(description, style: UiTypography.cardSubtitle(color: AppColors.textColor50).copyWith(fontSize: 15, height: 1.5)),
          const SizedBox(height: 16),
        ],
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _kHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final f in _fields) _field(f),
              if (_formError != null) ...[
                Text(_formError!, style: UiTypography.cardMeta(color: _kError).copyWith(fontSize: 13)),
                const SizedBox(height: 10),
              ],
              _primary(_sending ? 'Sending…' : (_settings['submit_label']?.toString() ?? 'Send enquiry'),
                  _sending ? null : _submit),
            ],
          ),
        ),
      ],
    );
  }

  Widget _primary(String label, VoidCallback? onTap) => SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: onTap,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            disabledBackgroundColor: AppColors.primary.withOpacity(0.5),
            disabledForegroundColor: Colors.white,
            elevation: 0,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      );

  // ---------------------------------------------------------------------------
  // Fields

  Widget _field(Map<String, dynamic> f) {
    final type = f['type'] as String?;
    switch (type) {
      case 'heading':
        final large = f['size'] != 'small';
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 12),
          child: Text(f['text']?.toString() ?? '',
              style: UiTypography.cardTitle(color: Colors.black87).copyWith(fontSize: large ? 18 : 15.5, height: 1.3)),
        );
      case 'paragraph':
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Text(f['text']?.toString() ?? '',
              style: UiTypography.cardSubtitle(color: AppColors.textColor50).copyWith(fontSize: 14.5, height: 1.5)),
        );
      case 'image':
        final url = f['image_url']?.toString() ?? '';
        if (url.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: StoreImage(imageUrl: url, fit: BoxFit.cover),
          ),
        );
      case 'divider':
        return const Padding(padding: EdgeInsets.only(bottom: 14), child: Divider(height: 1, color: _kHairline));
    }

    final id = f['id'] as String;
    final error = _errors[id];
    Widget input;
    switch (type) {
      case 'textarea':
        input = _TextInput(field: f, value: _values[id]?.toString(), error: error != null, lines: 4, onChanged: (v) => _set(f, v));
        break;
      case 'email':
        input = _TextInput(field: f, value: _values[id]?.toString(), error: error != null, keyboard: TextInputType.emailAddress, onChanged: (v) => _set(f, v));
        break;
      case 'phone':
        input = _TextInput(field: f, value: _values[id]?.toString(), error: error != null, keyboard: TextInputType.phone, onChanged: (v) => _set(f, v));
        break;
      case 'number':
        input = _TextInput(
            field: f,
            value: _values[id]?.toString(),
            error: error != null,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (v) => _set(f, v));
        break;
      case 'select':
        input = _selectInput(f, error != null);
        break;
      case 'radio':
        input = _choiceChips(f, multi: false);
        break;
      case 'checkboxes':
        input = _choiceChips(f, multi: true);
        break;
      case 'date':
        input = _dateInput(f, error != null);
        break;
      case 'file':
        input = _filesInput(f);
        break;
      case 'products':
        input = _ProductsInput(
          field: f,
          value: ((_values[id] as List?) ?? const []).cast<Map<String, dynamic>>(),
          onChanged: (v) => _set(f, v),
          pickFrom: _pickFrom,
        );
        break;
      default:
        input = _TextInput(field: f, value: _values[id]?.toString(), error: error != null, onChanged: (v) => _set(f, v));
    }

    final help = f['help']?.toString();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: f['label']?.toString() ?? ''),
              if (f['required'] != true)
                TextSpan(text: ' (optional)', style: TextStyle(color: AppColors.textColor50, fontWeight: FontWeight.w400)),
            ]),
            style: UiTypography.cardAction(color: Colors.black87).copyWith(fontSize: 13.5),
          ),
          if (help != null && help.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(help, style: UiTypography.cardMeta(color: AppColors.textColor50).copyWith(fontSize: 12.5)),
          ],
          const SizedBox(height: 8),
          input,
          if (error != null) ...[
            const SizedBox(height: 6),
            Text(error, style: UiTypography.cardMeta(color: _kError).copyWith(fontSize: 12.5)),
          ],
        ],
      ),
    );
  }

  List<String> _options(Map<String, dynamic> f) =>
      ((f['options'] as List?) ?? const []).map((e) => e.toString()).toList();

  Widget _selectInput(Map<String, dynamic> f, bool error) {
    final value = _values[f['id']]?.toString();
    final options = _options(f);
    return DropdownButtonFormField<String>(
      initialValue: options.contains(value) ? value : null,
      isExpanded: true,
      hint: Text(f['placeholder']?.toString() ?? 'Choose one'),
      items: [for (final o in options) DropdownMenuItem(value: o, child: Text(o))],
      onChanged: (v) => _set(f, v),
      decoration: _decoration(error),
    );
  }

  Widget _choiceChips(Map<String, dynamic> f, {required bool multi}) {
    final current = _values[f['id']];
    final chosen = multi ? ((current as List?) ?? const []).map((e) => e.toString()).toSet() : {if (current != null) current.toString()};
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in _options(f))
          ChoiceChip(
            label: Text(o),
            selected: chosen.contains(o),
            showCheckmark: false,
            selectedColor: AppColors.primary.withOpacity(0.12),
            backgroundColor: Colors.white,
            side: BorderSide(color: chosen.contains(o) ? AppColors.primary : _kHairline),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            labelStyle: UiTypography.cardAction(color: chosen.contains(o) ? AppColors.primary : AppColors.textColor)
                .copyWith(fontSize: 13.5),
            onSelected: (_) {
              if (multi) {
                final next = {...chosen};
                next.contains(o) ? next.remove(o) : next.add(o);
                _set(f, next.toList());
              } else {
                _set(f, chosen.contains(o) && f['required'] != true ? null : o);
              }
            },
          ),
      ],
    );
  }

  Widget _dateInput(Map<String, dynamic> f, bool error) {
    final raw = _values[f['id']]?.toString();
    final noPast = (f['validation'] as Map?)?['no_past'] == true;
    final shown = raw == null ? null : DateFormat('d MMM yyyy').format(DateTime.parse(raw));
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: raw != null ? DateTime.parse(raw) : now,
          firstDate: noPast ? DateTime(now.year, now.month, now.day) : DateTime(now.year - 5),
          lastDate: DateTime(now.year + 5),
        );
        if (picked != null) _set(f, DateFormat('yyyy-MM-dd').format(picked));
      },
      child: InputDecorator(
        decoration: _decoration(error).copyWith(suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18)),
        child: Text(shown ?? 'Pick a date',
            style: UiTypography.cardSubtitle(color: shown == null ? AppColors.textColor50 : AppColors.textColor).copyWith(fontSize: 15)),
      ),
    );
  }

  Widget _filesInput(Map<String, dynamic> f) {
    final id = f['id'] as String;
    final files = ((_values[id] as List?) ?? const []).cast<Map<String, dynamic>>();
    final v = Map<String, dynamic>.from((f['validation'] as Map?) ?? const {});
    final max = (v['max_files'] as num?)?.toInt() ?? 3;
    final busy = _uploading.contains(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (files.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final file in files)
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 72,
                        height: 72,
                        color: const Color(0xFFF1F2F4),
                        child: (file['type']?.toString() ?? '').startsWith('image/')
                            ? StoreImage(imageUrl: file['url'].toString(), width: 72, height: 72, fit: BoxFit.cover)
                            : const Center(child: Text('PDF')),
                      ),
                    ),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: GestureDetector(
                        onTap: () => _set(f, files.where((x) => x['url'] != file['url']).toList()),
                        child: Container(
                          decoration: const BoxDecoration(color: Colors.black87, shape: BoxShape.circle),
                          padding: const EdgeInsets.all(3),
                          child: const Icon(Icons.close, size: 14, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        if (files.isNotEmpty) const SizedBox(height: 10),
        if (files.length < max)
          OutlinedButton(
            onPressed: busy ? null : () => _pickFiles(f, max - files.length),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              side: const BorderSide(color: _kHairline),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text(busy ? 'Uploading…' : 'Add photos',
                style: UiTypography.cardAction(color: AppColors.textColor).copyWith(fontSize: 14)),
          ),
      ],
    );
  }

  Future<void> _pickFiles(Map<String, dynamic> f, int room) async {
    final id = f['id'] as String;
    final picked = await ImagePicker().pickMultiImage(imageQuality: 85, maxWidth: 2400, limit: room > 1 ? room : null);
    if (picked.isEmpty || !mounted) return;
    final chosen = picked.take(room).toList();
    for (final x in chosen) {
      if (await x.length() > 8 * 1024 * 1024) {
        AppUtils.showToast('Each file must be under 8 MB');
        return;
      }
    }
    setState(() => _uploading.add(id));
    try {
      final uploaded = await ApiService().uploadEnquiryFiles(widget.slug, chosen.map((x) => x.path).toList());
      if (!mounted) return;
      final current = ((_values[id] as List?) ?? const []).cast<Map<String, dynamic>>();
      _set(f, [...current, ...uploaded]);
    } on ApiException catch (e) {
      AppUtils.showToast(e.message);
    } finally {
      if (mounted) setState(() => _uploading.remove(id));
    }
  }

  static Map<String, dynamic> _pickFrom(Map<String, dynamic> p, int quantity) {
    final variants = ((p['variants'] as List?) ?? const [])
        .whereType<Map>()
        .map((v) => {'id': v['id']?.toString() ?? '', 'title': v['title']?.toString() ?? ''})
        .toList();
    return {
      'product_id': p['id'],
      'variant_id': variants.length == 1 ? variants.first['id'] : null,
      'quantity': quantity,
      'title': p['title']?.toString() ?? '',
      'thumbnail': p['thumbnail']?.toString(),
      'variants': variants,
    };
  }
}

InputDecoration _decoration(bool error) => InputDecoration(
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: error ? _kError : _kHairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: error ? _kError : AppColors.primary, width: 1.4),
      ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );

class _TextInput extends StatefulWidget {
  const _TextInput({
    required this.field,
    required this.value,
    required this.error,
    required this.onChanged,
    this.lines = 1,
    this.keyboard,
  });

  final Map<String, dynamic> field;
  final String? value;
  final bool error;
  final int lines;
  final TextInputType? keyboard;
  final ValueChanged<String> onChanged;

  @override
  State<_TextInput> createState() => _TextInputState();
}

class _TextInputState extends State<_TextInput> {
  late final TextEditingController _controller = TextEditingController(text: widget.value ?? '');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final max = ((widget.field['validation'] as Map?)?['max_length'] as num?)?.toInt();
    return TextField(
      controller: _controller,
      minLines: widget.lines,
      maxLines: widget.lines == 1 ? 1 : 8,
      maxLength: widget.lines > 1 ? max : null,
      keyboardType: widget.lines > 1 ? TextInputType.multiline : widget.keyboard,
      textCapitalization: widget.keyboard == null && widget.lines == 1 ? TextCapitalization.words : TextCapitalization.sentences,
      onChanged: widget.onChanged,
      style: UiTypography.cardSubtitle(color: AppColors.textColor).copyWith(fontSize: 15),
      decoration: _decoration(widget.error).copyWith(
        hintText: widget.field['placeholder']?.toString(),
        counterText: widget.lines > 1 && max != null ? null : '',
      ),
    );
  }
}

/// Products and quantities: chips for a merchant-chosen list, or a search of
/// the whole catalogue.
class _ProductsInput extends StatefulWidget {
  const _ProductsInput({required this.field, required this.value, required this.onChanged, required this.pickFrom});

  final Map<String, dynamic> field;
  final List<Map<String, dynamic>> value;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;
  final Map<String, dynamic> Function(Map<String, dynamic>, int) pickFrom;

  @override
  State<_ProductsInput> createState() => _ProductsInputState();
}

class _ProductsInputState extends State<_ProductsInput> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  Timer? _debounce;
  bool _searching = false;

  int get _min => ((widget.field['validation'] as Map?)?['min_quantity'] as num?)?.toInt() ?? 1;
  bool get _selectedScope => widget.field['product_scope'] == 'selected';
  List<Map<String, dynamic>> get _listed =>
      ((widget.field['products'] as List?) ?? const []).whereType<Map>().map((p) => Map<String, dynamic>.from(p)).toList();

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _query(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      setState(() => _searching = true);
      final results = await ApiService().searchProductsLite(q);
      if (!mounted) return;
      setState(() {
        _results = results;
        _searching = false;
      });
    });
  }

  void _add(Map<String, dynamic> p) {
    if (widget.value.any((x) => x['product_id'] == p['id'])) return;
    widget.onChanged([...widget.value, widget.pickFrom(p, _min)]);
    _search.clear();
    setState(() => _results = []);
  }

  void _update(int i, Map<String, dynamic> next) {
    final list = [...widget.value];
    list[i] = next;
    widget.onChanged(list);
  }

  @override
  Widget build(BuildContext context) {
    final chosen = widget.value.map((p) => p['product_id']).toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < widget.value.length; i++) _pickRow(i, widget.value[i]),
        if (_selectedScope)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in _listed.where((p) => !chosen.contains(p['id'])))
                ActionChip(
                  label: Text(p['title']?.toString() ?? ''),
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: _kHairline),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  onPressed: () => _add(p),
                ),
            ],
          )
        else ...[
          TextField(
            controller: _search,
            onChanged: _query,
            textInputAction: TextInputAction.search,
            decoration: _decoration(false).copyWith(
              hintText: 'Search for a product',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : null,
            ),
          ),
          if (_results.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _kHairline),
              ),
              child: Column(
                children: [
                  for (final p in _results)
                    ListTile(
                      dense: true,
                      enabled: !chosen.contains(p['id']),
                      leading: _thumb(p['thumbnail']?.toString(), 36),
                      title: Text(p['title']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
                      trailing: chosen.contains(p['id']) ? const Text('Added') : null,
                      onTap: () => _add(p),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _thumb(String? url, double size) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: size,
          height: size,
          color: const Color(0xFFF1F2F4),
          child: url != null && url.isNotEmpty ? StoreImage(imageUrl: url, width: size, height: size, fit: BoxFit.contain) : null,
        ),
      );

  Widget _pickRow(int i, Map<String, dynamic> pick) {
    final variants = ((pick['variants'] as List?) ?? const []).cast<Map>();
    final qty = (pick['quantity'] as num?)?.toInt() ?? _min;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _kHairline)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _thumb(pick['thumbnail']?.toString(), 44),
              const SizedBox(width: 10),
              Expanded(
                child: Text(pick['title']?.toString() ?? '',
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: UiTypography.cardTitle(color: Colors.black87).copyWith(fontSize: 14)),
              ),
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => widget.onChanged([...widget.value]..removeAt(i)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              if (variants.length > 1)
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: pick['variant_id']?.toString(),
                    isExpanded: true,
                    hint: const Text('Choose an option'),
                    decoration: _decoration(false),
                    items: [
                      for (final v in variants)
                        DropdownMenuItem(
                          value: v['id'].toString(),
                          child: Text((v['title']?.toString() ?? '') == 'Default variant' ? 'Standard' : v['title'].toString()),
                        ),
                    ],
                    onChanged: (v) => _update(i, {...pick, 'variant_id': v}),
                  ),
                )
              else
                const Spacer(),
              const SizedBox(width: 10),
              Container(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: _kHairline)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Less',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove_rounded, size: 18),
                      onPressed: qty > _min ? () => _update(i, {...pick, 'quantity': qty - 1}) : null,
                    ),
                    _QtyField(
                      value: qty,
                      min: _min,
                      onChanged: (n) => _update(i, {...pick, 'quantity': n}),
                    ),
                    IconButton(
                      tooltip: 'More',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      onPressed: () => _update(i, {...pick, 'quantity': qty + 1}),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A typed quantity that follows the stepper without losing the cursor.
class _QtyField extends StatefulWidget {
  const _QtyField({required this.value, required this.min, required this.onChanged});

  final int value;
  final int min;
  final ValueChanged<int> onChanged;

  @override
  State<_QtyField> createState() => _QtyFieldState();
}

class _QtyFieldState extends State<_QtyField> {
  late final TextEditingController _controller = TextEditingController(text: '${widget.value}');

  @override
  void didUpdateWidget(covariant _QtyField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (int.tryParse(_controller.text) != widget.value) _controller.text = '${widget.value}';
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 52,
        child: TextField(
          controller: _controller,
          textAlign: TextAlign.center,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(isDense: true, border: InputBorder.none),
          onChanged: (v) {
            final n = int.tryParse(v);
            if (n != null) widget.onChanged(n);
          },
        ),
      );
}
