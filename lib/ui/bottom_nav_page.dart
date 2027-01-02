import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:waioz/model/customer_response.dart';
import 'package:waioz/model/view_cart_model.dart';
import 'package:waioz/ui/accounts_page.dart';
import 'package:waioz/ui/cart_page.dart';
import 'package:waioz/ui/category_page.dart';
import 'package:waioz/ui/home_page.dart';
import 'package:waioz/api/minipos_service.dart';
import 'package:waioz/ui/minipos/minipos_interest_dialog.dart';
import 'package:waioz/ui/minipos/minipos_page.dart';
import 'package:waioz/ui/widgets/screen_skeletons.dart';
import 'package:waioz/ui/widgets/common_alert_dialog.dart';
import 'package:waioz/utility/app_assets.dart';
import 'package:waioz/utility/app_colors.dart';
import 'package:waioz/utility/app_strings.dart';
import 'package:waioz/utility/font_utils.dart';

import '../api/api_service.dart';
import '../api/storees_service.dart';
import '../model/home_page_response.dart';
import '../model/register_response.dart';
import '../utility/app_utils.dart';
import '../utility/shared_preferences_util.dart';

class BottomNavPage extends StatefulWidget {
  const BottomNavPage({super.key});

  @override
  _BottomNavPageState createState() => _BottomNavPageState();
}

