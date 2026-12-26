import 'package:flutter/material.dart';
import 'package:waioz/api/api_service.dart';
import 'package:waioz/ui/cart_page.dart';
import 'package:waioz/utility/app_colors.dart';
import 'package:waioz/utility/cart_queue.dart';
import 'package:waioz/utility/cart_store.dart';
import 'package:waioz/utility/currency_util.dart';
import 'package:waioz/utility/page_route_utils.dart';
import 'package:waioz/utility/store_image.dart';
import 'package:waioz/utility/ui_typography.dart';

const Color _kScaffoldBg = Color(0xFFF9F9FB);
const Color _kHairline = Color(0xFFE5E7EC);

// ---------------------------------------------------------------------------
// Pricing helpers (the server's rules; the cart gets the real price)

String bundleMoney(num amount) =>
    CurrencyUtil.appendCurrency(amount % 1 == 0 ? amount.toInt().toString() : amount.toStringAsFixed(2));

Map<String, dynamic> _rules(Map<String, dynamic> b) => Map<String, dynamic>.from((b['rules'] as Map?) ?? const {});
Map<String, dynamic> _pricing(Map<String, dynamic> rules) => Map<String, dynamic>.from((rules['pricing'] as Map?) ?? const {});
List<Map<String, dynamic>> _tiers(Map<String, dynamic> rules) =>
    ((_pricing(rules)['tiers'] as List?) ?? const []).whereType<Map>().map((t) => Map<String, dynamic>.from(t)).toList();

num _tierPercent(Map<String, dynamic> rules, int count) {
  num best = 0;
  for (final t in _tiers(rules)) {
    if (count >= ((t['min_items'] as num?) ?? 0)) best = (t['percent'] as num?) ?? 0;
  }
  return best;
}

/// A bundle never costs more than its items bought one by one.
num _bundlePrice(Map<String, dynamic> rules, num regular, int count) {
  final p = _pricing(rules);
  num total = regular;
  switch (p['mode']) {
    case 'fixed':
      final amount = (p['amount'] as num?) ?? regular;
      total = amount < regular ? amount : regular;
      break;
    case 'percent':
      total = regular * (1 - ((p['percent'] as num?) ?? 0) / 100);
      break;
    default:
      total = regular * (1 - _tierPercent(rules, count) / 100);
  }
  return (total < 0 ? 0 : total * 100).round() / 100;
}

/// "Pick 3", "Pick 2 to 6".
String boxSizeText(Map<String, dynamic> rules) {
  final min = (rules['min_items'] as num?)?.toInt() ?? 1;
  final max = (rules['max_items'] as num?)?.toInt() ?? min;
  return min == max ? 'Pick $min' : 'Pick $min to $max';
}

/// One line on how a bundle saves.
String? bundleOfferText(Map<String, dynamic> b) {
  final rules = _rules(b);
  final p = _pricing(rules);
  if (b['kind'] == 'fixed') {
    final regular = b['regular_total'] as num?;
    final total = b['total'] as num?;
    if (regular != null && total != null && regular > total) return 'Save ${bundleMoney(regular - total)}';
    return null;
  }
  if (p['mode'] == 'fixed') return '${bundleMoney((p['amount'] as num?) ?? 0)} for the box';
  if (p['mode'] == 'percent') return '${p['percent']}% off the box';
  final tiers = _tiers(rules);
  return tiers.isEmpty ? null : 'Up to ${tiers.last['percent']}% off';
}

Widget _thumb(String? url, double size, {double radius = 10}) => ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: size,
        height: size,
        color: Colors.white,
        child: url != null && url.isNotEmpty ? StoreImage(imageUrl: url, width: size, height: size, fit: BoxFit.contain) : null,
      ),
    );

Widget _primaryButton(String label, VoidCallback? onTap) => SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFD6D7DB),
          disabledForegroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    );

