import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/widgets/ocr_scanner_view.dart';

void main() {
  testWidgets('OCRScannerView shows placeholder when no camera initialized',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: OCRScannerView(),
    ));

    expect(find.text('等待相机初始化...'), findsOneWidget);
  });
}
