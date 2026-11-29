import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/bill_importer.dart';
import 'package:count_on_it/src/api/bill_tax_estimator.dart';

void main() {
  group('BillImporter', () {
    test('解析支付宝格式 CSV（跳过元信息行，只保留支出）', () {
      const csv = '''
支付宝交易记录明细查询
账号:[test@example.com]
起始日期:[2026年01月01日 00:00:00]    终止日期:[2026年01月31日 23:59:59]
交易记录明细列表
交易创建时间,收/支,交易分类,交易对方,商品说明,金额(元),交易状态
2026-01-15 12:30:00,支出,餐饮美食,海底捞,海底捞火锅,300.00,交易成功
2026-01-16 09:00:00,收入,其他,公司,工资入账,10000.00,交易成功
2026-01-17 18:20:00,支出,日用百货,永辉超市,超市购物,150.00,交易成功
--------------------------------------------
已支出笔数：2
''';
      final entries = BillImporter().parse(csv);

      expect(entries.length, 2); // 收入被过滤
      expect(entries[0].amount, 300.0);
      expect(entries[0].description, '海底捞火锅');
      expect(entries[0].counterparty, '海底捞');
      expect(entries[0].dateTime, DateTime(2026, 1, 15));
      expect(entries[1].amount, 150.0);
    });

    test('解析微信格式 CSV（斜杠日期、带引号字段）', () {
      const csv = '''
微信支付账单明细
交易时间,交易类型,交易对方,商品,收/支,金额(元),支付方式,当前状态,交易单号
2026-02-01 20:15:33,商户消费,"肯德基（某店）",早餐,支出,¥50.00,零钱,支付成功,4200001234
''';
      final entries = BillImporter().parse(csv);

      expect(entries.length, 1);
      expect(entries[0].amount, 50.0);
      expect(entries[0].counterparty, '肯德基（某店）');
      expect(entries[0].dateTime, DateTime(2026, 2, 1));
    });

    test('无法识别的文本返回空列表', () {
      expect(BillImporter().parse('hello world'), isEmpty);
      expect(BillImporter().parse(''), isEmpty);
    });

    test('金额为 0 或无效的行被跳过', () {
      const csv = '''
交易时间,收/支,交易对方,商品说明,金额(元)
2026-01-15 12:00:00,支出,某商户,商品A,0.00
2026-01-16 12:00:00,支出,某商户,商品B,abc
2026-01-17 12:00:00,支出,某商户,商品C,88.88
''';
      final entries = BillImporter().parse(csv);
      expect(entries.length, 1);
      expect(entries[0].amount, 88.88);
    });
  });

  group('BillTaxEstimator', () {
    final estimator = BillTaxEstimator();

    test('餐饮支出按 6% 估算并给出区间与依据', () async {
      final entry = BillEntry(
        dateTime: DateTime(2026, 1, 15),
        amount: 300,
        description: '海底捞火锅',
      );
      final est = await estimator.estimate(entry);

      expect(est.isMatched, isTrue);
      expect(est.rate, 0.06);
      // 含税价税分离：300 × 6% / 1.06 ≈ 16.98
      expect(est.estimatedTax, closeTo(16.98, 0.01));
      expect(est.taxRangeLow, lessThan(est.taxRangeHigh));
      expect(est.basis, contains('估算'));
      expect(est.basis, contains('小规模'));
    });

    test('小规模纳税人区间下界按 1% 减按征收（2023 年第 19 号）', () async {
      final entry = BillEntry(
        dateTime: DateTime(2026, 1, 15),
        amount: 300,
        description: '海底捞火锅',
      );
      final est = await estimator.estimate(entry);

      // 下界：300 × 1% / 1.01 ≈ 2.97
      expect(BillTaxEstimator.smallScaleLevyRate, 0.01);
      expect(est.taxRangeLow, closeTo(300 * 0.01 / 1.01, 0.01));
      expect(est.basis, contains('1%'));
      expect(est.basis, contains('2023 年第 19 号'));
      expect(est.basis, contains('2027-12-31'));
      // 免征语义需在文案中说明：真实税额可能为 0
      expect(est.basis, contains('免征'));
    });

    test('小规模征收率常量：法定 3%、执行至 2027-12-31', () {
      expect(BillTaxEstimator.statutoryLevyRate, 0.03);
      expect(BillTaxEstimator.smallScaleLevyRateUntil, DateTime(2027, 12, 31));
      expect(BillTaxEstimator.smallScaleMonthlyExemptionQuota, 100000.0);
      expect(
        BillTaxEstimator.effectiveSmallScaleRate(at: DateTime(2026, 1, 1)),
        0.01,
      );
      // 政策到期后应回落到法定征收率 3%
      expect(
        BillTaxEstimator.effectiveSmallScaleRate(at: DateTime(2028, 1, 1)),
        0.03,
      );
    });

    test('出租车/网约车支出按 9% 估算（交通运输服务）', () async {
      final entry = BillEntry(
        dateTime: DateTime(2026, 2, 3),
        amount: 100,
        description: '滴滴出行',
      );
      final est = await estimator.estimate(entry);

      expect(est.isMatched, isTrue);
      expect(est.rate, 0.09);
      expect(est.estimatedTax, closeTo(100 * 0.09 / 1.09, 0.01));
    });

    test('水费按 9%、电费按 13% 估算', () async {
      final water = await estimator.estimate(BillEntry(
        dateTime: DateTime(2026, 3, 1),
        amount: 100,
        description: '水费',
      ));
      final power = await estimator.estimate(BillEntry(
        dateTime: DateTime(2026, 3, 1),
        amount: 100,
        description: '电费',
      ));
      final gas = await estimator.estimate(BillEntry(
        dateTime: DateTime(2026, 3, 1),
        amount: 100,
        description: '燃气费',
      ));

      expect(water.rate, 0.09);
      expect(power.rate, 0.13);
      expect(gas.rate, 0.09);
    });

    test('超市购物按 13% 估算', () async {
      final entry = BillEntry(
        dateTime: DateTime(2026, 1, 17),
        amount: 150,
        description: '超市购物',
        counterparty: '永辉超市',
      );
      final est = await estimator.estimate(entry);

      expect(est.isMatched, isTrue);
      expect(est.rate, 0.13);
      expect(est.estimatedTax, closeTo(150 * 0.13 / 1.13, 0.01));
    });

    test('无法识别的品类不产生税额（铁律）', () async {
      final entry = BillEntry(
        dateTime: DateTime(2026, 1, 20),
        amount: 500,
        description: '转账给张三',
      );
      final est = await estimator.estimate(entry);

      expect(est.isMatched, isFalse);
      expect(est.estimatedTax, 0);
    });

    test('批量汇总：覆盖率 + 区间合计', () async {
      final entries = [
        BillEntry(
            dateTime: DateTime(2026, 1, 1), amount: 300, description: '海底捞火锅'),
        BillEntry(
            dateTime: DateTime(2026, 1, 2), amount: 1000, description: '神秘转账'),
      ];
      final summary = await estimator.estimateAll(entries);

      expect(summary.totalEntries, 2);
      expect(summary.matched.length, 1);
      expect(summary.unmatchedCount, 1);
      expect(summary.coverage, closeTo(300 / 1300, 0.001));
      expect(summary.estimatedTaxLow, greaterThan(0));
      expect(summary.estimatedTaxHigh, greaterThan(summary.estimatedTaxLow));
    });
  });
}
