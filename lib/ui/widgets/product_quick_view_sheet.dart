import 'package:flutter/material.dart';
import 'package:waioz/utility/store_image.dart';
import 'package:waioz/utility/app_colors.dart';
import 'package:waioz/utility/image_fallback_widget.dart';
import '../../api/api_service.dart';
import 'package:waioz/model/product_response.dart' as ProductResponse;
import 'package:waioz/ui/bottom_nav_page.dart';
import 'package:waioz/ui/widgets/login_prompt.dart';
import 'package:waioz/utility/app_utils.dart';
import 'package:waioz/utility/font_utils.dart';

import '../../utility/cart_optimistic.dart';
import '../../utility/cart_store.dart';
import '../../utility/app_strings.dart';
import '../../utility/currency_util.dart';

class ProductQuickViewSheet extends StatefulWidget {
  final String productId;

  const ProductQuickViewSheet({Key? key, required this.productId})
      : super(key: key);

  @override
  State<ProductQuickViewSheet> createState() => _ProductQuickViewSheetState();
}

class _ProductQuickViewSheetState extends State<ProductQuickViewSheet> {
  ProductResponse.Product? product;
  int selectedQuantity = 1;
  ProductResponse.Variant? selectedVariant;
  String? selectedVariantId;
  Map<String, ProductResponse.Value?> selectedOptions = {};
  bool loadFailed = false;

  @override
  void initState() {
    super.initState();
    fetchProduct();
  }

  Future<void> fetchProduct() async {
    try {
      final response = await ApiService().productDetail(context, widget.productId);
      if (!mounted) return;
      final loaded = response.product;
      setState(() {
        product = loaded;
        loadFailed = loaded == null;
        selectedOptions.clear();
        final firstVariant = loaded?.variants?.firstOrNull;
        for (final option in loaded?.options ?? const <ProductResponse.ProductOption>[]) {
          if (option.id == null) continue;
          final value = (firstVariant?.options ?? const <ProductResponse.Value>[])
              .where((value) => value.optionId == option.id).firstOrNull;
          if (value != null) selectedOptions[option.id!] = value;
        }
        selectedVariant = firstVariant;
        selectedVariantId = firstVariant?.id;
      });
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    }
  }

