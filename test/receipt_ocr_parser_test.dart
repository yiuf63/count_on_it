import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/receipt_ocr_parser.dart';

/// 构造一个 OCR 文本块（模拟 ML Kit 的 boundingBox）。
OcrTextBlock blk(String text, double left, double top,
    {double width = 80, double height = 20}) {
  return OcrTextBlock(
    text: text,
    left: left,
    top: top,
    right: left + width,
    bottom: top + height,
  );
}

void main() {
  const parser = ReceiptOcrParser();

  group('parseText：无坐标退化路径', () {
    test('拆出商品行、合计、税额', () {
      const text = '''
全家便利店
农夫山泉 3.50
原味薯片 6.90
鲜牛奶 12.80
合计 23.20
''';
      final r = parser.parseText(text);

      expect(r.lines.length, 3);
      expect(r.lines[0].name, '农夫山泉');
      expect(r.lines[0].amountCents, 350);
      expect(r.lines[1].amountCents, 690);
      expect(r.lines[2].amountCents, 1280);
      expect(r.printedTotalCents, 2320);
      expect(r.merchantName, '全家便利店');
      expect(r.linesTotalCents, 2320);
      expect(r.reconciled, isTrue);
    });

    test('金额用字符串解析成整数分，不经过 double', () {
      const text = '''
测试店
商品 A 0.10
商品 B 0.20
合计 0.30
''';
      final r = parser.parseText(text);
      expect(r.linesTotalCents, 30); // 精确 0.30，不是 0.30000000000000004
      expect(r.printedTotalCents, 30);
      expect(r.reconciled, isTrue);
    });

    test('剔除支付方式、优惠、服务费等非商品行', () {
      const text = '''
某某餐厅
宫保鸡丁 38.00
打包费 2.00
微信支付 40.00
合计 40.00
''';
      final r = parser.parseText(text);
      expect(r.lines.length, 1);
      expect(r.lines.single.name, '宫保鸡丁');
      expect(r.printedTotalCents, 4000);
    });

    test('抓票面税额与不含税金额', () {
      const text = '''
某公司
商品 113.00
不含税金额 100.00
税额 13.00
价税合计 113.00
税率 13%
''';
      final r = parser.parseText(text);
      expect(r.printedTaxCents, 1300);
      expect(r.printedNetCents, 10000);
      expect(r.printedTotalCents, 11300);
      expect(r.printedVatRate, 0.13);
    });

    test('行项之和与合计对不上时给出警告，但不编造数字', () {
      const text = '''
测试店
商品 10.00
商品 20.00
合计 50.00
''';
      final r = parser.parseText(text);
      expect(r.linesTotalCents, 3000);
      expect(r.printedTotalCents, 5000);
      expect(r.reconciled, isFalse);
      expect(r.reconciliationGapCents, -2000);
      expect(r.warnings, isNotEmpty);
      expect(r.warnings.first, contains('20.00'));
    });
  });

  group('parseBlocks：带坐标路径', () {
    test('按 y 坐标聚行，取最右侧金额', () {
      final blocks = [
        blk('全家便利店', 20, 10),
        blk('农夫山泉', 20, 50),
        blk('3.50', 260, 50),
        blk('原味薯片', 20, 80),
        blk('6.90', 260, 80),
        blk('合计', 20, 120),
        blk('10.40', 260, 120),
      ];
      final r = parser.parseBlocks(blocks);

      expect(r.lines.length, 2);
      expect(r.lines[0].name, '农夫山泉');
      expect(r.lines[0].amountCents, 350);
      expect(r.lines[1].name, '原味薯片');
      expect(r.lines[1].amountCents, 690);
      expect(r.printedTotalCents, 1040);
      expect(r.reconciled, isTrue);
    });

    test('同一行被 OCR 拆成多个块时能合并', () {
      final blocks = [
        blk('可口可乐', 20, 50),
        blk('500ml', 130, 51),
        blk('3.50', 300, 50),
      ];
      final r = parser.parseBlocks(blocks);

      expect(r.lines.length, 1);
      expect(r.lines.single.name, contains('可口可乐'));
      expect(r.lines.single.name, contains('500ml'));
      expect(r.lines.single.amountCents, 350);
    });

    test('y 坐标略有抖动仍在同一行', () {
      final blocks = [
        blk('商品甲', 20, 50),
        blk('12.00', 260, 56), // 抖 6px，字高 20 → 容差 12
      ];
      final r = parser.parseBlocks(blocks);
      expect(r.lines.length, 1);
      expect(r.lines.single.amountCents, 1200);
    });

    test('y 坐标差异大则分成不同行', () {
      final blocks = [
        blk('商品甲', 20, 50),
        blk('12.00', 260, 100),
      ];
      final r = parser.parseBlocks(blocks);
      // 第二行没有品名（只有金额），不算商品行
      expect(r.lines, isEmpty);
      expect(r.warnings, isNotEmpty);
    });

    test('空输入不崩溃', () {
      final r = parser.parseBlocks(const []);
      expect(r.isEmpty, isTrue);
      expect(r.warnings, isNotEmpty);
    });

    test('抓取数量', () {
      final blocks = [
        blk('可乐 x2', 20, 50),
        blk('7.00', 260, 50),
      ];
      final r = parser.parseBlocks(blocks);
      expect(r.lines.single.quantity, 2);
    });
  });

  group('ParsedReceipt 校验语义', () {
    test('没有票面合计时视为无需对账', () {
      final r = parser.parseText('''
某店
商品 10.00
''');
      expect(r.printedTotalCents, isNull);
      expect(r.reconciled, isTrue);
      expect(r.reconciliationGapCents, isNull);
    });

    test('差 1 分仍在容差内', () {
      final r = parser.parseText('''
某店
商品 10.00
合计 9.99
''');
      expect(r.reconciled, isTrue);
      expect(r.reconciliationGapCents, 1);
    });
  });

  group('金额解析边界', () {
    test('负数（优惠行）不被当作商品', () {
      final r = parser.parseText('''
某店
商品 20.00
优惠 -5.00
合计 15.00
''');
      expect(r.lines.length, 1);
      expect(r.lines.single.amountCents, 2000);
    });

    test('千分位与货币符号', () {
      final r = parser.parseText('''
某店
家电 ¥1,299.00
合计 ¥1,299.00
''');
      expect(r.lines.single.amountCents, 129900);
      expect(r.printedTotalCents, 129900);
    });

    test('纯数字行不算商品', () {
      final r = parser.parseText('''
某店
001
商品 10.00
''');
      expect(r.lines.length, 1);
      expect(r.lines.single.name, '商品');
    });
  });
}
