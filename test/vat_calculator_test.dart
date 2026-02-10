import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/vat_calculator.dart';

void main() {
  group('VATCalculator', () {
    test('calculateVat for 13% rate', () {
      // 价税合计 113，税率 13%，增值税额应为 13
      final result = VATCalculator.calculate(totalAmount: 113.0, rate: 0.13);
      expect(result.vatAmount, 13.0);
      expect(result.netAmount, 100.0);
    });

    test('calculateVat for 9% rate', () {
      // 价税合计 109，税率 9%，增值税额应为 9
      final result = VATCalculator.calculate(totalAmount: 109.0, rate: 0.09);
      expect(result.vatAmount, 9.0);
    });

    test('calculateVat for 6% rate', () {
      // 价税合计 106，税率 6%，增值税额应为 6
      final result = VATCalculator.calculate(totalAmount: 106.0, rate: 0.06);
      expect(result.vatAmount, 6.0);
    });

    test('calculateVat with zero amount', () {
      final result = VATCalculator.calculate(totalAmount: 0.0, rate: 0.13);
      expect(result.vatAmount, 0.0);
    });
  });
}
