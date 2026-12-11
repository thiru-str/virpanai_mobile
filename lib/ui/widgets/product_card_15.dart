import 'package:flutter/material.dart';
import 'package:waioz/model/home_page_response.dart';
import 'package:waioz/model/product_response.dart';
import 'package:waioz/ui/widgets/home/placket/placket_sections.dart';

/// productView15: the PLACKET product tile on list pages (Zest & Zip). Colour
/// dots switch the photo; "Add to bag" asks for a size in the colour shown.
/// The list product is turned into the home item shape the tile reads.
class ProductCard15 extends StatelessWidget {
  final Product product;
  final VoidCallback onTapCard;
  const ProductCard15({super.key, required this.product, required this.onTapCard});

  static Map<String, dynamic> asItem(Product product) {
    final variants = product.variants ?? const <Variant>[];
    final titles = {for (final o in product.options ?? const <ProductOption>[]) o.id: (o.title ?? '').toLowerCase()};
    num? low;
    num? lowMrp;
    for (final v in variants) {
      final p = v.calculatedPrice?.calculatedAmount;
      if (p != null && (low == null || p < low)) {
        low = p;
        lowMrp = v.calculatedPrice?.originalAmount;
      }
    }
    String hexOf(Value o) {
      final m = o.metadata;
      final h = m is Map ? (m['hex_color_code'] ?? '').toString() : '';
      return h == 'invalid' ? '' : h;
    }

    return {
      'id': product.id,
      'title': product.title,
      'image': product.cardThumbnail,
      'prices': {'selling_price': low?.toString() ?? '', 'original_price': lowMrp?.toString() ?? ''},
      'product_options': [
        for (final o in product.options ?? const <ProductOption>[])
          {'title': o.title, 'v_values': [for (final v in o.values ?? const <Value>[]) v.value]}
      ],
      'product_variants': [
        for (final v in variants)
          {
            'variant_id': v.id,
            'variant_title': v.title,
            'variant_thumbnail': v.metadata?.thumbnail ??
                ((v.metadata?.images ?? const []).isNotEmpty ? v.metadata!.images!.first.url : ''),
            'variant_options': [
              for (final o in v.options ?? const <Value>[])
                {
                  'option_value': o.value,
                  'hex_color_value': hexOf(o),
                  'is_allow_swatches': hexOf(o).isNotEmpty || (titles[o.optionId] ?? '').startsWith('colo'),
                }
            ],
          }
      ],
    };
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth.isFinite ? box.maxWidth : 172.0;
        return PlacketProductTile(item: LayoutDatum.fromJson(asItem(product)), width: w, onTap: onTapCard);
      });
}
