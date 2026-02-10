import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:count_on_it/src/vat_calculator_view.dart';
import 'package:count_on_it/src/vat_view_model.dart';

void main() {
  Widget createTestWidget() {
    return ChangeNotifierProvider(
      create: (_) => VATViewModel(),
      child: const MaterialApp(
        home: VATCalculatorView(),
      ),
    );
  }

  group('VATCalculatorView Widget Tests', () {
    testWidgets('Initial state shows 0.00 and default 13% rate', (WidgetTester tester) async {
      await tester.pumpWidget(createTestWidget());

      expect(find.text('¥ 0.00'), findsOneWidget);
      expect(find.text('13%'), findsOneWidget);
      // 默认选中 13%，检查颜色或状态较难，先检查文字存在
    });

    testWidgets('Inputting amount updates result', (WidgetTester tester) async {
      await tester.pumpWidget(createTestWidget());

      // 输入 113.0
      await tester.enterText(find.byType(TextField), '113');
      await tester.pump();

      // 13% 税率下，增值税应为 13.00
      expect(find.text('¥ 13.00'), findsOneWidget);
      expect(find.text('¥ 100.00'), findsOneWidget);
    });

    testWidgets('Switching tax rate updates calculation', (WidgetTester tester) async {
      await tester.pumpWidget(createTestWidget());

      await tester.enterText(find.byType(TextField), '109');
      await tester.pump();

      // 切换到 9%
      await tester.tap(find.text('9%'));
      await tester.pump();

      expect(find.text('¥ 9.00'), findsOneWidget);
      expect(find.text('¥ 100.00'), findsOneWidget);
    });
  });
}
