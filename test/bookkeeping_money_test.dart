import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/bookkeeping/money.dart';

void main() {
  group('Money 解析', () {
    test('整数与两位小数', () {
      expect(Money.tryParseYuan('12.34')!.cents, 1234);
      expect(Money.tryParseYuan('5')!.cents, 500);
      expect(Money.tryParseYuan('0.07')!.cents, 7);
      expect(Money.tryParseYuan('0.7')!.cents, 70);
      expect(Money.tryParseYuan('0')!.cents, 0);
    });

    test('货币符号与千分位', () {
      expect(Money.tryParseYuan('¥1,299.00')!.cents, 129900);
      expect(Money.tryParseYuan('￥88')!.cents, 8800);
      expect(Money.tryParseYuan(' 1,000,000.01 ')!.cents, 100000001);
    });

    test('负数', () {
      expect(Money.tryParseYuan('-12.5')!.cents, -1250);
      expect(Money.tryParseYuan('+3')!.cents, 300);
    });

    test('非法输入返回 null', () {
      expect(Money.tryParseYuan('abc'), isNull);
      expect(Money.tryParseYuan(''), isNull);
      expect(Money.tryParseYuan('1.234'), isNull, reason: '超过两位小数');
      expect(Money.tryParseYuan('1.2.3'), isNull);
    });

    test('关键：0.07 不会因浮点变成 6 分', () {
      // double 路径：0.07 * 100 = 7.000000000000001 → round = 7（碰巧对）
      // 但 0.29 * 100 = 28.999999999999996 → round = 29（也碰巧对）
      // 真正会错的是累加，这里验证解析路径稳
      var total = Money.zero;
      for (var i = 0; i < 100; i++) {
        total = total + Money.tryParseYuan('0.07')!;
      }
      expect(total.cents, 700);
      expect(total.toString(), '7.00');
    });
  });

  group('Money 运算', () {
    test('加减乘', () {
      final a = Money(1234);
      final b = Money(666);
      expect((a + b).cents, 1900);
      expect((a - b).cents, 568);
      expect(a.times(3).cents, 3702);
      expect((-a).cents, -1234);
    });

    test('100 次 0.1 累加精确等于 10.00', () {
      var total = Money.zero;
      for (var i = 0; i < 100; i++) {
        total = total + Money(10);
      }
      expect(total.cents, 1000);
      expect(total.toString(), '10.00');
    });

    test('比较运算', () {
      expect(Money(100) < Money(200), isTrue);
      expect(Money(100) <= Money(100), isTrue);
      expect(Money(200) > Money(100), isTrue);
      expect(Money(100) == Money(100), isTrue);
      expect(Money(100).compareTo(Money(50)), greaterThan(0));
    });

    test('分账拆分不丢分', () {
      // 100 元分 3 份：33.33 + 33.33 + 33.34
      const total = Money(10000);
      final parts = [for (var i = 0; i < 3; i++) total.splitPart(i, 3)];
      expect(parts.reduce((a, b) => a + b), total.cents);
      expect(parts, [3334, 3333, 3333]);
    });

    test('分账拆分 7 份余数分配', () {
      const total = Money(100);
      final parts = [for (var i = 0; i < 7; i++) total.splitPart(i, 7)];
      expect(parts.reduce((a, b) => a + b), total.cents);
      // 100/7 = 14 余 2 → 前两份 15，其余 14
      expect(parts.take(2), [15, 15]);
      expect(parts.skip(2), [14, 14, 14, 14, 14]);
    });

    test('abs', () {
      expect(Money(-500).abs().cents, 500);
      expect(Money(500).abs().cents, 500);
    });
  });

  group('Money 展示', () {
    test('toString 两位小数', () {
      expect(Money(1234).toString(), '12.34');
      expect(Money(-1234).toString(), '-12.34');
      expect(Money(5).toString(), '0.05');
      expect(Money(0).toString(), '0.00');
    });

    test('display 带千分位与符号', () {
      expect(Money(129900).display, '¥1,299.00');
      expect(Money(100000000).display, '¥1,000,000.00');
      expect(Money(-1250).display, '-¥12.50');
      expect(Money(5).display, '¥0.05');
    });
  });

  group('Money.fromYuan（旧数据迁移用）', () {
    test('四舍五入', () {
      expect(Money.fromYuan(12.345).cents, 1235);
      expect(Money.fromYuan(12.344).cents, 1234);
      expect(Money.fromYuan(0).cents, 0);
    });

    test('NaN / Infinity 回落为 0', () {
      expect(Money.fromYuan(double.nan).cents, 0);
      expect(Money.fromYuan(double.infinity).cents, 0);
    });
  });

  group('Money 求和扩展', () {
    test('sum 累加', () {
      expect(<Money>[Money(100), Money(250), Money(3)].sum.cents, 353);
      expect(<Money>[].sum.cents, 0);
    });
  });
}
