import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/invoice_pdf_parser.dart';

void main() {
  group('InvoicePdfParser', () {
    test('extracts amount and tax from standard invoice text', () {
      final parser = InvoicePdfParser();
      final text = '''
        购买方名称: XXX公司
        金额: 113.00
        税额: 13.00
        价税合计: 113.00
      ''';
      final result = parser.parseText(text);
      expect(result?.amount, 113.0);
      expect(result?.tax, 13.0);
    });

    test('returns null for non-invoice text', () {
      final parser = InvoicePdfParser();
      final result = parser.parseText('这是一个普通的文本');
      expect(result, isNull);
    });
  });
}
