import 'package:waioz/ui/widgets/floating_cart.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:waioz/model/product_response.dart';
import 'package:waioz/ui/filter_page.dart';
import 'package:waioz/ui/product_detail_page.dart';
import 'package:waioz/ui/bottom_nav_page.dart';
import 'package:waioz/ui/widgets/login_prompt.dart';
import 'package:waioz/ui/widgets/product_quick_view_sheet.dart';
import 'package:waioz/ui/widgets/no_orders_widget.dart';
import 'package:waioz/ui/widgets/app_shimmer.dart';
import 'package:waioz/ui/widgets/product_view.dart';
import 'package:waioz/ui/widgets/screen_skeletons.dart';
import 'package:waioz/utility/app_colors.dart';
import 'package:waioz/utility/app_strings.dart';
import 'package:waioz/utility/font_utils.dart';
import 'package:waioz/utility/page_route_utils.dart';
import 'package:waioz/utility/app_utils.dart';
import 'package:waioz/utility/cart_optimistic.dart';
import 'package:waioz/utility/cart_store.dart';
import 'package:waioz/utility/ui_typography.dart';

import '../api/api_service.dart';
import '../utility/app_assets.dart';
import '../utility/shared_preferences_util.dart';
import 'widgets/common_header_app_bar.dart';

class ProductPage extends StatefulWidget {
  final String categoryId;
  final String collectionId;
  final String tagId;
  final bool isFromBrand;

  /// Opens the list already searched for this text (a "results/<text>" link).
  final String initialQuery;
  final String heading;

  const ProductPage(
      {super.key,
      this.categoryId = '',
      this.isFromBrand = false,
      this.collectionId = '',
      this.tagId = '',
      this.initialQuery = '',
      this.heading = ''});

  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  ProductsResponse? productsResponse;
  bool apiLoading = true;
  TextEditingController searchController = TextEditingController();
  List<Product> filteredProducts = [];
  List<String> selectedCollectionsList = [];
  List<String> selectedCategoriesList = [];
  List<String> selectedTagsList = [];
  double? minPrice;
  double? maxPrice;
  String? sortBy;
  FilterSection selectedSection = FilterSection.collections;

  int currentPage = 0;
  final int pageSize = 20;
  bool hasMore = true;
  bool isPaginating = false;
  bool isFilterApplied = false;
  ScrollController scrollController = ScrollController();
  String? productViewType = ProductCardType.productView1.name;

  @override
  void initState() {
    super.initState();
    // A category/collection/tag supplied while opening this page is already
    // an applied product filter. Keep it in the same state used by the filter
    // page so it is visibly preselected when the drawer opens.
    selectedCategoriesList = _splitFilterIds(widget.categoryId);
    selectedCollectionsList = _splitFilterIds(widget.collectionId);
    selectedTagsList = _splitFilterIds(widget.tagId);
    isFilterApplied = selectedCategoriesList.isNotEmpty ||
        selectedCollectionsList.isNotEmpty ||
        selectedTagsList.isNotEmpty;
    _loadProductViewType();
    // Set before the listener is attached, so the first load already searches.
    if (widget.initialQuery.trim().isNotEmpty) {
      searchController.text = widget.initialQuery.trim();
    }
    _previousSearchText = searchController.text.trim();
    getProductsApi(
        categoryIds: selectedCategoriesList.join(','),
        collectionIds: selectedCollectionsList.join(','),
        tagIds: selectedTagsList.join(','),
        searchString: searchController.text.trim());
    scrollController.addListener(() {
      if (!scrollController.hasClients) return;

      if (scrollController.position.pixels >=
              scrollController.position.maxScrollExtent - 200 &&
          hasMore &&
          !isPaginating &&
          !apiLoading) {
        loadMoreProducts();
      }
    });
    searchController.addListener(() {
      _debounceSearch(searchController.text);
    });
  }

  List<String> _splitFilterIds(String ids) => ids
      .split(',')
      .map((id) => id.trim())
      .where((id) => id.isNotEmpty)
      .toList();

  Future<void> _loadProductViewType() async {
    final type = await SharedPreferencesUtil().getString('product_view');
    if (!mounted) return;
    setState(() {
      productViewType = type;
    });
  }

  void loadMoreProducts() {
    isPaginating = true;
    currentPage++;
    getProductsApi(
      categoryIds: selectedCategoriesList.join(','),
      collectionIds: selectedCollectionsList.join(','),
      tagIds: selectedTagsList.join(','),
      searchString: searchController.text,
      minPrice: minPrice,
      maxPrice: maxPrice,
      sortBy: sortBy,
    );
  }

  String _previousSearchText = '';
  Timer? _debounce;
  int _searchToken = 0;

