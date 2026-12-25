import 'package:flutter/material.dart';
import 'package:waioz/utility/app_colors.dart';
import 'package:waioz/utility/currency_util.dart';
import 'package:waioz/utility/font_utils.dart';

/// "Buy once / Subscribe and save" on the product page (backend extension
/// `subscriptions`). The subscription price shown is an estimate from the
/// variant's price; the cart line gets its real price from the server.
class SubscribeChoice extends StatelessWidget {
  const SubscribeChoice({
    super.key,
    required this.offer,
    required this.subscribe,
    required this.frequencyKey,
    required this.onModeChanged,
    required this.onFrequencyChanged,
    this.price,
  });

  /// `/store/subscription-offer` → `offer`.
  final Map<String, dynamic> offer;
  final bool subscribe;
  final String frequencyKey;
  final ValueChanged<bool> onModeChanged;
  final ValueChanged<String> onFrequencyChanged;

  /// Variant price before any subscription discount.
  final num? price;

  static String keyOf(Map<String, dynamic> f) => '${f['interval']}:${f['interval_count']}';

  static List<Map<String, dynamic>> frequenciesOf(Map<String, dynamic>? offer) =>
      ((offer?['frequencies'] as List?) ?? const [])
          .whereType<Map>()
          .map((f) => Map<String, dynamic>.from(f))
          .toList();

  /// The chosen frequency as the cart wants it, or null for "Buy once".
  static Map<String, dynamic>? selection(Map<String, dynamic>? offer, bool subscribe, String key) {
    if (offer == null || !subscribe) return null;
    final list = frequenciesOf(offer);
    final f = list.firstWhere((x) => keyOf(x) == key, orElse: () => list.isEmpty ? {} : list.first);
    if (f.isEmpty) return null;
    return {
      'interval': f['interval'],
      'interval_count': f['interval_count'],
      'label': f['label'],
      'discount_percent': offer['discount_percent'],
    };
  }

  String _money(num value) => CurrencyUtil.appendCurrency(value.toStringAsFixed(2));

  @override
  Widget build(BuildContext context) {
    final discount = (offer['discount_percent'] as num?) ?? 0;
    final subscribed = price == null ? null : (price! * (100 - discount)).round() / 100;
    final frequencies = frequenciesOf(offer);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Option(
          selected: !subscribe,
          title: 'Buy once',
          price: price == null ? null : _money(price!),
          onTap: () => onModeChanged(false),
        ),
        const SizedBox(height: 8),
        _Option(
          selected: subscribe,
          title: discount > 0 ? 'Subscribe and save ${_trim(discount)}%' : 'Subscribe',
          price: subscribed == null ? null : _money(subscribed),
          onTap: () => onModeChanged(true),
          child: !subscribe
              ? null
              : Padding(
                  padding: const EdgeInsets.only(left: 32, top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Deliver',
                          style: FontUtils.secondaryFontStyle(fontSize: 13, color: AppColors.textColor50)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final f in frequencies)
                            _Chip(
                              label: (f['label']?.toString() ?? '').replaceFirst(RegExp(r'^Every '), 'every '),
                              selected: keyOf(f) == frequencyKey,
                              onTap: () => onFrequencyChanged(keyOf(f)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Each delivery is a new order at the subscription price. Pause, skip or cancel from your account.',
                        style: FontUtils.secondaryFontStyle(fontSize: 12.5, color: AppColors.textColor50),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  static String _trim(num n) => n % 1 == 0 ? n.toInt().toString() : n.toString();
}

class _Option extends StatelessWidget {
  const _Option({required this.selected, required this.title, required this.onTap, this.price, this.child});

  final bool selected;
  final String title;
  final String? price;
  final VoidCallback onTap;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.primary : const Color(0xFFE3E3E3),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                    size: 20,
                    color: selected ? AppColors.primary : const Color(0xFFB5B5B5),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(title,
                        style: FontUtils.secondaryFontStyle(
                            fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.textColor)),
                  ),
                  if (price != null)
                    Text(price!,
                        style: FontUtils.secondaryFontStyle(
                            fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.textColor)),
                ],
              ),
              if (child != null) child!,
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.primary : const Color(0xFFE3E3E3),
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Text(label,
            style: FontUtils.secondaryFontStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                color: AppColors.textColor)),
      ),
    );
  }
}

/// Cart line note for a subscribe-and-save line, or '' for a one-time line.
String subscriptionLineNote(Map<String, dynamic>? sub) {
  if (sub == null) return '';
  final count = (sub['interval_count'] as num?)?.toInt() ?? 1;
  final interval = '${sub['interval'] ?? ''}';
  final label = (sub['label'] as String?)?.trim();
  final every = (label != null && label.isNotEmpty)
      ? label[0].toLowerCase() + label.substring(1)
      : (count == 1 ? 'every $interval' : 'every $count ${interval}s');
  final discount = (sub['discount_percent'] as num?) ?? 0;
  return discount > 0
      ? 'Subscribed, $every, ${discount % 1 == 0 ? discount.toInt() : discount}% off'
      : 'Subscribed, $every';
}
