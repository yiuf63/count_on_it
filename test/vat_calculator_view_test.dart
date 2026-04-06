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
    testWidgets('Initial state shows input field and rate selector',
        (WidgetTester tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pump();

      // 有至少一个 TextField（金额输入）
      expect(find.byType(TextField), findsWidgets);
      // 标题可见
      expect(find.text('增值税计算器'), findsOneWidget);
    });

    testWidgets('Inputting amount in traditional mode updates result',
        (WidgetTester tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pump();

      // 切换到传统模式（关闭智能推断）
      final switchFinder = find.byType(Switch);
      if (switchFinder.evaluate().isNotEmpty) {
        await tester.tap(switchFinder);
        await tester.pump();
      }

      // 金额输入框是第一个 TextField
      final amountField = find.byType(TextField).first;
      await tester.enterText(amountField, '113');
      await tester.pump();

      // 13% 税率下，增值税应为 13.00
      expect(find.text('¥ 13.00'), findsOneWidget);
      expect(find.text('¥ 100.00'), findsOneWidget);
    });

    testWidgets('Switching tax rate updates calculation',
        (WidgetTester tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pump();

      // 切换到传统模式
      final switchFinder = find.byType(Switch);
      if (switchFinder.evaluate().isNotEmpty) {
        await tester.tap(switchFinder);
        await tester.pump();
      }

      final amountField = find.byType(TextField).first;
      await tester.enterText(amountField, '109');
      await tester.pump();

      // 切换到 9%
      await tester.tap(find.text('9%'));
      await tester.pump();

      expect(find.text('¥ 9.00'), findsOneWidget);
      expect(find.text('¥ 100.00'), findsOneWidget);
    });
  });
}