  void _debounceSearch(String query) {
    final newQuery = query.trim();

    if (newQuery == _previousSearchText) return;

    _previousSearchText = newQuery;

    if (_debounce?.isActive ?? false) _debounce?.cancel();

    _debounce = Timer(const Duration(milliseconds: 500), () {
      currentPage = 0;
      filteredProducts.clear();

      // Increment the token for each new search
      final currentToken = ++_searchToken;

      getProductsApi(
        categoryIds: selectedCategoriesList.join(','),
        tagIds: selectedTagsList.join(','),
        collectionIds: selectedCollectionsList.join(','),
        searchString: newQuery,
        searchToken: currentToken, // Pass the token to the API call
      );
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    scrollController.dispose();
    searchController.dispose();
    super.dispose();
  }

  void onSearchChanged() {
    setState(() {
      if (searchController.text.isEmpty) {
        filteredProducts = productsResponse?.products ?? [];
      } else {
        filteredProducts = productsResponse?.products
                ?.where((product) => product.title!
                    .toLowerCase()
                    .contains(searchController.text.toLowerCase()))
                .toList() ??
            [];
      }
    });
  }

  Future<void> _addFromGrid(Product product) async {
    final variants = product.variants ?? const <Variant>[];
    final hasOptions = variants.length > 1 ||
        (product.options ?? []).any((option) => (option.values?.length ?? 0) > 1);
    if (hasOptions) {
      if ((product.id ?? '').isEmpty || !mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ProductQuickViewSheet(productId: product.id!),
      );
      return;
    }
    if (variants.isEmpty || (variants.first.id ?? '').isEmpty) return;
    if (!await AppUtils.isLoggedIn()) {
      if (mounted) await showLoginPromptDialog(context, redirectPage: const BottomNavPage());
      return;
    }
    if (!mounted) return;
    final variant = variants.first;
    await CartStore.instance.addVariant(
      context,
      ProvisionalLine(
        variantId: variant.id!,
        quantity: 1,
        productId: product.id,
        productTitle: product.title,
        variantTitle: variant.title,
        thumbnail: product.cardThumbnail,
        unitPrice: variant.calculatedPrice?.calculatedAmount,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: const Color(0xFFF9F9FB),
        floatingActionButton: const FloatingCart(),
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        appBar: CommonHeaderAppBar(
          title: widget.heading.isNotEmpty ? widget.heading : 'Shop',
          onBackTap: () {
            Navigator.of(context).pop();
          },
        ),
        body: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Search bar + Filter icon
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 52,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE5E7EC)),
                      ),
                      child: TextField(
                        controller: searchController,
                        textAlignVertical: TextAlignVertical.center,
                        style: FontUtils.primaryFontStyle(
                            fontSize: 14, color: AppColors.textColor),
                        decoration: InputDecoration(
                          hintText: AppStrings.search_product,
                          hintStyle: UiTypography.searchHint(),
                          border: InputBorder.none,
                          prefixIcon: Icon(Icons.search,
                              color: Colors.grey.shade500, size: 22),
                          suffixIcon: searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear,
                                      color: Colors.grey),
                                  onPressed: () => searchController.clear(),
                                )
                              : null,
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 16),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  GestureDetector(
                    onTap: () async {
                      debugPrint('min price filter ${minPrice}');
                      debugPrint('max Price filter ${maxPrice}');
                      final result = await PageRouteUtils.push(
                        context,
                        FilterPage(
                          parentCategoryId: widget.categoryId,
                          preSelectedCollections: selectedCollectionsList,
                          preSelectedCategories: selectedCategoriesList,
                          preSelectedTags: selectedTagsList,
                          preMinPrice: minPrice,
                          preMaxPrice: maxPrice,
                          preSortBy: sortBy,
                          preSelectedSection: selectedSection,
                        ),
                      );
                      if (result != null && mounted) {
                        final data = result as Map<String, dynamic>;
                        final newCategories = List<String>.from(data['selectedCategories'] ?? []);
                        final newCollections = List<String>.from(data['selectedCollections'] ?? []);
                        final newTags = List<String>.from(data['selectedTags'] ?? []);
                        final newMinPrice = data['minPrice'];
                        final newMaxPrice = data['maxPrice'];
                        final newSortBy = data['sortBy'];
                        final newSection = data['selectedSection'] ?? selectedSection;

                        setState(() {
                          selectedCategoriesList = newCategories;
                          selectedCollectionsList = newCollections;
                          selectedTagsList = newTags;
                          minPrice = newMinPrice;
                          maxPrice = newMaxPrice;
                          sortBy = newSortBy;
                          selectedSection = newSection;
                          currentPage = 0;
                          filteredProducts.clear();
                          isFilterApplied = newCategories.isNotEmpty ||
                              newCollections.isNotEmpty ||
                              newTags.isNotEmpty ||
                              (newMinPrice != null || newMaxPrice != null) ||
                              (newSortBy != null && newSortBy.trim().isNotEmpty);
                        });

                        final categoryIds = newCategories.join(',');
                        final collectionIds = newCollections.join(',');
                        final tagIds = newTags.join(',');

                        getProductsApi(
                          categoryIds: categoryIds,
                          collectionIds: collectionIds,
                          tagIds: tagIds,
                          searchString: searchController.text,
                          minPrice: newMinPrice,
                          maxPrice: newMaxPrice,
                          sortBy: newSortBy,
                        );
                      }
                    },
                    child: Container(
                      height: 52,
                      width: 52,
                      decoration: BoxDecoration(
                        color:
                            isFilterApplied ? AppColors.primary : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isFilterApplied
                              ? AppColors.primary
                              : const Color(0xFFE5E7EC),
                        ),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Icon(Icons.filter_list,
                              color: isFilterApplied
                                  ? Colors.white
                                  : Colors.grey.shade600),
                          // Active-filter indicator dot
                          if (isFilterApplied)
                            Positioned(
                              top: 10,
                              right: 10,
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xFFE5484D),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Title
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2.0),
                child: Text(
                  widget.heading.isNotEmpty
                      ? '${filteredProducts.length} styles'
                      : AppStrings.all_product,
                  style: UiTypography.cardTitle().copyWith(
                    fontSize: 20,
                    height: 1.25,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Main Content Area — MasonryGridView is ALWAYS mounted so its
              // scroll position is preserved across state changes (filter, search,
              // refresh). Skeleton + empty states overlay on top instead of
              // swapping widget types.
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    MasonryGridView.count(
                      controller: scrollController,
                      padding: const EdgeInsets.only(bottom: FloatingCart.clearance),
                      crossAxisCount: 2,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      itemCount:
                          filteredProducts.length + (isPaginating ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == filteredProducts.length && isPaginating) {
                          return const ProductCardSkeleton();
                        }
                        final product = filteredProducts[index];
                        return AppReveal(
                          index: index % 10,
                          child: ProductView(
                            product: product,
                            type: productViewType,
                            onAddToCart: () => _addFromGrid(product),
                            onTapCard: () {
                              PageRouteUtils.pushWithSlide(
                                context,
                                ProductDetailPage(productId: product.id!),
                              );
                            },
                          ),
                        );
                      },
                    ),
                    // Skeleton overlay during initial load
                    if (apiLoading && currentPage == 0)
                      Positioned.fill(
                        child: Container(
                          color: const Color(0xFFF9F9FB),
                          child: const ProductGridSkeleton(),
                        ),
                      ),
                    // Empty-state overlay (only after load completes)
                    if (!apiLoading && filteredProducts.isEmpty)
                      Positioned.fill(
                        child: Container(
                          color: const Color(0xFFF9F9FB),
                          child: NoOrdersWidget(
                            message: AppStrings.no_product,
                            buttonText: AppStrings.explore_categories,
                            iconPath: AppAssets.ic_cart_empty,
                            onButtonTap: () {},
                            showExplore: false,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void getProductsApi({
    String? categoryIds,
    String? collectionIds,
    String? tagIds,
    String? searchString,
    double? minPrice,
    double? maxPrice,
    String? sortBy,
    int? searchToken, // Add this parameter
  }) async {
    if (currentPage == 0) {
      setState(() {
        apiLoading = true;
      });
    } else {
      setState(() {
        isPaginating = true;
      });
    }

    try {
      final ApiService apiService = ApiService();
      final response = await apiService.listProducts(
        context,
        categoryIds ?? '',
        collectionIds ?? '',
        tagIds ?? '',
        minPrice,
        maxPrice,
        sortBy,
        searchString ?? '',
        offset: currentPage * pageSize,
        limit: pageSize,
      );

      // Check if this is the most recent search request
      if (searchToken != null && searchToken != _searchToken) {
        // This is an outdated search result, ignore it
        return;
      }

      setState(() {
        apiLoading = false;
        isPaginating = false;

        if (currentPage == 0) {
          filteredProducts = response.products ?? [];
        } else {
          filteredProducts.addAll(response.products ?? []);
        }

        hasMore = (response.products?.length ?? 0) == pageSize;
      });
    } catch (e) {
      // Only update state if this is the most recent request
      if (searchToken == null || searchToken == _searchToken) {
        if (currentPage > 0) {
          currentPage--;
        }
        setState(() {
          apiLoading = false;
          isPaginating = false;
        });
      }
      print(e);
    }
  }
}
