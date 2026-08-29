/// 电子发票文本解析器
///
/// 从电子发票的文本内容中提取金额、税额、税率和销售方名称。
/// 支持常见版式："金额: 113.00"、"价税合计 ¥113.00"、
/// "销售方名称：XX公司" 等。
class InvoicePdfParser {
  InvoiceParseResult? parseText(String text) {
    if (!_isInvoice(text)) return null;

    final netAmount = _extractNetAmount(text);
    final tax = _extractTax(text);
    final total = _extractTotal(text);

    // 优先使用"价税合计"作为含税总额；否则用不含税金额+税额
    double? totalAmount;
    if (total != null) {
      totalAmount = total;
    } else if (netAmount != null) {
      totalAmount = tax != null ? netAmount + tax : null;
    }
    if (totalAmount == null) return null;

    final resolvedTax = tax ?? 0;
    final rate =
        totalAmount > 0 && resolvedTax > 0 ? resolvedTax / totalAmount : null;

    return InvoiceParseResult(
      amount: totalAmount,
      tax: resolvedTax,
      rate: rate,
      merchantName: _extractMerchant(text),
      rawText: text,
    );
  }

  bool _isInvoice(String text) {
    const keywords = ['发票', '增值税', '税额', '价税合计'];
    return keywords.any((k) => text.contains(k));
  }

  /// 不含税金额（"金额"或"合计"字段）
  double? _extractNetAmount(String text) {
    final regex = RegExp(r'(?<!价税)金额[：:\s¥￥]*([\d]+\.?[\d]*)');
    final match = regex.firstMatch(text);
    if (match != null) return double.tryParse(match.group(1)!);
    return null;
  }

  /// 税额
  double? _extractTax(String text) {
    final regex = RegExp(r'税额[：:\s¥￥]*([\d]+\.?[\d]*)');
    final match = regex.firstMatch(text);
    if (match != null) return double.tryParse(match.group(1)!);
    return null;
  }

  /// 价税合计（含税总额）
  double? _extractTotal(String text) {
    final regex = RegExp(r'价税合计[（(]小写[)）]?[：:\s¥￥]*([\d]+\.?[\d]*)');
    final match = regex.firstMatch(text);
    if (match != null) return double.tryParse(match.group(1)!);
    final simple = RegExp(r'价税合计[：:\s¥￥]*([\d]+\.?[\d]*)');
    final m2 = simple.firstMatch(text);
    if (m2 != null) return double.tryParse(m2.group(1)!);
    return null;
  }

  /// 销售方名称
  String? _extractMerchant(String text) {
    final regex = RegExp(r'销售方名称[：:\s]*(.+?)[\n\r，,]');
    final match = regex.firstMatch(text);
    if (match != null) return match.group(1)?.trim();
    final simple = RegExp(r'销售方名称[：:\s]*(.+)');
    final m2 = simple.firstMatch(text);
    return m2?.group(1)?.trim();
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
