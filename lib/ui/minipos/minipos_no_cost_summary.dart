/// Display-only reconciliation of the server's No Cost EMI quote. The EMI
/// benefit is already deducted from the financed amount, so effective cost
/// must not subtract it from the repayment total a second time.
class MiniPosNoCostSummary {
  const MiniPosNoCostSummary({
    required this.tenureMonths,
    required this.saleAmountPaise,
    required this.loanAmountPaise,
    required this.monthlyEmiPaise,
    required this.interestPaise,
    required this.totalRepaymentPaise,
    required this.emiBenefitPaise,
    required this.effectiveCostPaise,
  });

  final int tenureMonths;
  final int saleAmountPaise;
  final int loanAmountPaise;
  final int monthlyEmiPaise;
  final int interestPaise;
  final int totalRepaymentPaise;
  final int emiBenefitPaise;
  final int effectiveCostPaise;

  static MiniPosNoCostSummary? fromOffer(
    Map<String, dynamic> offer, {
    required bool automaticCashbackEnabled,
  }) {
    if ('${offer['plan_type'] ?? ''}'.toUpperCase() != 'NO_COST') return null;

    int number(String key) => int.tryParse('${offer[key] ?? ''}') ?? 0;
    final months = number('tenure_months');
    final loanAmount = number('card_amount_paise');
    final monthly = number('monthly_emi_paise');
    if (months <= 0 || loanAmount <= 0 || monthly <= 0) return null;

    final quotedTotal = number('estimated_total_repayment_paise');
    final totalRepayment = quotedTotal > 0 ? quotedTotal : monthly * months;
    final interest =
        totalRepayment > loanAmount ? totalRepayment - loanAmount : 0;
    final quotedBenefit = number('cashback_paise');
    final benefit =
        automaticCashbackEnabled && quotedBenefit > 0 ? quotedBenefit : 0;
    final quotedDirectPayment = number('direct_payment_paise');
    final directPayment = quotedDirectPayment > 0 ? quotedDirectPayment : 0;

    return MiniPosNoCostSummary(
      tenureMonths: months,
      saleAmountPaise: loanAmount + directPayment + benefit,
      loanAmountPaise: loanAmount,
      monthlyEmiPaise: monthly,
      interestPaise: interest,
      totalRepaymentPaise: totalRepayment,
      emiBenefitPaise: benefit,
      effectiveCostPaise: totalRepayment + directPayment,
    );
  }
}