PreferredSizeWidget _appBar(String title) => AppBar(
      backgroundColor: Colors.white,
      elevation: 0.5,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      iconTheme: IconThemeData(color: AppColors.primary),
      title: Text(title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: UiTypography.cardTitle(color: Colors.black87).copyWith(fontSize: 20, height: 1.25, letterSpacing: -0.2)),
    );

Future<void> _openCartAfterAdd(BuildContext context, CartMutationResult? result) async {
  if (result == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.showSnackBar(SnackBar(
    content: const Text('Added to your cart'),
    action: SnackBarAction(label: 'View cart', onPressed: () => PageRouteUtils.push(context, const CartPage())),
  ));
}

// ---------------------------------------------------------------------------
// Bundles and boxes list

class BundlesListPage extends StatefulWidget {
  const BundlesListPage({super.key});

  @override
  State<BundlesListPage> createState() => _BundlesListPageState();
}

class _BundlesListPageState extends State<BundlesListPage> {
  List<Map<String, dynamic>>? _bundles;

  @override
  void initState() {
    super.initState();
    ApiService().listBundles().then((b) {
      if (mounted) setState(() => _bundles = b);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bundles = _bundles;
    return Scaffold(
      backgroundColor: _kScaffoldBg,
      appBar: _appBar('Bundles and boxes'),
      body: bundles == null
          ? const Center(child: CircularProgressIndicator())
          : bundles.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('No bundles right now. Please check back soon.',
                      style: UiTypography.cardSubtitle(color: AppColors.textColor50).copyWith(fontSize: 15)),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  itemCount: bundles.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, i) => BundleCard(bundle: bundles[i]),
                ),
    );
  }
}

/// One bundle as a card: a set with its total, or a box with its size and offer.
class BundleCard extends StatelessWidget {
  const BundleCard({super.key, required this.bundle, this.productId});

  final Map<String, dynamic> bundle;

  /// The product page the card sits on, if any.
  final String? productId;

  @override
  Widget build(BuildContext context) {
    final isBox = bundle['kind'] == 'build';
    final rules = _rules(bundle);
    final offer = bundleOfferText(bundle);
    final thumbs = isBox
        ? ((bundle['preview'] as List?) ?? (bundle['products'] as List?) ?? const [])
            .whereType<Map>()
            .map((p) => p['thumbnail']?.toString())
            .take(4)
            .toList()
        : ((bundle['items'] as List?) ?? const []).whereType<Map>().map((i) => i['thumbnail']?.toString()).take(4).toList();
    final items = ((bundle['items'] as List?) ?? const []).whereType<Map>().toList();
    final total = bundle['total'] as num?;
    final regular = bundle['regular_total'] as num?;
    final count = (bundle['product_count'] as num?)?.toInt() ?? ((bundle['products'] as List?)?.length ?? 0);

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => PageRouteUtils.pushWithSlide(context, BundlePage(slug: bundle['slug'].toString())),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: _kHairline)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                for (final t in thumbs) Padding(padding: const EdgeInsets.only(right: 8), child: _thumb(t, 56)),
              ]),
              const SizedBox(height: 12),
              Text(bundle['title']?.toString() ?? '',
                  style: UiTypography.cardTitle(color: Colors.black87).copyWith(fontSize: 16)),
              const SizedBox(height: 4),
              Text(
                isBox
                    ? '${boxSizeText(rules)} from $count products'
                    : '${items.length} ${items.length == 1 ? 'item' : 'items'}',
                style: UiTypography.cardSubtitle(color: AppColors.textColor50).copyWith(fontSize: 13.5),
              ),
              if (offer != null) ...[
                const SizedBox(height: 2),
                Text(offer, style: UiTypography.cardAction(color: AppColors.primary).copyWith(fontSize: 13.5)),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  if (!isBox && total != null) ...[
                    Text(bundleMoney(total), style: UiTypography.cardPrice(color: Colors.black87).copyWith(fontSize: 17)),
                    if (regular != null && regular > total) ...[
                      const SizedBox(width: 6),
                      Text(bundleMoney(regular),
                          style: UiTypography.cardMeta(color: AppColors.textColor50)
                              .copyWith(decoration: TextDecoration.lineThrough, fontSize: 13)),
                    ],
                  ],
                  const Spacer(),
                  Text(isBox ? 'Build your box' : 'View the set',
                      style: UiTypography.cardAction(color: AppColors.primary).copyWith(fontSize: 14)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// One bundle: a set, or the box builder

class BundlePage extends StatefulWidget {
  const BundlePage({super.key, required this.slug});

  final String slug;

  @override
  State<BundlePage> createState() => _BundlePageState();
}

class _BundlePageState extends State<BundlePage> {
  Map<String, dynamic>? _bundle;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    ApiService().getBundle(widget.slug).then((b) {
      if (mounted) {
        setState(() {
          _bundle = b;
          _loading = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final b = _bundle;
    return Scaffold(
      backgroundColor: _kScaffoldBg,
      appBar: _appBar(b?['title']?.toString() ?? 'Bundle'),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : b == null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('This bundle is not available any more.',
                      style: UiTypography.cardSubtitle(color: AppColors.textColor50).copyWith(fontSize: 15)),
                )
              : b['kind'] == 'build'
                  ? _BoxBuilder(bundle: b)
                  : _FixedBundle(bundle: b),
    );
  }
}

Widget _header(Map<String, dynamic> b) {
  final description = b['description']?.toString();
  final offer = bundleOfferText(b);
  final image = b['image']?.toString();
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (image != null && image.isNotEmpty) ...[
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: AspectRatio(aspectRatio: 16 / 9, child: StoreImage(imageUrl: image, fit: BoxFit.cover)),
        ),
        const SizedBox(height: 14),
      ],
      if (description != null && description.isNotEmpty)
        Text(description, style: UiTypography.cardSubtitle(color: AppColors.textColor50).copyWith(fontSize: 15, height: 1.5)),
      if (b['kind'] == 'build') ...[
        const SizedBox(height: 8),
        Text(boxSizeText(_rules(b)), style: UiTypography.cardSubtitle(color: AppColors.textColor50).copyWith(fontSize: 13.5)),
      ],
      if (offer != null) ...[
        const SizedBox(height: 2),
        Text(offer, style: UiTypography.cardAction(color: AppColors.primary).copyWith(fontSize: 14)),
      ],
    ],
  );
}

class _FixedBundle extends StatefulWidget {
  const _FixedBundle({required this.bundle});

  final Map<String, dynamic> bundle;

  @override
  State<_FixedBundle> createState() => _FixedBundleState();
}

class _FixedBundleState extends State<_FixedBundle> {
  int _sets = 1;
  bool _busy = false;

  Future<void> _add() async {
    setState(() => _busy = true);
    final result = await CartStore.instance.addBundle(context, widget.bundle['id'].toString(), count: _sets);
    if (!mounted) return;
    setState(() => _busy = false);
    await _openCartAfterAdd(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bundle;
    final items = ((b['items'] as List?) ?? const []).whereType<Map>().map((i) => Map<String, dynamic>.from(i)).toList();
    final total = b['total'] as num?;
    final regular = b['regular_total'] as num?;
    final available = b['available'] != false && total != null;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _header(b),
              const SizedBox(height: 16),
              for (final item in items)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _kHairline),
                  ),
                  child: Row(
                    children: [
                      _thumb(item['thumbnail']?.toString(), 60),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item['title']?.toString() ?? '',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: UiTypography.cardTitle(color: Colors.black87).copyWith(fontSize: 14.5)),
                            if ((item['variant_title']?.toString() ?? 'Default variant') != 'Default variant')
                              Text(item['variant_title'].toString(),
                                  style: UiTypography.cardSubtitle(color: AppColors.textColor50).copyWith(fontSize: 13)),
                          ],
                        ),
                      ),
                      Text('× ${item['quantity']}',
                          style: UiTypography.cardAction(color: AppColors.textColor).copyWith(fontSize: 14)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _BottomBar(
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Text(total == null ? 'Not available' : bundleMoney(total * _sets),
                            style: UiTypography.cardPrice(color: Colors.black87).copyWith(fontSize: 19)),
                        if (regular != null && total != null && regular > total) ...[
                          const SizedBox(width: 6),
                          Text(bundleMoney(regular * _sets),
                              style: UiTypography.cardMeta(color: AppColors.textColor50)
                                  .copyWith(decoration: TextDecoration.lineThrough, fontSize: 13)),
                        ],
                      ]),
                      if (regular != null && total != null && regular > total)
                        Text('You save ${bundleMoney((regular - total) * _sets)}',
                            style: UiTypography.cardMeta(color: AppColors.primary).copyWith(fontSize: 12.5)),
                    ],
                  ),
                ),
                _Stepper(
                  value: _sets,
                  label: _sets == 1 ? '1 set' : '$_sets sets',
                  onMinus: _sets > 1 ? () => setState(() => _sets--) : null,
                  onPlus: _sets < 20 ? () => setState(() => _sets++) : null,
                ),
              ],
            ),
            const SizedBox(height: 10),
            _primaryButton(_busy ? 'Adding…' : 'Add to cart', available && !_busy ? _add : null),
          ],
        ),
      ],
    );
  }
}

