import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/social_insurance_model.dart';

void main() {
  group('灵活就业：养老保险', () {
    test('基数为当地社平工资、比例 20%、其中 8% 个人账户', () {
      // 社平 7500 元，选 100% 档
      final r = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 10000,
        cityAverageMonthlySalary: 7500,
      );

      expect(r.cappedBase, 7500);
      // 月缴 = 7500 × 20% = 1500；年缴 = 18000
      expect(r.annualPension, closeTo(18000, 1e-6));
      // 个人账户 8%：年 7200；统筹 12%：年 10800
      expect(r.annualPersonalAccount, closeTo(7200, 1e-6));
      expect(r.annualPooled, closeTo(10800, 1e-6));
      // 两部分相加等于总额，没有漏项
      expect(
        r.annualPersonalAccount + r.annualPooled,
        closeTo(r.annualPension, 1e-6),
      );
    });

    test('60% 最低档', () {
      final r = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 5000,
        cityAverageMonthlySalary: 7500,
        baseTier: 0.6,
      );
      // 7500 × 60% = 4500，月缴 900，年缴 10800
      expect(r.cappedBase, 4500);
      expect(r.annualPension, closeTo(10800, 1e-6));
    });

    test('档位越界被钳制到 60%~300%', () {
      final tooLow = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 5000,
        cityAverageMonthlySalary: 7500,
        baseTier: 0.1,
      );
      expect(tooLow.baseTier, 0.6);
      expect(tooLow.cappedBase, 4500);

      final tooHigh = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 100000,
        cityAverageMonthlySalary: 7500,
        baseTier: 10,
      );
      expect(tooHigh.baseTier, 3.0);
      expect(tooHigh.cappedBase, 22500);
    });

    test('无单位配缴，隐藏层恒为 0', () {
      final r = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 10000,
        cityAverageMonthlySalary: 7500,
      );
      expect(r.annualEmployerContribution, 0);
    });

    test('医保比例不给默认值：不传则不计', () {
      final withoutMedical = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 10000,
        cityAverageMonthlySalary: 7500,
      );
      expect(withoutMedical.annualMedical, 0);
      expect(withoutMedical.medicalRateUsed, 0);
      expect(withoutMedical.annualTotal, withoutMedical.annualPension);

      final withMedical = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 10000,
        cityAverageMonthlySalary: 7500,
        medicalRate: 0.08,
      );
      // 7500 × 8% × 12 = 7200
      expect(withMedical.annualMedical, closeTo(7200, 1e-6));
      expect(withMedical.annualTotal, closeTo(25200, 1e-6));
    });

    test('负担率 = 年缴费 / 年收入', () {
      final r = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 10000,
        cityAverageMonthlySalary: 7500,
      );
      // 18000 / 120000 = 15%
      expect(r.burdenRate, closeTo(0.15, 1e-9));
    });

    test('口径说明包含年份、比例与档位', () {
      final r = NonEmployeeCalculator.flexibleEmployment(
        monthlyIncome: 10000,
        cityAverageMonthlySalary: 7500,
      );
      final note = r.caliberNote;
      expect(note, contains('2026'));
      expect(note, contains('20%'));
      expect(note, contains('8%'));
      expect(note, contains('12%'));
      expect(note, contains('无单位配缴'));
    });
  });

  group('城乡居民', () {
    test('医保个人 400 元/年，财政补助 700 元/年', () {
      final r = NonEmployeeCalculator.resident();

      expect(r.annualMedicalContribution, 400);
      expect(r.annualGovernmentSubsidy, 700);
      // 个人缴费合计不含财政补助
      expect(r.annualIndividualTotal, 400);
      expect(r.annualEmployerContribution, 0);
    });

    test('财政补助占筹资 63.6%', () {
      final r = NonEmployeeCalculator.resident();
      // 700 / 1100 = 0.6363...
      expect(r.policy.subsidyShare, closeTo(700 / 1100, 1e-9));
    });

    test('居民养老按当地档次，不设默认值', () {
      final noPension = NonEmployeeCalculator.resident();
      expect(noPension.annualPensionContribution, 0);

      final withPension = NonEmployeeCalculator.resident(
        pensionAnnual: 500,
        pensionTierNote: '当地第三档',
      );
      expect(withPension.annualPensionContribution, 500);
      expect(withPension.annualIndividualTotal, 900);
      expect(withPension.pensionTierNote, '当地第三档');
    });

    test('口径说明披露财政补助不由个人承担', () {
      final note = NonEmployeeCalculator.resident().caliberNote;
      expect(note, contains('2025'));
      expect(note, contains('400'));
      expect(note, contains('700'));
      expect(note, contains('不由个人承担'));
    });
  });

  group('经营所得个税', () {
    test('五级超额累进的边界值', () {
      // 3 万：5% → 1500
      expect(BusinessIncomeTaxCalculator.taxOn(30000), closeTo(1500, 1e-6));
      // 9 万：10% − 1500 = 7500
      expect(BusinessIncomeTaxCalculator.taxOn(90000), closeTo(7500, 1e-6));
      // 30 万：20% − 10500 = 49500
      expect(BusinessIncomeTaxCalculator.taxOn(300000), closeTo(49500, 1e-6));
      // 50 万：30% − 40500 = 109500
      expect(BusinessIncomeTaxCalculator.taxOn(500000), closeTo(109500, 1e-6));
      // 100 万：35% − 65500 = 284500
      expect(BusinessIncomeTaxCalculator.taxOn(1000000), closeTo(284500, 1e-6));
    });

    test('零或负所得不缴税', () {
      expect(BusinessIncomeTaxCalculator.taxOn(0), 0);
      expect(BusinessIncomeTaxCalculator.taxOn(-1000), 0);
    });

    test('从收入推应纳税所得额：默认 6 万基本减除', () {
      final taxable = BusinessIncomeTaxCalculator.taxableIncomeFrom(
        annualRevenue: 200000,
        deductibleCosts: 50000,
      );
      // 200000 − 50000 − 60000 = 90000
      expect(taxable, 90000);
      // 90000 落在第二档：10% − 1500 = 7500
      expect(BusinessIncomeTaxCalculator.taxOn(taxable), closeTo(7500, 1e-6));
    });

    test('收入不足以覆盖扣除时所得额为 0', () {
      final taxable = BusinessIncomeTaxCalculator.taxableIncomeFrom(
        annualRevenue: 50000,
      );
      expect(taxable, 0);
      expect(BusinessIncomeTaxCalculator.taxOn(taxable), 0);
    });

    test('边际税率', () {
      expect(BusinessIncomeTaxCalculator.marginalRate(0), 0);
      expect(BusinessIncomeTaxCalculator.marginalRate(20000), 0.05);
      expect(BusinessIncomeTaxCalculator.marginalRate(200000), 0.20);
      expect(BusinessIncomeTaxCalculator.marginalRate(1000000), 0.35);
    });
  });

  group('政策时效元数据', () {
    test('灵活就业与居民政策都带口径年份与依据', () {
      expect(FlexibleEmploymentPolicy.current.effectiveYear, 2026);
      expect(FlexibleEmploymentPolicy.legalBasis, isNotEmpty);
      expect(ResidentPolicy.current.effectiveYear, 2025);
      expect(ResidentPolicy.current.legalBasis, isNotEmpty);
    });
  });
}
