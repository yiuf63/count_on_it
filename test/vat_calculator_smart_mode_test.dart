import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/legacy_vat_flow.dart';

void main() {
  testWidgets('smart mode shows merchant input and enables action with amount',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: LegacyVATFlow()));
    await tester.pump();

    expect(find.text('商户名称（可选）'), findsOneWidget);
    expect(find.text('开始智能推断'), findsOneWidget);

    final smartButtonBefore =
        tester.widget<FilledButton>(find.byType(FilledButton));
    expect(smartButtonBefore.onPressed, isNull);

    await tester.enterText(find.byType(TextField).first, '88');
    await tester.pump();

    final smartButtonAfter =
        tester.widget<FilledButton>(find.byType(FilledButton));
    expect(smartButtonAfter.onPressed, isNotNull);
  });
}
