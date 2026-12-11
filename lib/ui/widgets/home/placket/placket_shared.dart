import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:waioz/model/home_page_response.dart';
import 'package:waioz/ui/bottom_nav_page.dart';
import 'package:waioz/ui/product_detail_page.dart';
import 'package:waioz/ui/widgets/home/basket/basket_shared.dart';
import 'package:waioz/ui/widgets/login_prompt.dart';
import 'package:waioz/utility/app_utils.dart';
import 'package:waioz/utility/cart_store.dart';
import 'package:waioz/utility/font_utils.dart';
import 'package:waioz/utility/page_route_utils.dart';
import 'package:waioz/utility/redirect_utils.dart';

/// PLACKET: the app side of the web placket-*.tsx sections (Zest & Zip, 2026-12).
/// A white page, one ink, real campaign film and photography, sentence case,
/// Phosphor light icons, 10px buttons and 14px cards. Type follows the admin
/// Title Font / Content Font (Wix Madefor Display + Text for Zest & Zip).

const placketInk = Color(0xFF161616);
const placketMuted = Color(0xFF5B5B59);
const placketCard = Color(0xFFF1F0EE);
const placketLine = Color(0xFFE3E2DF);
const placketPaper = Colors.white;

TextStyle placketDisplay(double size, {Color color = placketInk, FontWeight weight = FontWeight.w600}) =>
    FontUtils.primaryFontStyle(fontSize: size, fontWeight: weight, color: color, letterSpacing: size >= 24 ? -0.4 : -0.1)
        .copyWith(height: 1.16);

TextStyle placketText(double size, {Color color = placketInk, FontWeight weight = FontWeight.w400, double height = 1.5}) =>
    FontUtils.secondaryFontStyle(fontSize: size, fontWeight: weight, color: color).copyWith(height: height);

/// A section's colours from its Style tab, with the family's defaults.
class PlacketColors {
  final Color bg;
  final Color ink;
  final Color muted;
  final Color card;
  final Color accent;
  const PlacketColors(this.bg, this.ink, this.muted, this.card, this.accent);

  factory PlacketColors.of(Content c) {
    final bg = basketParseColor(c.layoutBgColor) ?? placketPaper;
    final dark = bg.computeLuminance() < 0.4;
    final ink = basketParseColor(c.layoutSecondaryColor) ?? (dark ? const Color(0xFFF6F6F4) : placketInk);
    final card = basketParseColor(c.layoutCardColor) ?? (dark ? const Color(0xFF242422) : placketCard);
    final accent = basketParseColor(c.layoutPrimaryColor) ?? ink;
    return PlacketColors(bg, ink, ink.withValues(alpha: dark ? 0.72 : 0.68), card, accent);
  }

  bool get dark => bg.computeLuminance() < 0.4;
}

/// Phosphor light icons bundled as images/placket_<name>.svg
class PlacketIcon extends StatelessWidget {
  final String name;
  final double size;
  final Color color;
  const PlacketIcon(this.name, {super.key, this.size = 22, this.color = placketInk});

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'images/placket_$name.svg',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      );
}

/// Section opening: an optional short line, the heading, an optional paragraph
/// and a plain "View all" link on the right.
class PlacketHead extends StatelessWidget {
  final String kicker;
  final String title;
  final String body;
  final PlacketColors colors;
  final String linkLabel;
  final VoidCallback? onLink;
  const PlacketHead({
    super.key,
    this.kicker = '',
    required this.title,
    this.body = '',
    required this.colors,
    this.linkLabel = '',
    this.onLink,
  });

  @override
  Widget build(BuildContext context) {
    if (title.isEmpty && kicker.isEmpty && body.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (kicker.isNotEmpty) ...[
          Text(kicker, style: placketText(13, color: colors.muted, weight: FontWeight.w500)),
          const SizedBox(height: 6),
        ],
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Text(title, style: placketDisplay(25, color: colors.ink))),
          if (onLink != null && linkLabel.isNotEmpty) ...[
            const SizedBox(width: 12),
            PlacketLink(label: linkLabel, color: colors.ink, onTap: onLink!),
          ],
        ]),
        if (body.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(body, style: placketText(14.5, color: colors.muted)),
        ],
      ]),
    );
  }
}

class PlacketLink extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;
  const PlacketLink({super.key, required this.label, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Text(
            label,
            style: placketText(14, color: color, weight: FontWeight.w600).copyWith(
              decoration: TextDecoration.underline,
              decorationColor: color.withValues(alpha: 0.5),
              decorationThickness: 1.2,
            ),
          ),
        ),
      );
}

/// A 10px button: filled in the ink, or outlined.
class PlacketButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final bool filled;
  final bool expand;
  const PlacketButton({
    super.key,
    required this.label,
    required this.onTap,
    this.color = placketInk,
    this.filled = true,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final on = color.computeLuminance() > 0.5 ? placketInk : Colors.white;
    final child = Text(label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: placketText(15, color: filled ? on : color, weight: FontWeight.w600, height: 1.2));
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
    const pad = EdgeInsets.symmetric(horizontal: 20, vertical: 14);
    final button = filled
        ? FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: on, shape: shape, padding: pad, elevation: 0),
            child: child)
        : OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
                foregroundColor: color, shape: shape, padding: pad, side: BorderSide(color: color.withValues(alpha: 0.4))),
            child: child);
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// Runs a section or item redirect when it has one.
VoidCallback? placketGo(BuildContext context, RedirectData? r) {
  if (r == null || (r.redirectType ?? '').isEmpty) return null;
  return () => RedirectUtils.handleContentRedirectViewAll(context: context, redirectData: r);
}

void placketOpenProduct(BuildContext context, String id, {String? variantId}) {
  if (id.isEmpty) return;
  PageRouteUtils.pushWithSlide(context, ProductDetailPage(productId: id));
}

