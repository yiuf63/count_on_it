import 'indirect_tax_models.dart';
import 'tax_calculation_engine.dart';

/// 增值税发票二维码解析器
///
/// 中国增值税发票二维码格式标准：
/// 01,发票代码，发票号码，金额 (不含税),税额，开票日期，校验码后 6 位
class InvoiceParser {
  final TaxCalculationEngine _calcEngine;

  InvoiceParser({TaxCalculationEngine? calcEngine})
      : _calcEngine = calcEngine ?? TaxCalculationEngine();

  /// 解析发票二维码内容
  InvoiceData? parse(String qrContent) {
    try {
      final parts = qrContent.split(',');

      if (parts.length < 7) {
        return null;
      }

      if (parts[0] != '01') {
        return null;
      }

      final invoiceCode = parts[1];
      final invoiceNumber = parts[2];
      final amount = double.tryParse(parts[3]) ?? 0.0;
      final tax = double.tryParse(parts[4]) ?? 0.0;
      final date = parts[5];
      final checksum = parts[6];

      return InvoiceData(
        invoiceCode: invoiceCode,
        invoiceNumber: invoiceNumber,
        amountExcludingTax: amount,
        taxAmount: tax,
        date: date,
        checksum: checksum,
        rawContent: qrContent,
      );
    } catch (e) {
      return null;
    }
  }

  /// 从发票数据创建计算结果（委托给 TaxCalculationEngine）
  IndirectTaxResult createResultFromInvoice({
    required InvoiceData invoice,
    required ConsumptionInput input,
  }) {
    return _calcEngine.calculateFromInvoice(
      input: input,
      taxAmount: invoice.taxAmount,
      amountExcludingTax: invoice.amountExcludingTax,
    );
  }
}

/// 发票数据
class InvoiceData {
  final String invoiceCode;
  final String invoiceNumber;
  final double amountExcludingTax;
  final double taxAmount;
  final String date;
  final String checksum;
  final String? rawContent;

  InvoiceData({
    required this.invoiceCode,
    required this.invoiceNumber,
    required this.amountExcludingTax,
    required this.taxAmount,
    required this.date,
    required this.checksum,
    this.rawContent,
  });

  double get totalAmount => amountExcludingTax + taxAmount;

  Map<String, dynamic> toJson() => {
        'invoice_code': invoiceCode,
        'invoice_number': invoiceNumber,
        'amount_excluding_tax': amountExcludingTax,
        'tax_amount': taxAmount,
        'date': date,
        'checksum': checksum,
        'raw_content': rawContent,
      };

  factory InvoiceData.fromJson(Map<String, dynamic> json) => InvoiceData(
        invoiceCode: json['invoice_code'] as String,
        invoiceNumber: json['invoice_number'] as String,
        amountExcludingTax: (json['amount_excluding_tax'] as num).toDouble(),
        taxAmount: (json['tax_amount'] as num).toDouble(),
        date: json['date'] as String,
        checksum: json['checksum'] as String,
        rawContent: json['raw_content'] as String?,
      );
}
