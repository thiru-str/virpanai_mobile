import 'package:flutter/material.dart';
import 'package:waioz/utility/app_colors.dart';
import 'package:waioz/utility/ui_typography.dart';

/// Under a cart line that belongs to a set bundle or a built box (cart line
/// `metadata.bundle`). The bundle's first line carries the set count and
/// Remove; the others say how many are in it. Single lines of a bundle can't
/// change on their own, so the card hides its own stepper.
class BundleLineNote extends StatelessWidget {
  const BundleLineNote({
    super.key,
    required this.bundle,
    required this.isFirst,
    required this.quantity,
    required this.onCount,
    required this.onRemove,
  });

  final Map<String, dynamic> bundle;
  final bool isFirst;
  final int quantity;
  final ValueChanged<int> onCount;
  final VoidCallback onRemove;

  static String keyOf(Map<String, dynamic>? bundle) => bundle?['key']?.toString() ?? '';

  @override
  Widget build(BuildContext context) {
    final isBox = bundle['kind'] == 'build';
    final title = bundle['title']?.toString() ?? 'bundle';
    final count = (bundle['count'] as num?)?.toInt() ?? 1;
    final label = isBox
        ? 'In your $title'
        : count > 1
            ? 'Part of $title, $count sets'
            : 'Part of $title';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Row(
          children: [
            Icon(isBox ? Icons.inventory_2_outlined : Icons.redeem_outlined, size: 14, color: AppColors.primary),
            const SizedBox(width: 4),
            Flexible(
              child: Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiTypography.cardSubtitle(color: AppColors.primary)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (!isFirst)
          Text('Qty $quantity', style: UiTypography.cardMeta(color: AppColors.textColor50))
        else
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!isBox)
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE5E7EC)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _StepButton(icon: Icons.remove_rounded, label: 'One set fewer', onTap: () => onCount(count - 1)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Text(count == 1 ? '1 set' : '$count sets',
                            style: UiTypography.cardAction(color: AppColors.textColor)),
                      ),
                      _StepButton(
                          icon: Icons.add_rounded,
                          label: 'One set more',
                          onTap: count >= 20 ? null : () => onCount(count + 1)),
                    ],
                  ),
                ),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                  child: Text(isBox ? 'Remove box' : 'Remove bundle',
                      style: UiTypography.cardMeta(color: const Color(0xFFE5484D))
                          .copyWith(fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          width: 36,
          height: 34,
          child: Icon(icon, size: 18, color: onTap == null ? AppColors.textColor50 : AppColors.primary),
        ),
      ),
    );
  }
}