/// An item's alternate field names (v8 passes custom items as saved).
String placketField(LayoutDatum d, List<String> keys) => basketField(d, keys);

// ── Colours and sizes ───────────────────────────────────────────────────────
/// One colour of a Colour x Size product: its swatch, its photo and the
/// variant for each size, in the catalogue's order.
class PlacketColour {
  final String name;
  final Color? swatch;
  String photo;
  final List<MapEntry<String, String>> sizes; // size -> variant id
  PlacketColour(this.name, this.swatch, this.photo) : sizes = [];
}

/// The colours of a home product item (v8 product_variants). Variants that
/// carry a swatch hex are the colour; the other option value is the size.
List<PlacketColour> placketColours(LayoutDatum d) {
  final list = d.raw['product_variants'];
  final out = <String, PlacketColour>{};
  if (list is! List) return const [];
  for (final v in list.whereType<Map>()) {
    final id = (v['variant_id'] ?? v['id'] ?? '').toString();
    if (id.isEmpty) continue;
    final opts = (v['variant_options'] is List ? v['variant_options'] as List : const []).whereType<Map>().toList();
    Map? colour;
    for (final o in opts) {
      final hex = (o['hex_color_value'] ?? '').toString();
      if (hex.isNotEmpty || o['is_allow_swatches'] == true) {
        colour = o;
        break;
      }
    }
    final others = opts.where((o) => !identical(o, colour)).map((o) => (o['option_value'] ?? '').toString()).where((s) => s.isNotEmpty);
    final name = (colour?['option_value'] ?? '').toString();
    final key = name.isEmpty ? '_' : name;
    final entry = out.putIfAbsent(
        key, () => PlacketColour(name, basketParseColor((colour?['hex_color_value'] ?? '').toString()), ''));
    final photo = (v['variant_thumbnail'] ?? '').toString();
    if (entry.photo.isEmpty && photo.isNotEmpty) entry.photo = photo;
    entry.sizes.add(MapEntry(others.isEmpty ? (v['variant_title'] ?? 'One size').toString() : others.join(' / '), id));
  }
  // the payload's variants come in no set order: follow the product's own
  // option lists (colours as the merchant listed them, sizes S to XXL)
  final order = <String, int>{};
  final options = d.raw['product_options'];
  if (options is List) {
    for (final o in options.whereType<Map>()) {
      final values = o['v_values'];
      if (values is List) {
        for (var i = 0; i < values.length; i++) {
          order.putIfAbsent(values[i].toString(), () => i);
        }
      }
    }
  }
  int rank(String v) => order[v] ?? 999;
  final colours = out.values.toList()..sort((a, b) => rank(a.name).compareTo(rank(b.name)));
  for (final c in colours) {
    c.sizes.sort((a, b) => rank(a.key).compareTo(rank(b.key)));
  }
  return colours;
}

/// The colour whose photo the product leads with, else the first.
int placketLeadColour(List<PlacketColour> colours, String? cover) {
  final c = (cover ?? '').trim();
  if (c.isNotEmpty) {
    final i = colours.indexWhere((x) => x.photo == c);
    if (i >= 0) return i;
  }
  return 0;
}

/// Adds one of [variantId] to the bag; guests sign in first, as on the product page.
Future<void> placketAddVariant(BuildContext context, String variantId,
    void Function(int delta, String variantId)? onCartQtyChanged) async {
  HapticFeedback.lightImpact();
  if (onCartQtyChanged != null) {
    onCartQtyChanged(1, variantId);
    return;
  }
  if (!await AppUtils.isLoggedIn()) {
    if (context.mounted) await showLoginPromptDialog(context, redirectPage: const BottomNavPage());
    return;
  }
  if (context.mounted) await CartStore.instance.changeVariantQuantity(context, variantId, 1);
}

/// "Add your size": the shown colour's sizes as buttons. One size goes
/// straight in.
Future<void> placketChooseSize(BuildContext context, LayoutDatum item, PlacketColour colour,
    void Function(int delta, String variantId)? onCartQtyChanged) async {
  if (colour.sizes.length == 1) return placketAddVariant(context, colour.sizes.first.value, onCartQtyChanged);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.white,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Add your size', style: placketDisplay(22)),
          const SizedBox(height: 4),
          Text(
            colour.name.isEmpty ? (item.title ?? '') : '${item.title ?? ''} in ${colour.name.toLowerCase()}',
            style: placketText(14, color: placketMuted),
          ),
          const SizedBox(height: 18),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final s in colour.sizes)
              SizedBox(
                width: 64,
                height: 48,
                child: OutlinedButton(
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    placketAddVariant(context, s.value, onCartQtyChanged);
                  },
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    foregroundColor: placketInk,
                    side: const BorderSide(color: placketLine),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(s.key, style: placketText(15, weight: FontWeight.w600, height: 1.1)),
                ),
              ),
          ]),
          const SizedBox(height: 16),
          PlacketLink(
            label: 'Size chart and details',
            color: placketInk,
            onTap: () {
              Navigator.of(sheet).pop();
              placketOpenProduct(context, item.id ?? '');
            },
          ),
        ]),
      ),
    ),
  );
}

/// Rating stars, filled to the whole number.
class PlacketStars extends StatelessWidget {
  final double rating;
  final Color color;
  final double size;
  const PlacketStars({super.key, this.rating = 5, this.color = placketInk, this.size = 14});

  @override
  Widget build(BuildContext context) => Semantics(
        label: '${rating.toStringAsFixed(rating % 1 == 0 ? 0 : 1)} out of 5',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 5; i++)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: PlacketIcon('star', size: size, color: i < rating.round() ? color : color.withValues(alpha: 0.2)),
            ),
        ]),
      );
}
