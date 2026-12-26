import 'dart:async';
import 'dart:io';

import 'package:waioz/utility/store_image.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:waioz/model/add_on_products_response.dart';
import 'package:waioz/model/product_info_response.dart';
import 'package:waioz/model/product_response.dart' as ProductResponse;
import 'package:waioz/model/related_products_response.dart';
import 'package:waioz/model/review_response.dart';
import 'package:waioz/model/up_sell_products_response.dart';
import 'package:waioz/model/view_cart_model.dart';
import 'package:waioz/model/wishlist_reponse.dart';
import 'package:waioz/ui/cart_page.dart';
import 'package:waioz/ui/cart_response.dart';
import 'package:waioz/ui/phone_number_page.dart';
import 'package:waioz/ui/widgets/add_on_product_card.dart';
import 'package:waioz/ui/widgets/app_shimmer.dart';
import 'package:waioz/ui/widgets/common_header_app_bar.dart';
import 'package:waioz/ui/widgets/login_prompt.dart';
import 'package:waioz/ui/widgets/rating_widget.dart';
import 'package:waioz/ui/widgets/review_card.dart';
import 'package:waioz/ui/widgets/screen_skeletons.dart';
import 'package:waioz/ui/widgets/product_recommendation_section.dart';
import 'package:waioz/ui/widgets/view_cart.dart';
import 'package:waioz/utility/app_colors.dart';
import 'package:waioz/utility/app_link_helper.dart';
import 'package:waioz/utility/app_strings.dart';
import 'package:waioz/utility/app_utils.dart';
import 'package:waioz/utility/cart_optimistic.dart';
import 'package:waioz/utility/cart_store.dart';
import 'package:waioz/utility/variant_order.dart';
import 'package:waioz/ui/widgets/subscribe_choice.dart';
import 'package:waioz/utility/currency_util.dart';
import 'package:waioz/utility/font_utils.dart';
import 'package:waioz/utility/image_fallback_widget.dart';
import 'package:waioz/utility/page_route_utils.dart';
import 'package:waioz/utility/ui_typography.dart';

import '../api/api_service.dart';
import '../model/product_response.dart' hide Image;
import '../utility/common_html.dart';
import '../utility/full_screen_carousel.dart';
import 'bottom_nav_page.dart';
import 'bundles_page.dart';
import 'enquiry_page.dart';
import 'widgets/loyalty_earn_preview.dart';
import 'widgets/cashfree_emi_options.dart';

class ProductDetailPage extends StatefulWidget {
  final String productId;
  final bool isFromLogin;

  const ProductDetailPage(
      {super.key, required this.productId, this.isFromLogin = false});

  @override
  State<ProductDetailPage> createState() => _ProductDetailPageState();
}

class _ProductDetailPageState extends State<ProductDetailPage> {
  ProductResponse.Product? product;
  ReviewResponse? reviewResponse;
  ProductInfoResponse? productInfoResponse;
  RelatedProductsResponse? relatedProductsResponse;
  UpSellProductsResponse? upSellProductsResponse;
  AddOnProductsResponse? addOnProductsResponse;
  CartResponse? cartResponse;

  bool apiLoading = true;
  bool hasVariants = false;
  bool? productPresentInCart; // Changed to nullable to handle loading state
  bool isFavorite = false;
  String? wishlistId = '';
  int? addOnProductsCount = 0;

  //ProductResponse.Value? selectedColor;
  //ProductResponse.Value? selectedSize;
  Map<String, ProductResponse.Value?> selectedOptions = {};

  ProductResponse.Variant? selectedVariant;
  String? selectedVariantId;
  int selectedQuantity = 1;
  bool stockNotAvailable = false;

  int _cartLineItemQty = 0;
  String? _cartLineItemId;

  // Product subscriptions (backend extension `subscriptions`). The offer is
  // null when the store or this product doesn't offer subscribe and save.
  Map<String, dynamic>? _subscriptionOffer;
  bool _subscribe = false;
  String _frequencyKey = '';
  // The matched cart line's subscription (null = bought once).
  Map<String, dynamic>? _cartLineSubscription;

  bool showVariantSelection = false;

  int? cartItems;
  List<String>? cartItemImages;
  late StreamSubscription<ViewCartModel> _eventSubscription;
  StreamSubscription<CartStateEvent>? _cartStateSubscription;

  bool isLoggedIn = false;

  Map<String, File?>? videoThumbnails;

  final PageController _galleryController = PageController();
  int _currentGalleryIndex = 0;

  @override
  void initState() {
    super.initState();

    AppUtils.isLoggedIn().then((value) {
      setState(() {
        isLoggedIn = value;
      });
      fetchInitialData();
      listenToEvents();
    });
  }

  void listenToEvents() {
    _cartStateSubscription =
        eventBus.on<CartStateEvent>().listen((event) => _applyCart(event.cart));
    _eventSubscription = eventBus.on<ViewCartModel>().listen((event) {
      if (mounted) {
        setState(() {
          cartItems = event.totalItems;
          cartItemImages = event.itemImages;
        });
      }
    });
  }

  @override
  void dispose() {
    _eventSubscription
        .cancel(); // Cancel the subscription to prevent memory leaks
    _cartStateSubscription?.cancel();
    _galleryController.dispose();
    super.dispose();
  }

