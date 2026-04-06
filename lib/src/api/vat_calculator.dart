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

  /// Optional URI to the legal policy.
  final String? legalUri;

  VATResult({
    required this.totalAmount,
    required this.rate,
    required this.vatAmount,
    required this.netAmount,
    this.legalUri,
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
    String? legalUri,
  }) {
    if (totalAmount == 0) {
      return VATResult(
        totalAmount: 0,
        rate: rate,
        vatAmount: 0,
        netAmount: 0,
        legalUri: legalUri,
      );
    }

    // Formula: Net = Total / (1 + Rate)
    final netAmount = totalAmount / (1 + rate);
    final vatAmount = totalAmount - netAmount;

    return VATResult(
      totalAmount: totalAmount,
      rate: rate,
      vatAmount: _roundToTwoDecimals(vatAmount),
      netAmount: _roundToTwoDecimals(netAmount),
      legalUri: legalUri,
    );
  }

  static double _roundToTwoDecimals(double value) {
    return (value * 100).roundToDouble() / 100;
  }
}
