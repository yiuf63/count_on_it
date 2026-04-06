import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/widgets/vat_result_card.dart';
import 'package:count_on_it/src/api/vat_calculator.dart';

void main() {
  group('VATResultCard Widget Tests', () {
    testWidgets('Displays correct calculation results',
        (WidgetTester tester) async {
      final result = VATResult(
        totalAmount: 113.0,
        rate: 0.13,
        vatAmount: 13.0,
        netAmount: 100.0,
      );

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: VATResultCard(result: result),
        ),
      ));

      expect(find.text('¥ 13.00'), findsOneWidget);
      expect(find.text('¥ 100.00'), findsOneWidget);
      expect(find.text('11.5%'), findsOneWidget); // 13/113 ≈ 11.5%
    });
  });
}