  void chooseValue(String optionId, ProductResponse.Value value) {
    final variants = product?.variants ?? const <ProductResponse.Variant>[];
    final proposed = {...selectedOptions, optionId: value};
    bool hasValues(ProductResponse.Variant variant, Iterable<ProductResponse.Value?> values) =>
        values.whereType<ProductResponse.Value>().every((selected) =>
            (variant.options ?? const <ProductResponse.Value>[]).any((v) => v.id == selected.id));
    final exact = variants.where((variant) => hasValues(variant, proposed.values)).firstOrNull;
    final fallback = variants.where((variant) => hasValues(variant, [value])).firstOrNull;
    final chosen = exact ?? fallback;
    if (chosen == null) return;
    setState(() {
      selectedVariant = chosen;
      selectedVariantId = chosen.id;
      if (exact != null) {
        selectedOptions = proposed;
      } else {
        selectedOptions = {
          for (final option in product?.options ?? const <ProductResponse.ProductOption>[])
            if (option.id != null)
              for (final chosenValue in chosen.options ?? const <ProductResponse.Value>[])
                if (chosenValue.optionId == option.id) option.id!: chosenValue,
        };
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      minChildSize: 0.48,
      maxChildSize: 0.93,
      expand: false,
      builder: (context, scrollController) {
        return Stack(
          children: [
            Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
              child: product == null
                  ? Center(child: loadFailed
                      ? TextButton(onPressed: () { setState(() => loadFailed = false); fetchProduct(); },
                          child: const Text('Could not load options. Try again'))
                      : CircularProgressIndicator(color: AppColors.primary))
                  : SingleChildScrollView(
                      controller: scrollController,
                      padding: const EdgeInsets.only(bottom: 110),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(child: Container(width: 42, height: 4,
                            decoration: BoxDecoration(color: const Color(0xFFD9D0D5),
                              borderRadius: BorderRadius.circular(3)))),
                          const SizedBox(height: 18),
                          Text('Choose your options',
                            style: FontUtils.primaryFontStyle(fontSize: 19,
                              fontWeight: FontWeight.w700, color: AppColors.textColor)),
                          const SizedBox(height: 16),
                          buildImageSection(),
                          const SizedBox(height: 16),
                          Text(
                            product?.title ?? '',
                            style: FontUtils.primaryFontStyle(
                                fontWeight: FontWeight.w700, fontSize: 16),
                          ),
                          const SizedBox(height: 8),
                          buildPrice(),
                          const SizedBox(height: 8),
                          buildVariants(),
                        ],
                      ),
                    ),
            ),
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: SafeArea(top: false, child: Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                decoration: const BoxDecoration(color: Colors.white,
                  border: Border(top: BorderSide(color: Color(0xFFF0EAED)))),
                child: Row(
                  children: [
                    Container(
                      height: 48,
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFE1D8DC)),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Row(children: [
                        IconButton(onPressed: selectedQuantity > 1
                            ? () => setState(() => selectedQuantity--) : null,
                          icon: const Icon(Icons.remove, size: 17)),
                        Text('$selectedQuantity', style: FontUtils.primaryFontStyle(
                          fontSize: 14, fontWeight: FontWeight.w700)),
                        IconButton(onPressed: selectedQuantity < 10
                            ? () => setState(() => selectedQuantity++) : null,
                          icon: const Icon(Icons.add, size: 17)),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: SizedBox(height: 48, child: buildAddToCartButton())),
                  ],
                ),
              )),
            ),
            Positioned(
              top: 12,
              right: 16,
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                    boxShadow: [BoxShadow(color: Color(0x18000000), blurRadius: 8)],
                  ),
                  padding: const EdgeInsets.all(8),
                  child: const Icon(Icons.close, size: 20),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget buildImageSection() {
    return SizedBox(
      height: 190,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: product?.images?.length ?? 0,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, index) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: 145,
              color: const Color(0xFFF7F3F5),
              child: StoreImage(
                imageUrl: product!.images![index].url ?? '',
                fit: BoxFit.cover,
                errorWidget: (context, url, error) => const ImageFallbackWidget(
                  w: 145,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget buildPrice() {
    final price = selectedVariant?.calculatedPrice?.calculatedAmount?.toString() ?? '0';
    return Text(
      CurrencyUtil.appendCurrency(price),
      style: FontUtils.primaryFontStyle(
          fontWeight: FontWeight.w800,
          fontSize: 19,
          color: AppColors.primary),
    );
  }

  Widget buildVariants() {
    final options = product?.options ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: options.map((option) {
        final optionId = option.id;
        if (optionId == null) return SizedBox.shrink();

        final values = option.values ?? [];

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                option.title ?? '',
                style: FontUtils.primaryFontStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: values.map((val) {
                  final isSelected = selectedOptions[optionId]?.id == val.id;
                  final isAvailable = (product?.variants ?? const <ProductResponse.Variant>[]).any(
                    (variant) => (variant.options ?? const <ProductResponse.Value>[])
                      .any((value) => value.id == val.id));
                  return GestureDetector(
                    onTap: isAvailable ? () => chooseValue(optionId, val) : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        border: Border.all(color: isSelected
                            ? AppColors.primary : const Color(0xFFDCD5D9)),
                        borderRadius: BorderRadius.circular(10),
                        color: isSelected ? AppColors.primary
                            : isAvailable ? Colors.white : const Color(0xFFF2EFF1),
                      ),
                      child: Text(
                        val.value ?? '',
                        style: FontUtils.primaryFontStyle(fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isSelected ? Colors.white :
                              isAvailable ? AppColors.textColor : Colors.grey),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget buildAddToCartButton() {
    return ElevatedButton(
      onPressed: selectedVariantId == null ? null : () async {
              if (!await AppUtils.isLoggedIn()) {
                if (mounted) await showLoginPromptDialog(context,
                    redirectPage: const BottomNavPage());
                return;
              }
              if (!mounted) return;
              final result = await CartStore.instance.addVariant(
                context,
                ProvisionalLine(
                  variantId: selectedVariantId!,
                  quantity: selectedQuantity,
                  productId: product?.id,
                  productTitle: product?.title,
                  variantTitle: selectedVariant?.title,
                  thumbnail: product?.thumbnail,
                  unitPrice: selectedVariant?.calculatedPrice?.calculatedAmount,
                ),
              );
              if (mounted && result != null) Navigator.pop(context);
            },
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        padding: const EdgeInsets.symmetric(vertical: 10),
      ),
      child: Text(AppStrings.add_to_cart,
          style: FontUtils.primaryFontStyle(color: Colors.white,
            fontSize: 14, fontWeight: FontWeight.w700)),
    );
  }
}
