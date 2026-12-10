import 'package:flutter/material.dart';
import 'package:waioz/utility/image_fallback_widget.dart';
import 'package:waioz/utility/store_image.dart';
import 'package:waioz/utility/ui_typography.dart';

/// A photograph-led category cover. The label stays readable over every image.
class CategoryCard extends StatelessWidget {
  final String imagePath;
  final String title;
  final VoidCallback onTap;

  const CategoryCard({
    super.key,
    required this.imagePath,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: title,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.all(6),
          height: 194,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              imagePath.isNotEmpty
                  ? StoreImage(
                      imageUrl: imagePath,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => const ColoredBox(color: Color(0xFFF6EFF1)),
                      errorWidget: (_, __, ___) => const ImageFallbackWidget(),
                    )
                  : const ImageFallbackWidget(),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.center,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xB8000000)],
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiTypography.cardTitle(color: Colors.white)
                      .copyWith(fontSize: 17, height: 1.1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