  Future<void> fetchInitialData() async {
    setState(() => apiLoading = true);

    try {
      await getProductsApi();
      // Await cart so qty is ready before the loader hides — avoids the
      // flash of 0→N qty after the product is visible.
      if (isLoggedIn) await getCartApi();
      if (mounted) {
        setState(() => apiLoading = false);
      }

      // Load non-critical sections in background after primary PDP is visible.
      unawaited(getRelatedProductsApi());
      unawaited(getUpSellingProductsApi());
      if (isLoggedIn) unawaited(getReviewApi());
      unawaited(getProductsInfoApi());
    } catch (e) {
      print("Error fetching initial data: $e");
      if (mounted) {
        setState(() => apiLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false, // Disable default back button
      onPopInvoked: (didPop) async {
        if (didPop) return;
        if (Navigator.of(context).canPop()) {
          Navigator.pop(context); // Normal back navigation
        } else {
          // Redirect to home when no backstack exists
          PageRouteUtils.pushAndRemoveUntil(context, BottomNavPage());
        }
      },
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          appBar: CommonHeaderAppBar(
            onBackTap: () {
              if (!widget.isFromLogin) {
                Navigator.pop(context);
              } else {
                PageRouteUtils.pushAndRemoveUntil(
                    context, const BottomNavPage());
              }
            },
            onFavTap: addFavourite,
            onShareTap: () {
              AppLinkHelper.shareProductInvite(widget.productId, context: context);
            },
            isFavorite: isFavorite, // Pass the updated favorite status here
          ),
          backgroundColor: const Color(0xFFF9F9FB),
          body: apiLoading
              ? const ProductDetailSkeleton()
              : SafeArea(
                  child: Stack(children: [
                    Column(
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 12, 16, 16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AppReveal(child: buildProductImages()),
                                  const SizedBox(height: 25),
                                  AppReveal(
                                      index: 1, child: buildProductDetails()),
                                  AppReveal(
                                      index: 2, child: buildCartSection()),
                                  ProductBundlesAndEnquiry(
                                    productId: widget.productId,
                                    onEnquiry: (slug) => PageRouteUtils.pushWithSlide(
                                      context,
                                      EnquiryPage(slug: slug, productId: widget.productId),
                                    ),
                                  ),
                                  const SizedBox(height: 15),
                                  AppReveal(
                                      index: 3,
                                      child: buildProductDescription()),
                                  AppReveal(
                                      index: 4, child: buildRelatedProducts()),
                                  AppReveal(
                                      index: 5,
                                      child: buildUpSellingProducts()),
                                  AppReveal(index: 6, child: buildReviews()),
                                  const SizedBox(height: 90),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    buildBottomButton()
                  ]),
                ),
        ),
      ),
    );
  }

  Widget buildProductImages() {
    final variantImages = selectedVariant?.metadata?.images ?? [];
    final variantVideos = productInfoResponse?.productVideo ?? [];

    final variantImageUrls = variantImages
        .map((e) => (e.url) ?? '')
        .where((url) => url.isNotEmpty)
        .toList();

    final videoUrls = variantVideos
        .map((v) => v.url ?? '')
        .where((url) => url.toLowerCase().endsWith('.mp4'))
        .toList();

    // Photos that belong to another variant (another colour) stay out once
    // the chosen one has its own; the product's shared photos follow.
    final otherVariantUrls = <String>{};
    if (variantImageUrls.isNotEmpty) {
      for (final v in product?.variants ?? const <ProductResponse.Variant>[]) {
        if (v.id == selectedVariant?.id) continue;
        final t = v.metadata?.thumbnail ?? '';
        if (t.isNotEmpty) otherVariantUrls.add(t);
        for (final img in v.metadata?.images ?? const []) {
          if ((img.url ?? '').isNotEmpty) otherVariantUrls.add(img.url!);
        }
      }
      otherVariantUrls.removeAll(variantImageUrls);
    }
    final commonImageUrls = (product?.images ?? [])
        .map((img) => img.url ?? '')
        .where((url) => url.isNotEmpty && !variantImageUrls.contains(url) && !otherVariantUrls.contains(url))
        .toList();

    final allMedia = [...variantImageUrls, ...commonImageUrls, ...videoUrls];
    final displayUrls = allMedia.isNotEmpty ? allMedia : <String>[];

    if (displayUrls.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Container(
          height: 400,
          width: double.infinity,
          color: AppColors.secondary,
          child: const ImageFallbackWidget(h: 400),
        ),
      );
    }

    // Clamp current index defensively when media list shrinks (e.g. variant change).
    final safeIndex = _currentGalleryIndex.clamp(0, displayUrls.length - 1);

    return Column(
      children: [
        SizedBox(
          height: 400,
          width: double.infinity,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Container(color: AppColors.secondary),
                ),
                Positioned.fill(
                  child: PageView.builder(
                    controller: _galleryController,
                    itemCount: displayUrls.length,
                    onPageChanged: (index) {
                      setState(() => _currentGalleryIndex = index);
                    },
                    itemBuilder: (context, index) {
                      final url = displayUrls[index];
                      final isVideo = url.toLowerCase().endsWith('.mp4');

                      return GestureDetector(
                        onTap: () {
                          PageRouteUtils.pushWithFade(
                            context,
                            FullscreenImageCarousel(
                              imageUrls: displayUrls,
                              initialIndex: index,
                              videoThumbnails: videoThumbnails,
                            ),
                          );
                        },
                        child: isVideo
                            ? Stack(
                                alignment: Alignment.center,
                                children: [
                                  if (videoThumbnails?[url] != null)
                                    Image.file(
                                      videoThumbnails![url]!,
                                      width: double.infinity,
                                      height: 400,
                                      fit: BoxFit.cover,
                                    )
                                  else
                                    Container(
                                      width: double.infinity,
                                      height: 400,
                                      color: Colors.black12,
                                      alignment: Alignment.center,
                                      child: const CircularProgressIndicator(),
                                    ),
                                  Container(
                                    width: 64,
                                    height: 64,
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.35),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.play_arrow_rounded,
                                      size: 38,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              )
                            : StoreImage(
                                imageUrl: url,
                                width: double.infinity,
                                height: 400,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) =>
                                    const ImageFallbackWidget(h: 400),
                              ),
                      );
                    },
                  ),
                ),
                // Media counter pill (e.g. "2/5")
                if (displayUrls.length > 1)
                  Positioned(
                    top: 14,
                    right: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.45),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${safeIndex + 1}/${displayUrls.length}',
                        style: FontUtils.primaryFontStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (displayUrls.length > 1) ...[
          const SizedBox(height: 14),
          // Wrap (not Row) so the dots reflow to a second line instead of
          // overflowing horizontally when a product has many media items.
          Wrap(
            alignment: WrapAlignment.center,
            runSpacing: 6,
            children: List.generate(displayUrls.length, (index) {
              final isActive = index == safeIndex;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOut,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                height: 7,
                width: isActive ? 22 : 7,
                decoration: BoxDecoration(
                  color: isActive
                      ? AppColors.primary
                      : Colors.grey.withOpacity(0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }

  Widget buildRelatedProducts() {
    return ProductRecommendationSection(
      title: relatedProductsResponse?.label ?? AppStrings.related_products,
      products: relatedProductsResponse?.products ?? const [],
    );
  }

  Widget buildUpSellingProducts() {
    return ProductRecommendationSection(
      title: upSellProductsResponse?.label ?? 'Up Selling Products',
      products: upSellProductsResponse?.products ?? const [],
    );
  }

  Widget buildProductDetails() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product?.title ?? '',
                style: UiTypography.cardTitle(
                  color: AppColors.textColor,
                ).copyWith(
                  fontSize: 22,
                  height: 1.25,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    getDisplayedPrice(),
                    style: UiTypography.cardPrice(
                      color: AppColors.primary,
                    ).copyWith(
                      fontSize: 22,
                    ),
                  ),
                  Visibility(
                    visible: selectedVariant != null &&
                        selectedVariant!
                                .calculatedPrice?.rawCalculatedAmount?.value !=
                            selectedVariant!
                                .calculatedPrice?.rawOriginalAmount?.value,
                    child: Text(
                      CurrencyUtil.appendCurrency(selectedVariant
                              ?.calculatedPrice?.rawOriginalAmount?.value ??
                          '0'),
                      style: UiTypography.cardMeta(
                        color: Colors.grey,
                      ).copyWith(
                        fontSize: 14,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                  if (getDiscountPercent() != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE7F7F0),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${getDiscountPercent()}% OFF',
                        style: FontUtils.primaryFontStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF1FA971),
                        ),
                      ),
                    ),
                ],
              ),
              CashfreeEmiOptions(
                  amount: double.tryParse(selectedVariant
                              ?.calculatedPrice?.rawCalculatedAmount?.value ??
                          '0') ??
                      0),
            ],
          ),
        ),
        // Loyalty earn preview — points this product earns
        if ((num.tryParse(selectedVariant
                        ?.calculatedPrice?.rawCalculatedAmount?.value ??
                    '') ??
                0) >
            0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: LoyaltyEarnPreview(
              orderTotal: num.tryParse(selectedVariant!
                      .calculatedPrice!.rawCalculatedAmount!.value!) ??
                  0,
              // PDP: let the backend short-circuit when this product isn't in
              // the merchant's earn-allowed list / category.
              productId: widget.productId,
            ),
          ),
      ],
    );
  }

  String getDisplayedPrice() {
    if (selectedVariant != null) {
      return CurrencyUtil.appendCurrency(
          selectedVariant!.calculatedPrice?.rawCalculatedAmount?.value ?? '0');
    }

    // fallback: show lowest variant price if product is loaded
    if (product?.variants?.isNotEmpty ?? false) {
      final prices = product?.variants
              ?.map((v) => double.tryParse(
                  v.calculatedPrice?.rawCalculatedAmount?.value ?? '9999999'))
              .whereType<double>()
              .toList() ??
          [];

      if (prices.isNotEmpty) {
        final lowest = prices.reduce((a, b) => a < b ? a : b);
        return "${AppStrings.from} ${CurrencyUtil.appendCurrency(lowest.toStringAsFixed(0))}";
      }
    }

    return '';
  }

  /// Returns the discount percentage when the variant's original amount is
  /// greater than the calculated amount, otherwise null.
  int? getDiscountPercent() {
    final calculated = double.tryParse(
        selectedVariant?.calculatedPrice?.rawCalculatedAmount?.value ?? '');
    final original = double.tryParse(
        selectedVariant?.calculatedPrice?.rawOriginalAmount?.value ?? '');

    if (calculated == null || original == null) return null;
    if (original <= calculated || original <= 0) return null;

    final percent = ((original - calculated) / original * 100).round();
    return percent > 0 ? percent : null;
  }

  ProductResponse.Variant? getSelectedVariant() {
    if (product == null || selectedOptions.isEmpty) return null;

    for (final variant in product?.variants ?? []) {
      final variantOptionIds = variant.options!.map((opt) => opt.id).toSet();

      final selectedOptionIds =
          selectedOptions.values.map((optVal) => optVal?.id).toSet();

      final isMatch = selectedOptionIds.length == variantOptionIds.length &&
          variantOptionIds.containsAll(selectedOptionIds);

      if (isMatch) return variant;
    }

    return null;
  }

  /// How many of the variant this option value would pick (the other options
  /// as currently chosen) are already in the cart: a count on the chip, like
  /// the Options sheet.
  int _cartQtyForOption(String optionId, ProductResponse.Value optionValue) {
    final picked = {...selectedOptions, optionId: optionValue};
    if (picked.values.any((v) => v == null)) return 0;
    final ids = picked.values.map((v) => v?.id).toSet();
    for (final variant in product?.variants ?? []) {
      final variantIds = (variant.options ?? []).map((opt) => opt.id).toSet();
      if (variantIds.length == ids.length && variantIds.containsAll(ids)) {
        return (cartResponse?.cart?.items ?? [])
            .where((item) => item.variantId == variant.id)
            .fold<int>(0, (n, item) => n + (item.quantity ?? 0));
      }
    }
    return 0;
  }

  Widget buildCartSection() {
    if (product?.variants?.isEmpty ?? true) {
      return const SizedBox();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        if (showVariantSelection) buildDynamicVariantSelection(),
        if (_subscriptionOffer != null) ...[
          SubscribeChoice(
            offer: _subscriptionOffer!,
            subscribe: _subscribe,
            frequencyKey: _frequencyKey,
            price: selectedVariant?.calculatedPrice?.calculatedAmount,
            onModeChanged: (v) => setState(() => _subscribe = v),
            onFrequencyChanged: (k) => setState(() {
              _frequencyKey = k;
              _subscribe = true;
            }),
          ),
          const SizedBox(height: 18),
        ],
        Text(
          AppStrings.select_qty,
          style: UiTypography.cardTitle().copyWith(fontSize: 16),
        ),
        const SizedBox(height: 10),
        buildQuantitySelector(),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget buildDynamicVariantSelection() {
    if (product?.options == null) return const SizedBox();

    List<Widget> sections = [];

    for (var option in product!.options!) {
      final title = option.title ?? '';

      sections.add(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "$title: ${selectedOptions[option.id!]?.value ?? AppStrings.select}",
            style: UiTypography.cardTitle().copyWith(fontSize: 16),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _valuesCheapestFirst(option).map((optionValue) {
                final isSelected =
                    selectedOptions[option.id!]?.id == optionValue.id;

                return GestureDetector(
                  onTap: () {
                    setState(() {
                      selectedOptions[option.id!] = optionValue;
                      updateVariant();
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOut,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 11),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primary
                            : Colors.grey.shade300,
                        width: 1.5,
                      ),
                      borderRadius: BorderRadius.circular(999),
                      color: isSelected ? AppColors.primary : Colors.white,
                    ),
                    child: Builder(builder: (context) {
                      final inCart = _cartQtyForOption(option.id!, optionValue);
                      final label = Text(
                        optionValue.value ?? '',
                        style: UiTypography.cardAction(
                          color: isSelected ? Colors.white : AppColors.textColor,
                        ),
                      );
                      if (inCart <= 0) return label;
                      return Row(mainAxisSize: MainAxisSize.min, children: [
                        label,
                        const SizedBox(width: 8),
                        Container(
                          constraints: const BoxConstraints(minWidth: 20),
                          height: 20,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isSelected ? Colors.white : AppColors.primary,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$inCart',
                            semanticsLabel: '$inCart in cart',
                            style: UiTypography.cardAction(
                              color: isSelected ? AppColors.primary : Colors.white,
                            ).copyWith(fontSize: 11, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ]);
                    }),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 15),
        ],
      ));
    }

    return Column(children: sections);
  }

  // Syncs cart state for the currently selected variant.
  // Must be called inside setState.
  void _syncCartStateForVariant() {
    if (selectedVariantId == null || cartResponse?.cart?.items == null) {
      productPresentInCart = false;
      _cartLineItemQty = 0;
      _cartLineItemId = null;
      _cartLineSubscription = null;
      return;
    }
    final items = cartResponse!.cart!.items!;
    final Item? match = items.cast<Item?>().firstWhere(
          (item) => item?.variantId == selectedVariantId,
          orElse: () => null,
        );
    _cartLineItemQty = match?.quantity ?? 0;
    _cartLineItemId = match?.id;
    _cartLineSubscription = match?.metadata?.subscription;
    productPresentInCart = _cartLineItemQty > 0;
    if (_cartLineItemQty > 0) {
      selectedQuantity = _cartLineItemQty;
    } else if (selectedQuantity < 1) {
      // Just removed at 0: back to adding one.
      selectedQuantity = 1;
    }
  }

  void updateVariant() {
    if (selectedOptions.values.any((v) => v == null)) {
      setState(() => selectedVariant = null);
      return;
    }

    final matchedVariant = getSelectedVariant();

    setState(() {
      selectedVariant = matchedVariant;
      selectedVariantId = matchedVariant?.id;
      stockNotAvailable = !isStockAvailable(selectedVariant);
      selectedQuantity = 1;
      _syncCartStateForVariant();
    });

    print("Selected Variant ID: ${selectedVariant?.id}");
    print("Stock not available: ${!isStockAvailable(selectedVariant)}");
  }

  bool isStockAvailable(ProductResponse.Variant? variant) {
    if (variant == null) return false;

    // If we don't manage inventory
    if (variant.manageInventory == false) {
      return true;
    }

    // If we allow backorders
    if (variant.allowBackorder == true) {
      return true;
    }

    // If inventory is not managed, always in stock
    if (variant.manageInventory != true) {
      return true;
    }

    // If inventory is managed, check quantity > 0
    if ((variant.inventoryQuantity ?? 0) > 0) {
      return true;
    }

    // Managed inventory with 0 quantity = out of stock
    return false;
  }

  int getMaxQuantity(ProductResponse.Variant? variant, List<Item> cartItems) {
    if (variant == null) return 10;

    // how many of this variant already in cart
    final cartQuantity = cartItems.fold<int>(0, (sum, item) {
      if (item.variantId == variant.id) {
        return sum + item.quantity!;
      }
      return sum;
    });

    // Stock only caps the quantity when it is tracked and cannot be
    // backordered — the same rule isStockAvailable uses, so a sellable
    // backorder variant (stock 0) is never refused as "max reached".
    final stockCaps = variant.manageInventory == true && variant.allowBackorder != true;
    if (stockCaps && variant.inventoryQuantity != null) {
      return (variant.inventoryQuantity! - cartQuantity).clamp(0, 9999);
    }

    // no inventory tracking — allow up to 99
    return (99 - cartQuantity).clamp(0, 99);
  }

  Widget buildProductDescription() {
    final String variantDesc =
        selectedVariant?.metadata?.description ?? '';
    final String plainDesc = product?.description ?? '';
    final String htmlDesc =
        product?.metadata?.additionalDescription ?? '';

    // Variant description overrides everything when present.
    // Otherwise show plain text description followed by rich HTML
    // additional_description (which may contain images/banners).
    final String textToShow =
        variantDesc.isNotEmpty ? variantDesc : plainDesc;
    final String htmlToShow = variantDesc.isNotEmpty ? '' : htmlDesc;

    if (textToShow.isEmpty && htmlToShow.isEmpty) return const SizedBox();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppStrings.description,
          style: UiTypography.cardTitle().copyWith(fontSize: 18),
        ),
        const SizedBox(height: 10),
        if (textToShow.isNotEmpty)
          CommonHtmlWidget(
            htmlContent: textToShow.contains('<')
                ? textToShow
                : '<p>${textToShow.replaceAll('\n\n', '</p><p>').replaceAll('\n', '<br/>')}</p>',
          ),
        if (textToShow.isNotEmpty && htmlToShow.isNotEmpty)
          const SizedBox(height: 8),
        if (htmlToShow.isNotEmpty) CommonHtmlWidget(htmlContent: htmlToShow),
      ],
    );
  }

  Widget buildRatingSection() {
    return RatingWidget(
      onRatingChanged: (rating) => print('Rating: $rating'),
      onSubmit: () => print('Review submitted!'),
    );
  }

  Widget buildReviews() {
    final customerReview = reviewResponse?.data?.customerReview;
    final productReviews = reviewResponse?.data?.productReviews ?? [];
    final hasCustomerReview = (customerReview?.id ?? '').isNotEmpty;

    if (reviewResponse == null ||
        (!hasCustomerReview && productReviews.isEmpty)) {
      return const SizedBox();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppStrings.reviews,
          style: UiTypography.cardTitle().copyWith(fontSize: 18),
        ),
        const SizedBox(height: 12),
        // Text((product?.metadata?['review_summ'] ?? "").isNotEmpty?,
        //     style: FontUtils.secondaryFontStyle(
        //         fontWeight: FontWeight.w700,
        //         fontSize: 24,
        //         color: AppColors.textColor)),
        const SizedBox(
          height: 12,
        ),
        // Text('${reviewResponse?.count?.toString()} Reviews' ?? '',
        //     style: FontUtils.primaryFontStyle(
        //         fontWeight: FontWeight.w400,
        //         fontSize: 12,
        //         color: AppColors.textColor)),
        const SizedBox(
          height: 12,
        ),
        if (hasCustomerReview)
          ReviewCard(
            profileImageUrl: AppStrings.profileImageUrl,
            name: _reviewerName(
              customerReview?.customer?.firstName,
              customerReview?.customer?.lastName,
              fallback: 'You',
            ),
            reviewText: customerReview?.description ?? "",
            rating: double.tryParse(customerReview?.rating ?? "") ?? 0,
            timestamp: _formatReviewDate(customerReview?.updatedAt),
          ),
        ListView.builder(
          physics: const NeverScrollableScrollPhysics(),
          shrinkWrap: true,
          itemCount: productReviews.length,
          itemBuilder: (context, index) {
            final review = productReviews[index];
            return ReviewCard(
              profileImageUrl: AppStrings.profileImageUrl,
              name: _reviewerName(
                review.customer?.firstName,
                review.customer?.lastName,
              ),
              reviewText: review.description ?? "",
              rating: double.tryParse(review.rating ?? "") ?? 0,
              timestamp: _formatReviewDate(review.updatedAt),
            );
          },
        ),
      ],
    );
  }

  String _reviewerName(String? firstName, String? lastName,
      {String fallback = 'Customer'}) {
    final name = [firstName, lastName]
        .where((part) => (part ?? '').trim().isNotEmpty)
        .map((part) => part!.trim())
        .join(' ');
    return name.isNotEmpty ? name : fallback;
  }

  String _formatReviewDate(DateTime? date) {
    if (date == null) return '';
    final localDate = date.toLocal();
    return 'Reviewed on ${localDate.day.toString().padLeft(2, '0')}/'
        '${localDate.month.toString().padLeft(2, '0')}/'
        '${localDate.year}';
  }

  Widget buildBottomButton() {
    return Visibility(
      visible: cartItems != null && cartItems != 0,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: cartItems != null
            ? Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.of(context).padding.bottom + 16,
                ),
                child: GestureDetector(
                  onTap: () async {
                    await PageRouteUtils.pushWithSlide(context, const CartPage());
                    if (mounted) await getCartApi();
                  },
                  child: ViewCartWidget(
                      totalItems: cartItems ?? 0, itemImages: cartItemImages),
                ),
              )
            : const SizedBox(),
      ),
    );
  }

  Widget _buildStepperButton({
    required IconData icon,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 44,
        height: 48,
        child: Icon(
          icon,
          size: 20,
          color: enabled ? AppColors.textColor : Colors.grey.shade400,
        ),
      ),
    );
  }

  Widget buildQuantitySelector() {
    final int _stepperMax = (productPresentInCart == true)
        ? (selectedVariant?.inventoryQuantity ?? 99)
        : getMaxQuantity(selectedVariant, cartResponse?.cart?.items ?? []);

    return Row(
      children: [
        // Quantity stepper (− / value / +)
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: Colors.grey.shade300),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildStepperButton(
                icon: Icons.remove_rounded,
                // Once the variant is in the cart the stepper may reach 0, and
                // the button then removes it ("Remove from cart").
                enabled: selectedQuantity > (productPresentInCart == true ? 0 : 1),
                onTap: () {
                  if (selectedQuantity > (productPresentInCart == true ? 0 : 1)) {
                    setState(() => selectedQuantity--);
                  }
                },
              ),
              SizedBox(
                width: 36,
                child: Text(
                  selectedQuantity.toString(),
                  textAlign: TextAlign.center,
                  style: FontUtils.secondaryFontStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textColor,
                  ),
                ),
              ),
              _buildStepperButton(
                icon: Icons.add_rounded,
                enabled: selectedQuantity < _stepperMax,
                onTap: () {
                  if (selectedQuantity < _stepperMax) {
                    setState(() => selectedQuantity++);
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(width: 10), // Adds spacing between stepper and button
        // "Add to Cart" button takes more space
        Expanded(
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: selectedVariantId == null && stockNotAvailable
                  ? Colors.grey
                  : AppColors.primary,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              minimumSize: const Size(double.infinity, 54),
              elevation: 0,
            ),
            onPressed: selectedVariantId == null || stockNotAvailable
                ? null
                : () async {
                    if (selectedQuantity == 0 &&
                        productPresentInCart == true &&
                        _cartLineItemId != null) {
                      CartStore.instance
                          .setLineQuantity(context, _cartLineItemId!, 0);
                      AppUtils.showToast('Removed from cart');
                      return;
                    }
                    final enteredQty = selectedQuantity;
                    final maxQty = getMaxQuantity(
                        selectedVariant, cartResponse?.cart?.items ?? []);

                    if (maxQty <= 0) {
                      AppUtils.showToast(AppStrings.max_items_stock_reached);
                      return;
                    }

                    final safeQty = (enteredQty.clamp(1, maxQty)).toInt();

                    if (safeQty < enteredQty) {
                      AppUtils.showToast(
                          '${AppStrings.can_add_upto_prefix} $maxQty ${AppStrings.items_suffix}');
                      return;
                    }

                    if (!isLoggedIn) {
                      showDialog(
                        context: context,
                        builder: (_) => Dialog(
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: LoginPrompt(
                            showClose: true,
                            onClosePressed: () {
                              Navigator.pop(context);
                            },
                            onButtonPressed: () {
                              Navigator.pop(context);
                              PageRouteUtils.push(
                                  context,
                                  PhoneNumberPage(
                                    redirectPage: ProductDetailPage(
                                      productId: widget.productId,
                                      isFromLogin: true,
                                    ),
                                  ));
                            },
                          ),
                        ),
                      );
                      return;
                    }
                    if (productPresentInCart == true &&
                        _cartLineItemId != null &&
                        _purchaseTypeChanged) {
                      // Bought the other way (once vs subscribed): swap the
                      // line for one of the chosen kind.
                      CartStore.instance
                          .setLineQuantity(context, _cartLineItemId!, 0);
                      addProductWithAddOnsToCart(
                        mainQty: selectedQuantity,
                        mainVariantId: selectedVariantId!,
                        addOns: [],
                      );
                      return;
                    }
                    if (productPresentInCart == true &&
                        _cartLineItemId != null) {
                      // Already in the cart: the button sets the line to the
                      // chosen quantity (instant, like every other cart change).
                      CartStore.instance.setLineQuantity(
                          context, _cartLineItemId!, selectedQuantity);
                      return;
                    }
                    if ((addOnProductsCount ?? 0) > 0) {
                      final selectedAddOns = await showAddOnBottomSheet(
                        context,
                        addOnProductsResponse?.products ?? [],
                      );

                      if (selectedAddOns != null) {
                        addProductWithAddOnsToCart(
                          mainQty: selectedQuantity,
                          mainVariantId: selectedVariantId!,
                          addOns: selectedAddOns,
                        );
                      }
                    } else {
                      addProductWithAddOnsToCart(
                        mainQty: selectedQuantity,
                        mainVariantId: selectedVariantId!,
                        addOns: [],
                      );
                    }
                  },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (selectedVariantId != null && !stockNotAvailable) ...[
                  const Icon(
                    Icons.shopping_bag_outlined,
                    size: 20,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    selectedVariantId == null
                        ? AppStrings.select_variant
                        : stockNotAvailable
                            ? AppStrings.out_of_stock
                            : (productPresentInCart == true && !_purchaseTypeChanged
                                ? (selectedQuantity == 0
                                    ? 'Remove from cart'
                                    : AppStrings.update_cart)
                                : (_subscriptionSelection != null
                                    ? 'Subscribe'
                                    : AppStrings.add_to_cart)),
                    style: FontUtils.primaryFontStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> getProductsApi() async {
    try {
      final apiService = ApiService();
      final response =
          await apiService.productDetail(context, widget.productId);
      if (!mounted) return;
      setState(() {
        product = response.product;
      });
      _loadSubscriptionOffer();
      if (product != null &&
          product!.variants != null &&
          product!.variants!.isNotEmpty) {
        // Case 1: Single "default variant"
        if (product!.variants!.length == 1 &&
            product!.variants!.first.title!.toLowerCase() ==
                "default variant") {
          setState(() {
            selectedVariantId = product!.variants!.first.id;
            selectedVariant = product!.variants!.first;
            showVariantSelection = false;
            stockNotAvailable = !isStockAvailable(product!.variants!.first);
          });
        } else {
          final cheapestAvailable = getCheapestAvailableVariant(product!);

          if (cheapestAvailable != null) {
            setState(() {
              selectedVariant = cheapestAvailable;
              selectedVariantId = cheapestAvailable.id;
              stockNotAvailable = !isStockAvailable(cheapestAvailable);

              // fill selectedOptions for UI highlighting
              selectedOptions = {};
              for (final opt in cheapestAvailable.options ?? []) {
                final productOption = product!.options
                    ?.where((po) => po.id == opt.optionId)
                    .cast<ProductOption?>()
                    .firstOrNull;

                if (productOption == null) continue;

                final matchedValue = productOption.values
                    ?.where((v) => v.id == opt.id)
                    .cast<Value?>()
                    .firstOrNull;

                if (matchedValue != null) {
                  selectedOptions[productOption.id!] = matchedValue;
                }
              }

              showVariantSelection = true;
            });
          }
        }
      } else {
        setState(() {
          selectedVariantId = product?.id;
          showVariantSelection = false;
        });
      }
    } catch (e) {
      rethrow;
    }
  }

  double _variantPrice(ProductResponse.Variant v) =>
      variantPriceValue(v.calculatedPrice?.rawCalculatedAmount?.value);

  /// The default variant: the cheapest one in stock, by the same rule the
  /// BASKET options sheet uses (utility/variant_order.dart). Sorts a copy, so
  /// the product's own variant list keeps its order.
  ProductResponse.Variant? getCheapestAvailableVariant(
      ProductResponse.Product product) {
    if (product.variants == null || product.variants!.isEmpty) return null;
    final sorted = sortCheapestFirst(product.variants!, _variantPrice);
    return cheapestInStock(sorted, isStockAvailable);
  }

  /// An option's values cheapest first (by the cheapest variant carrying each
  /// value), so the chips read in the same order as the options sheet.
  List<ProductResponse.Value> _valuesCheapestFirst(ProductOption option) {
    final cheapest = <String, double>{};
    for (final v in product?.variants ?? const <ProductResponse.Variant>[]) {
      final price = _variantPrice(v);
      for (final o in v.options ?? const []) {
        final id = o.id;
        if (id == null) continue;
        if (price < (cheapest[id] ?? double.infinity)) cheapest[id] = price;
      }
    }
    // The API returns an option's values in no set order. Start from the
    // catalogue's own order (the lowest variant_rank carrying each value, so
    // sizes read S to XXL), then cheapest first; equal prices keep that order.
    final rank = <String, int>{};
    for (final v in product?.variants ?? const <ProductResponse.Variant>[]) {
      final r = v.variantRank;
      if (r == null) continue;
      for (final o in v.options ?? const []) {
        final id = o.id;
        if (id != null && r < (rank[id] ?? 1 << 30)) rank[id] = r;
      }
    }
    final values = [...(option.values ?? const <ProductResponse.Value>[])];
    if (rank.isNotEmpty) {
      final index = {for (var i = 0; i < values.length; i++) values[i]: i};
      values.sort((a, b) {
        final byRank = (rank[a.id] ?? 1 << 30).compareTo(rank[b.id] ?? 1 << 30);
        return byRank != 0 ? byRank : index[a]!.compareTo(index[b]!);
      });
    }
    return sortCheapestFirst(values, (value) => cheapest[value.id] ?? double.infinity);
  }

  Future<void> getRelatedProductsApi() async {
    try {
      if ((productInfoResponse?.relatedProductCount ?? 1) == 0) {
        return;
      }
      final apiService = ApiService();
      final response =
          await apiService.relatedProducts(context, widget.productId);
      if (!mounted) return;
      setState(() => relatedProductsResponse = response);
    } catch (e) {
      print(e);
    }
  }

  Future<void> getUpSellingProductsApi() async {
    try {
      if ((productInfoResponse?.upSellingProductCount ?? 1) == 0) {
        return;
      }
      final apiService = ApiService();
      final response =
          await apiService.upSellingProducts(context, widget.productId);
      if (!mounted) return;
      setState(() => upSellProductsResponse = response);
    } catch (e) {
      debugPrint('up selling error: $e');
    }
  }

  Future<void> getReviewApi() async {
    try {
      if (!isLoggedIn) {
        return;
      }
      final apiService = ApiService();
      final response =
          await apiService.getProductReviews(context, widget.productId);
      setState(() => reviewResponse = response);
    } catch (e) {
      debugPrint('exception $e');
    }
  }

  Future<void> getProductsInfoApi() async {
    try {
      final variantId = selectedVariantId;
      if (variantId == null) return;

      final apiService = ApiService();
      final response =
          await apiService.getProductInfo(context, widget.productId, variantId);

      // Ignore stale responses when selected variant changed during request.
      if (!mounted || variantId != selectedVariantId) return;

      setState(() {
        productInfoResponse = response;
        isFavorite = productInfoResponse?.productOnWishlist ?? false;
        wishlistId = productInfoResponse?.productWishlistId ?? '';
        addOnProductsCount = productInfoResponse?.addOnProductCount ?? 0;
      });

      // Load non-critical media/add-ons after essential UI is painted.
      final productVideos = response.productVideo ?? [];
      if (productVideos.isNotEmpty) {
        final videoUrls = productVideos
            .map((v) => v.url ?? '')
            .where((url) => url.toLowerCase().endsWith('.mp4'))
            .toList();
        if (videoUrls.isNotEmpty) {
          unawaited(_loadVideoThumbnails(videoUrls, variantId));
        }
      }

      if ((response.addOnProductCount ?? 0) > 0) {
        unawaited(_loadAddOnProducts(variantId));
      }
      if ((response.relatedProductCount ?? 0) > 0 &&
          (relatedProductsResponse?.products?.isEmpty ?? true)) {
        unawaited(getRelatedProductsApi());
      }
      if ((response.upSellingProductCount ?? 0) > 0 &&
          (upSellProductsResponse?.products?.isEmpty ?? true)) {
        unawaited(getUpSellingProductsApi());
      }
    } catch (e) {
      debugPrint('product info error: $e');
    }
  }

  Future<void> _loadVideoThumbnails(
      List<String> videoUrls, String requestVariantId) async {
    final thumbnails = await generateVideoThumbnails(videoUrls);
    if (!mounted || selectedVariantId != requestVariantId) return;

    setState(() {
      videoThumbnails = thumbnails;
    });
  }

  Future<void> _loadAddOnProducts(String requestVariantId) async {
    try {
      final apiService = ApiService();
      final response =
          await apiService.addOnProducts(context, widget.productId);
      if (!mounted || selectedVariantId != requestVariantId) return;
      final products = response.products ?? [];
      setState(() {
        addOnProductsResponse = response;
        // All addon products are out of stock — skip the popup
        if (products.isEmpty) addOnProductsCount = 0;
      });
    } catch (e) {
      // Add-on load is non-blocking for primary PDP render.
      if (mounted) setState(() => addOnProductsCount = 0);
    }
  }

  Map<String, dynamic>? get _subscriptionSelection =>
      SubscribeChoice.selection(_subscriptionOffer, _subscribe, _frequencyKey);

  /// True when the cart holds this variant bought the other way (or on a
  /// different frequency) from what the shopper has now chosen.
  bool get _purchaseTypeChanged {
    if (_subscriptionOffer == null || productPresentInCart != true) return false;
    final want = _subscriptionSelection;
    final have = _cartLineSubscription;
    if (want == null && have == null) return false;
    if (want == null || have == null) return true;
    return '${want['interval']}:${want['interval_count']}' !=
        '${have['interval']}:${have['interval_count']}';
  }

  Future<void> _loadSubscriptionOffer() async {
    final id = product?.id;
    if (id == null) return;
    final offer = await ApiService().getSubscriptionOffer(id);
    if (!mounted || offer == null) return;
    final list = SubscribeChoice.frequenciesOf(offer);
    if (list.isEmpty) return;
    setState(() {
      _subscriptionOffer = offer;
      _frequencyKey = SubscribeChoice.keyOf(list.first);
      // A line already subscribed opens on its own choice.
      final have = _cartLineSubscription;
      if (have != null) {
        _subscribe = true;
        _frequencyKey = '${have['interval']}:${have['interval_count']}';
      }
    });
  }

  // The badge and cart change on tap; each add waits its turn in the cart
  // queue and rolls back with the server's message when it is refused.
  void addProductWithAddOnsToCart({
    required int mainQty,
    required String mainVariantId,
    required List<ProductResponse.Product> addOns,
  }) {
    final store = CartStore.instance;
    final subscription = _subscriptionSelection;
    final price = selectedVariant?.calculatedPrice?.calculatedAmount;
    final discount = (subscription?['discount_percent'] as num?) ?? 0;
    store.addVariant(
      context,
      ProvisionalLine(
        variantId: mainVariantId,
        quantity: mainQty,
        productId: product?.id,
        productTitle: product?.title,
        variantTitle: selectedVariant?.title,
        thumbnail: product?.thumbnail,
        // The server sets the real subscription price; this is the
        // optimistic figure until it answers.
        unitPrice: price == null || subscription == null
            ? price
            : (price * (100 - discount)).round() / 100,
        choosesPurchaseType: _subscriptionOffer != null,
        subscription: subscription,
      ),
    );

    for (final addOn in addOns) {
      final variant = addOn.variants?.firstOrNull;
      final variantId = variant?.id;
      if (variantId == null) continue;
      store.addVariant(
        context,
        ProvisionalLine(
          variantId: variantId,
          quantity: mainQty,
          productId: addOn.id,
          productTitle: addOn.title,
          variantTitle: variant?.title,
          thumbnail: addOn.thumbnail,
          unitPrice: variant?.calculatedPrice?.calculatedAmount,
        ),
      );
    }
  }

  Future<void> addFavourite() async {
    if (!isLoggedIn) {
      return;
    }

    if (!isFavorite) {
      try {
        final apiService = ApiService();
        WishlistResponse wishlistResponse =
            await apiService.addFavourite(context, widget.productId);
        setState(() {
          wishlistId = wishlistResponse.wishlistElement?.id;
          isFavorite = true;
        });
      } catch (e) {
        print(e);
      }
    } else {
      if (wishlistId != null && wishlistId!.isNotEmpty) {
        removeFavourite(widget.productId, wishlistId);
      }
    }
  }

  void removeFavourite(String? productId, String? wishlistId) async {
    try {
      final ApiService apiService = ApiService();
      await apiService.deleteFavourite(context, productId, wishlistId);
      if (mounted) {
        setState(() {
          isFavorite = false;
        });
      }
    } catch (e) {
      print(e);
    }
  }

  Future<void> getCartApi() async {
    if (!isLoggedIn) return;
    _applyCart(await CartStore.instance.refresh(context));
  }

  void _applyCart(CartResponse cart) {
    if (!mounted) return;
    setState(() {
      cartResponse = cart;
      _syncCartStateForVariant();
    });
  }

  Future<List<ProductResponse.Product>?> showAddOnBottomSheet(
    BuildContext context,
    List<ProductResponse.Product>? productList,
  ) async {
    return await showModalBottomSheet<List<ProductResponse.Product>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) {
        return StatefulBuilder(
          builder: (context, setState) {
            return SafeArea(
              child: SizedBox(
                height: MediaQuery.of(context).size.height * 0.75,
                child: Column(
                  children: [
                    // Header
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Center(
                              child: Text(
                                AppStrings.add_ons,
                                style: FontUtils.primaryFontStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),

                    const Divider(height: 1),

                    // Product List
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        itemCount: productList?.length ?? 0,
                        itemBuilder: (context, index) {
                          final product = productList?[index];
                          return AddOnProductCard(
                            product: product,
                            onToggle: () {
                              setState(() {
                                product?.isSelected = !product.isSelected;
                              });
                            },
                          );
                        },
                      ),
                    ),

                    // Sticky Button
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.all(16),
                      child: ElevatedButton(
                        onPressed: () {
                          final selected =
                              productList?.where((p) => p.isSelected).toList();
                          Navigator.of(context).pop(selected);
                        },
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          backgroundColor: AppColors.primary,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        child: Text(
                          AppStrings.add_to_cart,
                          style: FontUtils.primaryFontStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<Map<String, File?>> generateVideoThumbnails(
      List<String> videoUrls) async {
    final cacheDir = await getTemporaryDirectory();
    final Map<String, File?> thumbnailMap = {};

    for (final url in videoUrls) {
      final fileName =
          Uri.parse(url).pathSegments.last.replaceAll('.mp4', '.jpg');
      final cachedFile = File('${cacheDir.path}/$fileName');

      if (await cachedFile.exists()) {
        thumbnailMap[url] = cachedFile;
        continue;
      }

      try {
        final uint8list = await VideoThumbnail.thumbnailData(
          video: url,
          imageFormat: ImageFormat.JPEG,
          maxWidth: 320,
          quality: 75,
        );

        if (uint8list != null) {
          await cachedFile.writeAsBytes(uint8list);
          thumbnailMap[url] = cachedFile;
        }
      } catch (e) {
        print('Thumbnail generation failed for $url: $e');
        thumbnailMap[url] = null;
      }
    }

    return thumbnailMap;
  }
}