class _BoxBuilder extends StatefulWidget {
  const _BoxBuilder({required this.bundle});

  final Map<String, dynamic> bundle;

  @override
  State<_BoxBuilder> createState() => _BoxBuilderState();
}

class _BoxBuilderState extends State<_BoxBuilder> {
  final Map<String, int> _picks = {};
  final Map<String, String> _variantFor = {};
  bool _busy = false;

  Map<String, dynamic> get _rulesMap => _rules(widget.bundle);
  int get _min => (_rulesMap['min_items'] as num?)?.toInt() ?? 1;
  int get _max => (_rulesMap['max_items'] as num?)?.toInt() ?? _min;
  bool get _repeat => _rulesMap['allow_repeat'] == true;
  int get _count => _picks.values.fold(0, (s, q) => s + q);

  List<Map<String, dynamic>> get _products => ((widget.bundle['products'] as List?) ?? const [])
      .whereType<Map>()
      .map((p) => Map<String, dynamic>.from(p))
      .toList();

  List<Map<String, dynamic>> _priced(Map<String, dynamic> p) => ((p['variants'] as List?) ?? const [])
      .whereType<Map>()
      .map((v) => Map<String, dynamic>.from(v))
      .where((v) => v['price'] != null)
      .toList();

  Map<String, Map<String, dynamic>> get _variantIndex => {
        for (final p in _products)
          for (final v in _priced(p)) v['id'].toString(): {...v, 'product_title': p['title']},
      };

