import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/ocr_parser.dart';

void main() {
  group('OCRParser Tests', () {
    final parser = OCRParser();

    test('Extracts amount and merchant name from simple Chinese receipt', () {
      const text = '''
      我的好超市
      日期: 2026-02-10
      合计: 128.50
      现金: 200.00
      ''';
      final result = parser.parse(text);
      expect(result.totalAmount, 128.50);
      expect(result.merchantName, '我的好超市');
    });

    test('Extracts amount with "金额" keyword', () {
      const text = '''
      消费金额: ￥56.00
      支付方式: 微信
      ''';
      expect(parser.parseTotalAmount(text), 56.00);
    });

    test('Extracts amount from English receipt', () {
      const text = '''
      RETAIL STORE
      TOTAL: 45.99
      CASH: 50.00
      ''';
      final result = parser.parse(text);
      expect(result.totalAmount, 45.99);
      expect(result.merchantName, 'RETAIL STORE');
    });

    test('Handles multiple numbers and picks the most likely total', () {
      const text = '''
      某某饭店
      单价: 10.00
      数量: 2
      合计金额: 20.00
      实付: 20.00
      ''';
      final result = parser.parse(text);
      expect(result.totalAmount, 20.00);
      expect(result.merchantName, '某某饭店');
    });

    test('Returns 0.0 if no amount found', () {
      const text = '这是一个没有金额的文本';
      expect(parser.parseTotalAmount(text), 0.0);
    });
  });
}
