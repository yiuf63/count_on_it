import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/vat_item.dart';

void main() {
  group('VATItem', () {
    test('creates item and calculates VAT automatically', () {
      final item = VATItem(
        id: '1',
        name: 'Test Product',
        totalAmount: 113.0,
        taxRate: 0.13,
      );

      expect(item.name, 'Test Product');
      expect(item.vatResult.vatAmount, 13.0);
      expect(item.vatResult.netAmount, 100.0);
    });

    test('factory create works as expected', () {
      final item = VATItem.create(
        name: 'Milk',
        totalAmount: 109.0,
        taxRate: 0.09,
      );

      expect(item.name, 'Milk');
      expect(item.vatResult.vatAmount, 9.0);
      expect(item.id, isNotNull);
    });
  });
}