  /// Products already in the cart inside another bundle or a subscription
  /// can't go in the box too (the cart keeps one line per product).
  Map<String, String> get _taken {
    final map = <String, String>{};
    for (final item in CartStore.instance.cart.cart?.items ?? const []) {
      final variantId = item.variantId;
      if (variantId == null) continue;
      final bundle = item.metadata?.bundle;
      if (bundle != null) {
        map[variantId] = 'Already in your ${bundle['title'] ?? 'bundle'}';
      } else if (item.metadata?.subscription != null) {
        map[variantId] = 'In your cart on subscription';
      }
    }
    return map;
  }

  void _change(String variantId, int qty) {
    setState(() {
      if (qty <= 0) {
        _picks.remove(variantId);
      } else {
        _picks[variantId] = qty;
      }
    });
  }

  Future<void> _add() async {
    setState(() => _busy = true);
    final picks = _picks.entries.map((e) => {'variant_id': e.key, 'quantity': e.value}).toList();
    final result = await CartStore.instance.addBundle(context, widget.bundle['id'].toString(), picks: picks);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result != null) _picks.clear();
    });
    await _openCartAfterAdd(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final taken = _taken;
    final index = _variantIndex;
    final regular = _picks.entries.fold<num>(0, (s, e) => s + ((index[e.key]?['price'] as num?) ?? 0) * e.value);
    final price = _bundlePrice(_rulesMap, regular, _count);
    final percent = _pricing(_rulesMap)['mode'] == 'tiers' ? _tierPercent(_rulesMap, _count) : null;
    final nextTier = _tiers(_rulesMap).where((t) => ((t['min_items'] as num?) ?? 0) > _count).firstOrNull;
    final ready = _count >= _min && _count <= _max;
    final status = _count == 0
        ? '${boxSizeText(_rulesMap)} to fill your box'
        : _count < _min
            ? '$_count picked, add ${_min - _count} more'
            : '$_count of $_max picked';

    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                sliver: SliverToBoxAdapter(child: _header(widget.bundle)),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.58,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (_, i) => _tile(_products[i], taken),
                    childCount: _products.length,
                  ),
                ),
              ),
            ],
          ),
        ),
        _BottomBar(
          children: [
            Text(status, style: UiTypography.cardTitle(color: Colors.black87).copyWith(fontSize: 15)),
            if (nextTier != null && _count > 0) ...[
              const SizedBox(height: 2),
              Text(
                  'Add ${((nextTier['min_items'] as num).toInt()) - _count} more for ${nextTier['percent']}% off',
                  style: UiTypography.cardMeta(color: AppColors.primary).copyWith(fontSize: 12.5)),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Text(bundleMoney(price), style: UiTypography.cardPrice(color: Colors.black87).copyWith(fontSize: 18)),
                        if (regular > price) ...[
                          const SizedBox(width: 6),
                          Text(bundleMoney(regular),
                              style: UiTypography.cardMeta(color: AppColors.textColor50)
                                  .copyWith(decoration: TextDecoration.lineThrough, fontSize: 13)),
                        ],
                      ]),
                      if (percent != null && percent > 0 && _count > 0)
                        Text('$percent% off applied',
                            style: UiTypography.cardMeta(color: AppColors.textColor50).copyWith(fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 170,
                  child: _primaryButton(_busy ? 'Adding…' : 'Add box to cart', ready && !_busy ? _add : null),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _tile(Map<String, dynamic> p, Map<String, String> taken) {
    final priced = _priced(p);
    if (priced.isEmpty) return const SizedBox.shrink();
    final variantId = _variantFor[p['id']] ?? priced.first['id'].toString();
    final variant = priced.firstWhere((v) => v['id'] == variantId, orElse: () => priced.first);
    final qty = _picks[variant['id']] ?? 0;
    final productQty = priced.fold<int>(0, (s, v) => s + (_picks[v['id']] ?? 0));
    final takenBy = taken[variant['id']];
    final canAdd = _count < _max && takenBy == null && (_repeat || productQty < 1);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: qty > 0 ? AppColors.primary : _kHairline, width: qty > 0 ? 1.4 : 1),
      ),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Center(
              child: p['thumbnail'] == null
                  ? const SizedBox.shrink()
                  : StoreImage(imageUrl: p['thumbnail'].toString(), fit: BoxFit.contain),
            ),
          ),
          const SizedBox(height: 8),
          Text(p['title']?.toString() ?? '',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: UiTypography.cardTitle(color: Colors.black87).copyWith(fontSize: 13.5, height: 1.3)),
          if (priced.length > 1) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 36,
              child: DropdownButtonFormField<String>(
                initialValue: variant['id'].toString(),
                isExpanded: true,
                isDense: true,
                style: UiTypography.cardSubtitle(color: AppColors.textColor).copyWith(fontSize: 12.5),
                decoration: InputDecoration(
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: _kHairline)),
                ),
                items: [
                  for (final v in priced)
                    DropdownMenuItem(
                      value: v['id'].toString(),
                      child: Text(
                          (v['title']?.toString() ?? '') == 'Default variant' ? 'Standard' : v['title'].toString(),
                          overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _variantFor[p['id'].toString()] = v ?? variantId),
              ),
            ),
          ],
          if (takenBy != null && qty == 0) ...[
            const SizedBox(height: 4),
            Text(takenBy, maxLines: 2, style: UiTypography.cardMeta(color: AppColors.textColor50).copyWith(fontSize: 11.5)),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(bundleMoney((variant['price'] as num?) ?? 0),
                    style: UiTypography.cardPrice(color: Colors.black87).copyWith(fontSize: 14)),
              ),
              if (qty > 0)
                _Stepper(
                  value: qty,
                  label: '$qty',
                  compact: true,
                  onMinus: () => _change(variant['id'].toString(), qty - 1),
                  onPlus: canAdd || (_repeat && _count < _max) ? () => _change(variant['id'].toString(), qty + 1) : null,
                )
              else
                OutlinedButton(
                  onPressed: canAdd ? () => _change(variant['id'].toString(), 1) : null,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(56, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    side: const BorderSide(color: _kHairline),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('Add',
                      style: UiTypography.cardAction(color: canAdd ? AppColors.textColor : AppColors.textColor50)
                          .copyWith(fontSize: 13.5)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: const Border(top: BorderSide(color: _kHairline)),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 16, offset: const Offset(0, -4))],
        ),
        padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.of(context).padding.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children),
      );
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.label, this.onMinus, this.onPlus, this.compact = false});

  final int value;
  final String label;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = compact ? 30.0 : 38.0;
    Widget button(IconData icon, VoidCallback? onTap) => InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: 18, color: onTap == null ? AppColors.textColor50 : AppColors.primary),
          ),
        );
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: _kHairline)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          button(Icons.remove_rounded, onMinus),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 2 : 6),
            child: Text(label, style: UiTypography.cardAction(color: AppColors.textColor).copyWith(fontSize: compact ? 13 : 14)),
          ),
          button(Icons.add_rounded, onPlus),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Product page: bundles that include this product, and enquiry buttons

