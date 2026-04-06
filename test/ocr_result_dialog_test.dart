import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:count_on_it/src/widgets/ocr_result_dialog.dart';
import 'package:count_on_it/src/api/ocr_parser.dart';

void main() {
  // VatInferenceEngine touches SQLite in initState
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('OCRResultDialog shows initial data and allows confirmation',
      (WidgetTester tester) async {
    OCRDialogResult? confirmedResult;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              confirmedResult = await showDialog<OCRDialogResult>(
                context: context,
                builder: (_) => OCRResultDialog(
                  result:
                      OCRResult(totalAmount: 128.5, merchantName: 'Test Store'),
                ),
              );
            },
            child: const Text('Show Dialog'),
          ),
        ),
      ),
    ));

    // Open dialog — pump duration instead of pumpAndSettle
    // because LinearProgressIndicator runs an infinite animation
    await tester.tap(find.text('Show Dialog'));
    await tester.pump(const Duration(milliseconds: 500));

    // 检查初始值
    expect(find.text('128.5'), findsOneWidget);
    expect(find.text('Test Store'), findsOneWidget);

    // 直接点击确认
    await tester.tap(find.text('确认并保存'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(confirmedResult?.amount, 128.5);
    expect(confirmedResult?.merchantName, 'Test Store');
  });
}
