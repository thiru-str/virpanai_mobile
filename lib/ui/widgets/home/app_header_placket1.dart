import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../utility/app_assets.dart';
import '../../../utility/app_config.dart';
import '../../../utility/font_utils.dart';
import 'placket/placket_shared.dart';

/// header-22: the PLACKET bar (Zest & Zip). White, the wordmark on the left,
/// search and bag as Phosphor light icons on the right, a hairline under it.
/// The wordmark is the merchant branch's images/app_logo_wide.png, else the app name.
class AppHeaderPlacket1 extends StatelessWidget implements PreferredSizeWidget {
  final int cartCount;
  final VoidCallback? onCartClick;
  final VoidCallback? onSearchClick;
  final VoidCallback? onProfileTap;
  const AppHeaderPlacket1({
    super.key,
    this.cartCount = 0,
    this.onCartClick,
    this.onSearchClick,
    this.onProfileTap,
  });

  static const double height = 60;
  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) => AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: height,
        titleSpacing: 0,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        shape: const Border(bottom: BorderSide(color: placketLine)),
        title: Padding(
          padding: const EdgeInsets.only(left: 18, right: 6),
          child: Row(children: [
            Semantics(
              label: AppConfig.appName,
              image: true,
              child: Image.asset(
                AppAssets.app_logo_wide,
                height: 22,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => Text(AppConfig.appName, style: placketDisplay(19)),
              ),
            ),
            const Spacer(),
            _Icon(name: 'search', label: 'Search', onTap: onSearchClick),
            Stack(clipBehavior: Clip.none, children: [
              _Icon(name: 'bag', label: 'Bag', onTap: onCartClick),
              if (cartCount > 0)
                Positioned(
                  right: 6,
                  top: 6,
                  child: IgnorePointer(
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 17),
                      height: 17,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(color: placketInk, borderRadius: BorderRadius.circular(9)),
                      alignment: Alignment.center,
                      child: Text('$cartCount',
                          style: FontUtils.secondaryFontStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      );
}

class _Icon extends StatelessWidget {
  final String name;
  final String label;
  final VoidCallback? onTap;
  const _Icon({required this.name, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) => IconButton(
        onPressed: onTap,
        tooltip: label,
        icon: PlacketIcon(name, size: 25),
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      );
}
