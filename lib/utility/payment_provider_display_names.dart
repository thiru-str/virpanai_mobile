import 'package:waioz/model/home_page_response.dart';

List<PaymentProvider> applyPaymentProviderDisplayNames(
  List<PaymentProvider> providers,
  Map<String, String> displayNames,
) {
  return providers.map((provider) {
    final configuredName = displayNames[provider.id]?.trim();

    return PaymentProvider(
      id: provider.id,
      isEnabled: provider.isEnabled,
      name: configuredName?.isNotEmpty == true ? configuredName : provider.name,
      apiKey: provider.apiKey,
    );
  }).toList();
}
