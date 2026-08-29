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

    test('价税合计优先作为含税总额', () {
      final parser = InvoicePdfParser();
      final text = '''
        增值税电子普通发票
        金额: 100.00
        税额: 6.00
        价税合计: 106.00
        销售方名称：杭州某某餐饮有限公司
      ''';
      final result = parser.parseText(text);
      expect(result?.amount, 106.0);
      expect(result?.tax, 6.0);
      expect(result?.merchantName, '杭州某某餐饮有限公司');
      expect(result?.rate, closeTo(6 / 106, 0.0001));
    });

    test('无价税合计时由金额+税额推导总额', () {
      final parser = InvoicePdfParser();
      final text = '''
        发票代码 12345
        金额: 100.00
        税额: 13.00
      ''';
      final result = parser.parseText(text);
      expect(result?.amount, 113.0);
      expect(result?.tax, 13.0);
    });

    test('价税合计带货币符号和小写括号', () {
      final parser = InvoicePdfParser();
      final text = '''
        发票
        价税合计（小写）¥212.00
        税额: 12.00
      ''';
      final result = parser.parseText(text);
      expect(result?.amount, 212.0);
      expect(result?.tax, 12.0);
    });

    test('仅有税额没有金额时返回 null', () {
      final parser = InvoicePdfParser();
      final result = parser.parseText('发票税额: 13.00');
      expect(result, isNull);
    });
  });
}