class _BottomNavPageState extends State<BottomNavPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  int _currentIndex = 0;
  HomePageResponse? homePageResponse;
  bool _isLoading = true;

  late AnimationController _animationController;
  late Animation<Offset> _slideAnimation;

  int? cartItems;
  StreamSubscription<ViewCartModel>? _eventSubscription;
  StreamSubscription<TabSwitchEvent>? _tabSwitchSub;
  bool isLoggedIn = false;
  bool _miniPosEnabled = false;
  Map<String, dynamic>? _miniPosStatus;
  bool _interestPromptChecking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Initialize animation for the bottom navigation bar
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 150),
      vsync: this,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 1), // Start from offscreen (bottom)
      end: Offset.zero, // Slide to its original position
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOut,
    ));

    // Delay animation start by 300ms
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) _animationController.forward();
    });

    AppUtils.isLoggedIn().then((value) {
      if (!mounted) return;
      setState(() {
        isLoggedIn = value;
      });
      initializePages();
      listenToEvents();
      if (value) unawaited(_refreshMiniPosAvailability());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && isLoggedIn) {
      // If Android removed the dialog route while the app was backgrounded,
      // its unanswered request must be allowed to open again.
      if (_interestPromptChecking &&
          ModalRoute.of(context)?.isCurrent == true) {
        _interestPromptChecking = false;
      }
      unawaited(_refreshMiniPosAvailability(forceRefresh: true));
    }
  }

  Future<void> _refreshMiniPosAvailability({bool forceRefresh = false}) async {
    bool enabled = false;
    try {
      final status = await MiniPosService.instance
          .getMiniPosStatus(forceRefresh: forceRefresh);
      enabled = status['enabled'] == true;
      _miniPosStatus = status;
    } catch (_) {
      // Keep the tab hidden when the feature status cannot be confirmed.
    }
    if (!mounted) return;
    setState(() {
      _miniPosEnabled = enabled;
      if (!enabled && _currentIndex == _miniPosPage) _currentIndex = 0;
    });
    _scheduleInterestPrompt();
  }

  void _scheduleInterestPrompt() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_maybeShowInterestPrompt());
    });
  }

  Future<void> _maybeShowInterestPrompt() async {
    final status = _miniPosStatus;
    final customerId = '${status?['customer_id'] ?? ''}'.trim();
    if (_interestPromptChecking ||
        !mounted ||
        !isLoggedIn ||
        _isLoading ||
        _currentIndex != 0 ||
        customerId.isEmpty ||
        status == null) return;

    _interestPromptChecking = true;
    var answeredInDialog = false;
    var dialogOpened = false;
    try {
      if (!mounted ||
          _currentIndex != 0 ||
          !shouldShowMiniPosInterest(
            status: status,
            customerId: customerId,
          )) return;

      final introUrl = '${status['introduction_video_url'] ?? ''}'.trim();
      dialogOpened = true;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => MiniPosInterestDialog(
          onAnswer: (interested) async {
            await MiniPosService.instance
                .post('minipos/interest', {'interested': interested});
            // The server is the source of truth. Keep the current response in
            // memory until the fresh status request completes.
            _miniPosStatus = {
              ...status,
              'interest_response': interested ? 'yes' : 'no',
            };
            answeredInDialog = true;
            MiniPosService.instance.clearMiniPosStatusCache();
          },
          onViewIntro: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => MiniPosVideoPage(url: introUrl),
          )),
        ),
      );
      if (mounted && answeredInDialog) {
        unawaited(_refreshMiniPosAvailability(forceRefresh: true));
      }
    } catch (error) {
      debugPrint('EZY EMI interest prompt could not be shown: $error');
    } finally {
      _interestPromptChecking = false;
      if (mounted &&
          dialogOpened &&
          !answeredInDialog &&
          _currentIndex == 0 &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _scheduleInterestPrompt();
      }
    }
  }

  void listenToEvents() {
    _eventSubscription = eventBus.on<ViewCartModel>().listen((event) {
      if (mounted) {
        setState(() {
          cartItems = event.totalItems;
        });
      }
    });
    _tabSwitchSub = eventBus.on<TabSwitchEvent>().listen((event) {
      if (mounted) {
        setState(() {
          _currentIndex =
              _slotPages.contains(event.tabIndex) ? event.tabIndex : 0;
        });
        if (_currentIndex == 0) _scheduleInterestPrompt();
      }
    });
  }

  Future<void> initializePages() async {
    try {
      await Future.wait([
        getCustomerApi(), // Wait for customer API
      ]);
      setState(() {
        _isLoading = false;
      });
      _scheduleInterestPrompt();
    } catch (e) {
      print("Error initializing pages: $e");
      setState(() {
        _isLoading = false;
      });
      _scheduleInterestPrompt();
    }
  }

  // Page indices stay stable (TabSwitchEvent uses them; 4 = account).
  // MiniPOS occupies the middle slot without changing existing page indices.
  List<int> get _slotPages => isLoggedIn
      ? (_miniPosEnabled ? [0, 1, 3, 2, 4] : [0, 1, 2, 4])
      : [0, 1, 2];

  /// MiniPOS home stays inside the shell with the bottom navigation visible.
  static const int _miniPosPage = 3;

  int get _currentSlot {
    final slot = _slotPages.indexOf(_currentIndex);
    return slot < 0 ? 0 : slot;
  }

  Widget _getPage() {
    switch (_currentIndex) {
      case 0:
        return const HomePage(); // Create a new instance
      case 1:
        return const CategoryPage(isFromBottomNav: true);
      case 2:
        return const CartPage(isFromBottomNav: true);
      case _miniPosPage:
        return isLoggedIn && _miniPosEnabled
            ? MiniPosPage(
                initialStatus: _miniPosStatus,
                onBack: () {
                  setState(() => _currentIndex = 0);
                  _scheduleInterestPrompt();
                },
              )
            : const HomePage();
      case 4:
        return isLoggedIn ? SettingsPage() : const HomePage();
      default:
        return const HomePage();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _animationController.dispose();
    _eventSubscription
        ?.cancel(); // Cancel the subscription to prevent memory leaks
    _tabSwitchSub?.cancel(); // Cancel the subscription to prevent memory leaks
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
        canPop: false, // Disable default back behavior
        onPopInvokedWithResult: (bool didPop, dynamic result) async {
          if (didPop) return;

          // If not on the first tab, go back to the previous tab
          if (_currentIndex > 0) {
            final pages = _slotPages;
            final position = pages.indexOf(_currentIndex);
            setState(() {
              // Move to the previous visible tab
              _currentIndex = position > 0 ? pages[position - 1] : 0;
            });
            if (_currentIndex == 0) _scheduleInterestPrompt();
            return; // Don't proceed to exit dialog
          }

          final shouldExit = await showDialog(
            context: context,
            builder: (context) => CommonAlertDialog(
                title: AppStrings.exitApp,
                content: AppStrings.exitDescription,
                contentOk: AppStrings.yes,
                contentCancel: AppStrings.no,
                onTapOk: () => Navigator.of(context).pop(true)),
          );
          if (shouldExit == true) {
            if (mounted) {
              SystemNavigator.pop(); // Close the app
            }
          }
        },
        child: Scaffold(
          backgroundColor: const Color(0xFFF9F9FB),
          body: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: _isLoading
                ? const ShellSkeleton()
                : KeyedSubtree(
                    key: ValueKey(_currentIndex),
                    child: _getPage(),
                  ),
          ),
          bottomNavigationBar: ColoredBox(
              color: Colors.white,
              child: SafeArea(
                  top: false,
                  child: SlideTransition(
                    position: _slideAnimation,
                    child: Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border(
                          top: BorderSide(
                              color: Colors.black.withValues(alpha: 0.06)),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 18,
                            offset: const Offset(0, -6),
                          ),
                        ],
                      ),
                      child: BottomNavigationBar(
                        currentIndex: _currentSlot,
                        onTap: (slot) {
                          setState(() {
                            _currentIndex =
                                _slotPages[slot]; // Update selected tab
                          });
                          if (_currentIndex == 0) _scheduleInterestPrompt();
                        },
                        items: [
                          const BottomNavigationBarItem(
                            icon: SizedBox(
                              height: 27,
                              child: Center(
                                  child: ImageIcon(
                                      AssetImage(AppAssets.ic_menu_shop))),
                            ),
                            label: AppStrings.shop,
                          ),
                          const BottomNavigationBarItem(
                            icon: SizedBox(
                              height: 27,
                              child: Center(
                                  child: ImageIcon(AssetImage(
                                      AppAssets.ic_menu_categories))),
                            ),
                            label: AppStrings.categories,
                          ),
                          if (isLoggedIn && _miniPosEnabled)
                            const BottomNavigationBarItem(
                              icon: _MiniPosNavIcon(),
                              activeIcon: _MiniPosNavIcon(),
                              label: 'EZY POS',
                            ),
                          BottomNavigationBarItem(
                            icon: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 3, right: 4),
                                  child: ImageIcon(
                                      AssetImage(AppAssets.ic_menu_cart)),
                                ),
                                if ((cartItems ?? 0) > 0)
                                  Positioned(
                                    right: 0,
                                    top: 0,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE5484D),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                            color: Colors.white, width: 1.5),
                                      ),
                                      constraints: const BoxConstraints(
                                        minWidth: 18,
                                        minHeight: 18,
                                      ),
                                      child: Text(
                                        cartItems! > 99
                                            ? '99+'
                                            : cartItems!.toString(),
                                        style: FontUtils.primaryFontStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            label: AppStrings.cart,
                          ),
                          if (isLoggedIn)
                            const BottomNavigationBarItem(
                              icon: SizedBox(
                                height: 27,
                                child: Center(
                                    child: ImageIcon(
                                        AssetImage(AppAssets.ic_menu_account))),
                              ),
                              label: AppStrings.account,
                            ),
                        ],
                        selectedItemColor: AppColors.primary,
                        unselectedItemColor: AppColors.tabInActivecolor,
                        showUnselectedLabels: true,
                        backgroundColor: Colors.white,
                        type: BottomNavigationBarType.fixed,
                        elevation: 0,
                        selectedFontSize: 12,
                        unselectedFontSize: 12,
                        selectedLabelStyle: FontUtils.primaryFontStyle(
                          fontWeight: FontWeight.w600,
                        ),
                        unselectedLabelStyle: FontUtils.primaryFontStyle(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ))),
        ));
  }

  Future<void> getCustomerApi() async {
    try {
      if (!isLoggedIn) {
        debugPrint('calling here');
        return;
      }

      Customer? customer = await getCustomerResponse();
      if (customer == null) {
        final ApiService apiService = ApiService();
        CustomerResponse customerResponse =
            await apiService.getCustomer(context);
        final fetchedCustomer = customerResponse.customer;
        if (fetchedCustomer != null) {
          await SharedPreferencesUtil()
              .saveMap('customer', fetchedCustomer.toJson());
          unawaited(
            StoreesService.instance.identify(
              fetchedCustomer.id ?? '',
              email: fetchedCustomer.email,
              phone: fetchedCustomer.phone,
              name:
                  '${fetchedCustomer.firstName ?? ''} ${fetchedCustomer.lastName ?? ''}'
                      .trim(),
            ),
          );
        }
        return;
      }

      unawaited(
        StoreesService.instance.identify(
          customer.id ?? '',
          email: customer.email,
          phone: customer.phone,
          name: '${customer.firstName ?? ''} ${customer.lastName ?? ''}'.trim(),
        ),
      );
    } catch (e) {
      print("Error fetching customer: $e");
    }
  }

  Future<Customer?> getCustomerResponse() async {
    dynamic userData = await SharedPreferencesUtil().getMap('customer');
    if (userData != null) {
      return Customer.fromJson(userData);
    }
    return null;
  }

  Future<void> getHomePageApi() async {
    try {
      final ApiService apiService = ApiService();
      homePageResponse = await apiService.getHomePage(context);
      await SharedPreferencesUtil()
          .saveString('region_id', homePageResponse!.global!.regionId!);
      await SharedPreferencesUtil()
          .saveString('cart_id', homePageResponse!.global!.cartId!);
      await SharedPreferencesUtil().saveString(
          'currency_symbol', homePageResponse!.global!.currencySymbol!);
      await SharedPreferencesUtil()
          .saveMap('global', homePageResponse!.global!.toJson());
    } catch (e) {
      print("Error fetching home page: $e");
    }
  }
}

class _MiniPosNavIcon extends StatelessWidget {
  const _MiniPosNavIcon();

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 56,
        height: 27,
        child: OverflowBox(
          minWidth: 48,
          maxWidth: 48,
          minHeight: 48,
          maxHeight: 48,
          child: Transform.translate(
            offset: const Offset(0, -10),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.24),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Center(
                child: Icon(Icons.point_of_sale, color: Colors.white, size: 25),
              ),
            ),
          ),
        ),
      );
}
