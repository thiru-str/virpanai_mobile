import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/model/home_page_response.dart';
import 'package:waioz/utility/payment_provider_display_names.dart';

void main() {
  test('applies configured names and keeps existing fallbacks', () {
    final providers = [
      PaymentProvider(id: 'pp_system_default', name: 'Cash on Delivery'),
      PaymentProvider(id: 'pp_icici_icici', name: 'ICICI Bank'),
      PaymentProvider(id: 'pp_wallet_wallet', name: 'Wallet'),
    ];

    final result = applyPaymentProviderDisplayNames(providers, {
      'pp_system_default': 'COD',
      'pp_icici_icici': 'Online Payment',
    });

    expect(result.map((provider) => provider.name), [
      'COD',
      'Online Payment',
      'Wallet',
    ]);
  });

  test('ignores blank configured names', () {
    final providers = [
      PaymentProvider(id: 'pp_system_default', name: 'Cash on Delivery'),
    ];

    final result = applyPaymentProviderDisplayNames(
      providers,
      {'pp_system_default': '   '},
    );

    expect(result.single.name, 'Cash on Delivery');
  });
}
