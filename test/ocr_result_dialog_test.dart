import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/widgets/ocr_result_dialog.dart';

void main() {
  testWidgets('OCRResultDialog shows initial amount and allows editing', (WidgetTester tester) async {
    double? confirmedAmount;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              confirmedAmount = await showDialog<double>(
                context: context,
                builder: (_) => const OCRResultDialog(initialAmount: 128.5),
              );
            },
            child: const Text('Show Dialog'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Show Dialog'));
    await tester.pumpAndSettle();

    // 检查初始值
    expect(find.text('128.5'), findsOneWidget);

    // 修改金额
    await tester.enterText(find.byType(TextField), '150.0');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();

    expect(confirmedAmount, 150.0);
  });
}
