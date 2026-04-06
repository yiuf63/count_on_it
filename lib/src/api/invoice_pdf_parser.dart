class InvoicePdfParser {
  InvoiceParseResult? parseText(String text) {
    if (!_isInvoice(text)) return null;

    final amount = _extractAmount(text);
    final tax = _extractTax(text);
    final rate = _extractRate(text, amount, tax);
    final merchant = _extractMerchant(text);

    if (amount == null) return null;

    return InvoiceParseResult(
      amount: amount,
      tax: tax ?? 0,
      rate: rate,
      merchantName: merchant,
      rawText: text,
    );
  }

  bool _isInvoice(String text) {
    final keywords = ['发票', '增值税', '税额', '价税合计'];
    return keywords.any((k) => text.contains(k));
  }

  double? _extractAmount(String text) {
    final regex = RegExp(r'金额[：:\s]+([\d]+\.?[\d]*)');
    final match = regex.firstMatch(text);
    if (match == null) return null;
    return double.tryParse(match.group(1)!);
  }

  double? _extractTax(String text) {
    final regex = RegExp(r'税额[：:\s]+([\d]+\.?[\d]*)');
    final match = regex.firstMatch(text);
    if (match == null) return null;
    return double.tryParse(match.group(1)!);
  }

  double? _extractRate(String text, double? amount, double? tax) {
    if (amount == null || tax == null || amount == 0) return null;
    return tax / (amount - tax);
  }

  String? _extractMerchant(String text) {
    final regex = RegExp(r'销售方名称[：:\s]+(.+)');
    final match = regex.firstMatch(text);
    return match?.group(1)?.trim();
  }
}

class InvoiceParseResult {
  final double amount;
  final double tax;
  final double? rate;
  final String? merchantName;
  final String rawText;

  InvoiceParseResult({
    required this.amount,
    required this.tax,
    this.rate,
    this.merchantName,
    required this.rawText,
  });
}
