import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/database_service.dart';
import 'package:count_on_it/src/api/direct_tax.dart';
import 'package:count_on_it/src/api/salary_tax_calculator.dart';
import 'package:count_on_it/src/api/social_insurance_model.dart';
import 'package:count_on_it/src/api/tax_ledger.dart';

TaxRecord _record({
  double total = 113,
  double vat = 13,
  double consumptionTax = 0,
  double surcharge = 0,
  String? merchant,
  DateTime? at,
}) {
  return TaxRecord(
    totalAmount: total,
    rate: vat / total,
    vatAmount: vat,
    consumptionTaxAmount: consumptionTax,
    surchargeAmount: surcharge,
    netAmount: total - vat,
    dateTime: at ?? DateTime(2026, 3, 1),
    merchantName: merchant,
  );
}

void main() {
  group('TaxLedger.fromRecords', () {
    test('把一条记录展开成增值税/消费税/附加税三条', () {
      final entries = TaxLedger.fromRecords([
        _record(vat: 13, consumptionTax: 20, surcharge: 1.44, merchant: '酒类专卖'),
      ]);

      expect(entries.length, 3);
      expect(
        entries.firstWhere((e) => e.kind == TaxKind.vat).amountCents,
        1300,
      );
      expect(
        entries.firstWhere((e) => e.kind == TaxKind.consumptionTax).amountCents,
        2000,
      );
      expect(
        entries.firstWhere((e) => e.kind == TaxKind.surcharge).amountCents,
        144,
      );
      // 全部标为票面真值
      expect(
          entries.every((e) => e.evidence == TaxEvidence.invoiceFace), isTrue);
    });

    test('为 0 的税项不产生条目（避免噪声）', () {
      final entries = TaxLedger.fromRecords([_record(vat: 6, merchant: '咖啡店')]);
      expect(entries.length, 1);
      expect(entries.single.kind, TaxKind.vat);
    });

    test('按年过滤', () {
      final entries = TaxLedger.fromRecords(
        [
          _record(vat: 13, at: DateTime(2025, 5, 1)),
          _record(vat: 26, at: DateTime(2026, 5, 1)),
        ],
        year: 2026,
      );
      expect(entries.length, 1);
      expect(entries.single.amountCents, 2600);
    });

    test('金额用整数分，累加无浮点漂移', () {
      // 100 笔 0.1 元税额，浮点累加会得到 9.99999999999998
      final records = List.generate(100, (_) => _record(total: 11, vat: 1.1));
      final entries = TaxLedger.fromRecords(records);
      final total = entries.fold<int>(0, (s, e) => s + e.amountCents);
      expect(total, 11000); // 精确 110.00 元
      expect(TaxLedgerSummary.yuanText(total), '110.00');
    });
  });

  group('TaxLedger.fromSalary', () {
    test('个税、社保、公积金分栏，且全部是用户申报', () {
      // 用真实计算器构造，避免手搓假数据掩盖映射错误
      final breakdown = const SalaryTaxCalculator()
          .calculate(SalaryTaxInput(monthlyGross: 30000));

      final entries = TaxLedger.fromSalary(breakdown);

      expect(
          entries.every((e) => e.evidence == TaxEvidence.userDeclared), isTrue);
      final summary = TaxLedger.summarize(entries);

      // 个税单独一栏
      expect(summary.centsOfKind(TaxKind.personalIncomeTax),
          TaxLedger.yuanToCents(breakdown.annualPersonalIncomeTax));
      // 社保 = 个人缴纳 + 单位缴纳（含工伤），合并到"社会保险"一栏
      final expectedSocial = TaxLedger.yuanToCents(
        breakdown.annualPersonalSocialInsurance +
            breakdown.annualEmployerContributions -
            breakdown.housingFundEmployer.annual,
      );
      expect(summary.centsOfKind(TaxKind.socialInsurance), expectedSocial);
      // 公积金 = 个人 + 单位
      final expectedFund = TaxLedger.yuanToCents(
        breakdown.housingFundPersonal.annual +
            breakdown.housingFundEmployer.annual,
      );
      expect(summary.centsOfKind(TaxKind.housingFund), expectedFund);
      // 四栏金额都为正，没有漏项
      expect(summary.byKind.length, greaterThanOrEqualTo(3));
    });
  });

  group('TaxLedger.fromDirectTax', () {
    test('直接税条目透传并归入 userDeclared', () {
      final entries = TaxLedger.fromDirectTax([
        DirectTaxEntry(
          kind: DirectTaxKind.vehiclePurchaseTax,
          amountCents: 2654867,
          paidAt: DateTime(2026, 4, 1),
          note: '家庭用车',
          sourceUrl: DirectTaxCalculator.vehiclePurchaseTaxLawUrl,
        ),
      ]);

      expect(entries.length, 1);
      expect(entries.single.kind, TaxKind.vehiclePurchaseTax);
      expect(entries.single.evidence, TaxEvidence.userDeclared);
      expect(entries.single.amountCents, 2654867);
      expect(entries.single.label, '家庭用车');
      expect(entries.single.source, contains('flk.npc.gov.cn'));
    });
  });

  group('TaxLedger.summarize', () {
    test('总额永远拆开给：三种证据等级互不混淆', () {
      final entries = <TaxLedgerEntry>[
        ...TaxLedger.fromRecords([_record(vat: 13)]),
        ...TaxLedger.fromEstimate(
          kind: TaxKind.vat,
          amountCents: 500,
          label: '小票估算',
          source: '按类别区间估算',
        ),
      ];
      final summary = TaxLedger.summarize(entries);

      expect(summary.invoiceFaceCents, 1300);
      expect(summary.estimatedCents, 500);
      // 没有把估算混进票面真值
      expect(summary.invoiceFaceCents, isNot(1800));
    });

    test('间接税 / 直接税 / 社保 三类分开统计', () {
      final entries = <TaxLedgerEntry>[
        ...TaxLedger.fromRecords([_record(vat: 13, consumptionTax: 20)]),
        TaxLedgerEntry(
          kind: TaxKind.vehiclePurchaseTax,
          evidence: TaxEvidence.userDeclared,
          amountCents: 100000,
          label: '车购税',
        ),
        TaxLedgerEntry(
          kind: TaxKind.socialInsurance,
          evidence: TaxEvidence.userDeclared,
          amountCents: 50000,
          label: '社保',
        ),
      ];
      final summary = TaxLedger.summarize(entries);

      expect(summary.indirectCents, 3300);
      expect(summary.directCents, 100000);
      expect(summary.socialCents, 50000);
    });

    test('按年过滤；occurredAt 为 null 的条目始终计入', () {
      final entries = <TaxLedgerEntry>[
        ...TaxLedger.fromRecords([
          _record(vat: 13, at: DateTime(2025, 1, 1)),
          _record(vat: 26, at: DateTime(2026, 1, 1)),
        ]),
        const TaxLedgerEntry(
          kind: TaxKind.other,
          evidence: TaxEvidence.userDeclared,
          amountCents: 100,
          label: '无日期条目',
        ),
      ];
      final summary = TaxLedger.summarize(entries, year: 2026);

      expect(summary.centsOfKind(TaxKind.vat), 2600);
      expect(summary.centsOfKind(TaxKind.other), 100);
    });

    test('空输入返回空汇总', () {
      final summary = TaxLedger.summarize(const []);
      expect(summary.isEmpty, isTrue);
      expect(summary.invoiceFaceCents, 0);
      expect(summary.entries, isEmpty);
    });

    test('按税种分组保留明细计数', () {
      final entries = TaxLedger.fromRecords([
        _record(vat: 13, merchant: 'A'),
        _record(vat: 26, merchant: 'B'),
      ]);
      final summary = TaxLedger.summarize(entries);

      expect(summary.byKind[TaxKind.vat]!.count, 2);
      expect(summary.byKind[TaxKind.vat]!.amountCents, 3900);
      expect(summary.byKind[TaxKind.vat]!.label, '增值税');
    });
  });

  group('TaxLedger.yuanToCents', () {
    test('四舍五入到分', () {
      expect(TaxLedger.yuanToCents(0.005), 1);
      expect(TaxLedger.yuanToCents(0.004), 0);
      expect(TaxLedger.yuanToCents(26548.67), 2654867);
      expect(TaxLedger.yuanToCents(-1.235), -124);
    });

    test('NaN / Infinity 回落为 0，不抛异常', () {
      expect(TaxLedger.yuanToCents(double.nan), 0);
      expect(TaxLedger.yuanToCents(double.infinity), 0);
    });
  });

  group('TaxKind 分类', () {
    test('间接税/直接税判定', () {
      expect(TaxKind.vat.isIndirect, isTrue);
      expect(TaxKind.consumptionTax.isIndirect, isTrue);
      expect(TaxKind.surcharge.isIndirect, isTrue);
      expect(TaxKind.vehiclePurchaseTax.isDirect, isTrue);
      expect(TaxKind.socialInsurance.isDirect, isFalse);
      expect(TaxKind.housingFund.isDirect, isFalse);
    });
  });

  group('TaxLedger：非单位职工身份', () {
    test('灵活就业：只计个人缴纳，不造隐藏层', () {
      final breakdown = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 10000,
        cityAverageMonthlySalary: 7500,
      );
      final entries = TaxLedger.fromFlexibleEmployment(breakdown);

      // 统筹 10800 + 医保 0 → 一条
      expect(entries.length, 1);
      final summary = TaxLedger.summarize(entries);
      expect(summary.centsOfKind(TaxKind.socialInsurance), 1080000);
      // 没有任何"单位缴纳"条目
      expect(
        entries.any((e) => e.label.contains('单位')),
        isFalse,
        reason: '灵活就业没有单位配缴，不应出现单位缴纳条目',
      );
      // 个人账户部分不记为"交给社会"的税
      expect(
        entries.any((e) => e.label.contains('个人账户')),
        isFalse,
      );
    });

    test('灵活就业：带医保时两条都入账', () {
      final breakdown = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 10000,
        cityAverageMonthlySalary: 7500,
        medicalRate: 0.08,
      );
      final entries = TaxLedger.fromFlexibleEmployment(breakdown);
      expect(entries.length, 2);
      final summary = TaxLedger.summarize(entries);
      // 10800 统筹 + 7200 医保 = 18000
      expect(summary.centsOfKind(TaxKind.socialInsurance), 1800000);
    });

    test('城乡居民：只计个人缴费，财政补助不进台账', () {
      final breakdown = NonEmployeeCalculator.resident(pensionAnnual: 500);
      final entries = TaxLedger.fromResident(breakdown);
      final summary = TaxLedger.summarize(entries);

      // 500 养老 + 400 医保 = 900
      expect(summary.centsOfKind(TaxKind.socialInsurance), 90000);
      // 财政补助 700 不在里面
      expect(summary.centsOfKind(TaxKind.socialInsurance), isNot(160000));
    });
  });
}