class ProductBundlesAndEnquiry extends StatefulWidget {
  const ProductBundlesAndEnquiry({super.key, required this.productId, required this.onEnquiry});

  final String productId;

  /// Opens the enquiry form [slug] for this product.
  final void Function(String slug) onEnquiry;

  @override
  State<ProductBundlesAndEnquiry> createState() => _ProductBundlesAndEnquiryState();
}

class _ProductBundlesAndEnquiryState extends State<ProductBundlesAndEnquiry> {
  List<Map<String, dynamic>> _bundles = const [];
  List<Map<String, dynamic>> _forms = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProductBundlesAndEnquiry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId) _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      ApiService().listBundles(productId: widget.productId),
      ApiService().listProductEnquiryForms(widget.productId),
    ]);
    if (!mounted) return;
    setState(() {
      _bundles = results[0];
      _forms = results[1];
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_bundles.isEmpty && _forms.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_bundles.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Buy it together', style: UiTypography.cardTitle(color: Colors.black87).copyWith(fontSize: 17)),
          const SizedBox(height: 10),
          for (final b in _bundles)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: BundleCard(bundle: b, productId: widget.productId)),
        ],
        for (final f in _forms) ...[
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => widget.onEnquiry(f['slug'].toString()),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              side: BorderSide(color: AppColors.primary),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text(
              (f['button_label']?.toString().trim().isNotEmpty ?? false)
                  ? f['button_label'].toString()
                  : (f['title']?.toString() ?? 'Send an enquiry'),
              style: UiTypography.cardAction(color: AppColors.primary).copyWith(fontSize: 14.5),
            ),
          ),
        ],
      ],
    );
  }
}
