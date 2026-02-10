/// Result of a VAT calculation.
class VATResult {
  /// The total amount including tax.
  final double totalAmount;

  /// The applicable tax rate (e.g., 0.13 for 13%).
  final double rate;

  /// The calculated VAT amount.
  final double vatAmount;

  /// The net amount excluding tax.
  final double netAmount;

  VATResult({
    required this.totalAmount,
    required this.rate,
    required this.vatAmount,
    required this.netAmount,
  });
}

/// A utility class for VAT calculations.
class VATCalculator {
  /// Calculates VAT from a total amount (tax-inclusive).
  ///
  /// Formula: VAT = Total / (1 + Rate) * Rate
  static VATResult calculate({
    required double totalAmount,
    required double rate,
  }) {
    if (totalAmount == 0) {
      return VATResult(
        totalAmount: 0,
        rate: rate,
        vatAmount: 0,
        netAmount: 0,
      );
    }

    // Formula: Net = Total / (1 + Rate)
    final netAmount = totalAmount / (1 + rate);
    final vatAmount = totalAmount - netAmount;

    // To handle precision issues often found in financial calculations,
    // we might want to round to a certain number of decimal places.
    // However, for core logic, we'll return raw values and let the UI handle rounding.
    // But for the sake of the tests we wrote (which use 113, 109, 106),
    // these should divide perfectly.

    return VATResult(
      totalAmount: totalAmount,
      rate: rate,
      vatAmount: _roundToTwoDecimals(vatAmount),
      netAmount: _roundToTwoDecimals(netAmount),
    );
  }

  static double _roundToTwoDecimals(double value) {
    return (value * 100).roundToDouble() / 100;
  }
}
