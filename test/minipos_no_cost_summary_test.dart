import 'package:flutter_test/flutter_test.dart';
import 'package:waioz/ui/minipos/minipos_no_cost_summary.dart';

void main() {
  test('shows quoted interest and upfront benefit without subtracting twice',
      () {
    final summary = MiniPosNoCostSummary.fromOffer({
      'plan_type': 'NO_COST',
      'tenure_months': 3,
      'card_amount_paise': 2400000,
      'monthly_emi_paise': 833333,
      'estimated_total_repayment_paise': 2499999,
      'cashback_paise': 100000,
    }, automaticCashbackEnabled: true)!;

    expect(summary.saleAmountPaise, 2500000);
    expect(summary.loanAmountPaise, 2400000);
    expect(summary.interestPaise, 99999);
    expect(summary.emiBenefitPaise, 100000);
    expect(summary.totalRepaymentPaise, 2499999);
    expect(summary.effectiveCostPaise, 2499999);
  });

  test('includes direct payment once in effective cost', () {
    final summary = MiniPosNoCostSummary.fromOffer({
      'plan_type': 'NO_COST',
      'tenure_months': 3,
      'card_amount_paise': 1600000,
      'monthly_emi_paise': 560000,
      'cashback_paise': 100000,
      'direct_payment_paise': 800000,
    }, automaticCashbackEnabled: true)!;

    expect(summary.saleAmountPaise, 2500000);
    expect(summary.interestPaise, 80000);
    expect(summary.emiBenefitPaise, 100000);
    expect(summary.effectiveCostPaise, 2480000);
  });

  test('does not present disabled benefit or other EMI types as no cost', () {
    final offer = {
      'plan_type': 'NO_COST',
      'tenure_months': 3,
      'card_amount_paise': 2400000,
      'monthly_emi_paise': 833333,
      'cashback_paise': 100000,
    };
    expect(
      MiniPosNoCostSummary.fromOffer(
        offer,
        automaticCashbackEnabled: false,
      )?.emiBenefitPaise,
      0,
    );
    expect(
      MiniPosNoCostSummary.fromOffer(
        {...offer, 'plan_type': 'LOW_COST'},
        automaticCashbackEnabled: true,
      ),
      isNull,
    );
  });
}
