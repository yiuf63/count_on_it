import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/salary_tax_calculator.dart';

void main() {
  const calculator = SalaryTaxCalculator();
  final beijing = CityProfile.byKey('beijing');

  group('个税累进税率表', () {
    double taxOf(double taxable) => calculator.annualPersonalIncomeTax(
          annualGross: taxable + 60000, // 让应纳税所得额恰好等于 taxable
          annualPersonalSocialInsurance: 0,
          annualHousingFundPersonal: 0,
          annualSpecialAdditionalDeduction: 0,
        );

    test('第 1 档：36,000 → 3%', () {
      expect(taxOf(36000), closeTo(1080, 0.01));
    });

    test('跨档连续：36,001 进入第 2 档', () {
      expect(taxOf(36001), closeTo(36001 * 0.10 - 2520, 0.01));
    });

    test('第 2 档上界：144,000 → 10%', () {
      expect(taxOf(144000), closeTo(144000 * 0.10 - 2520, 0.01));
    });

    test('最高档：960,001 → 45%', () {
      expect(taxOf(960001), closeTo(960001 * 0.45 - 181920, 0.01));
    });

    test('应纳税所得额 ≤ 0 时不纳税', () {
      expect(taxOf(0), 0);
      expect(taxOf(-10000), 0);
    });
  });

  group('完整光谱计算（北京，月薪 10,000，公积金 12%）', () {
    late SalaryTaxBreakdown r;

    setUp(() {
      r = calculator.calculate(SalaryTaxInput(
        monthlyGross: 10000,
        city: beijing,
      ));
    });

    test('缴费基数在上下限之间时等于工资', () {
      expect(r.socialInsuranceBase, 10000);
      expect(r.housingFundBase, 10000);
    });

    test('个税按公式：应纳税所得额 32,964 × 3%', () {
      // 120,000 - 12,636(个人社保) - 14,400(公积金) - 60,000(起征) = 32,964
      expect(r.annualPersonalIncomeTax, closeTo(32964 * 0.03, 0.01));
    });

    test('个人社保 = 养老8% + 医疗2%+3元 + 失业0.5%', () {
      expect(r.pensionPersonal.monthly, closeTo(800, 0.01));
      expect(r.medicalPersonal.monthly, closeTo(203, 0.01));
      expect(r.unemploymentPersonal.monthly, closeTo(50, 0.01));
      expect(r.annualPersonalSocialInsurance, closeTo(12636, 0.01));
    });

    test('隐藏层（单位缴纳）：养老16% + 医疗9.8% + 失业0.5% + 工伤0.2%', () {
      expect(r.pensionEmployer.monthly, closeTo(1600, 0.01));
      expect(r.medicalEmployer.monthly, closeTo(980, 0.01));
      expect(r.unemploymentEmployer.monthly, closeTo(50, 0.01));
      expect(r.workInjuryEmployer.monthly, closeTo(20, 0.01));
      expect(r.housingFundEmployer.monthly, closeTo(1200, 0.01));
      expect(r.annualEmployerContributions, closeTo(46200, 0.01));
    });

    test('真实劳动报酬 = 税前工资 + 单位缴纳', () {
      expect(r.annualTrueCompensation, closeTo(120000 + 46200, 0.01));
    });

    test('年度总负担 = 个税 + 个人缴纳 + 单位缴纳', () {
      expect(
        r.annualTotalBurden,
        closeTo(988.92 + 27036 + 46200, 0.01),
      );
    });

    test('到手工资 = 税前 - 个人缴纳 - 月均个税', () {
      expect(
        r.monthlyNet,
        closeTo(10000 - 27036 / 12 - 988.92 / 12, 0.01),
      );
    });

    test('隐藏层通常大于个税本身', () {
      expect(r.annualEmployerContributions,
          greaterThan(r.annualPersonalIncomeTax));
    });

    test('税收自由日在一年之内', () {
      expect(r.taxFreedomDayOfYear, inInclusiveRange(1, 365));
    });
  });

  group('缴费基数上下限钳制', () {
    test('低工资按 60% 平均工资托底（北京）', () {
      final r = calculator.calculate(SalaryTaxInput(
        monthlyGross: 3000,
        city: beijing,
      ));
      expect(r.socialInsuranceBase, closeTo(11761 * 0.6, 0.01));
    });

    test('高工资按 3 倍平均工资封顶（北京）', () {
      final r = calculator.calculate(SalaryTaxInput(
        monthlyGross: 50000,
        city: beijing,
      ));
      expect(r.socialInsuranceBase, closeTo(11761 * 3, 0.01));
    });

    test('公积金基数下限为最低工资', () {
      final r = calculator.calculate(SalaryTaxInput(
        monthlyGross: 1000,
        city: beijing,
      ));
      expect(r.housingFundBase, beijing.minWage);
    });
  });

  group('公积金比例', () {
    test('超出城市上限时钳制到上限', () {
      final input = SalaryTaxInput(
        monthlyGross: 10000,
        city: beijing,
        housingFundRate: 0.20,
      );
      expect(input.housingFundRate, beijing.maxHousingFundRate);
    });

    test('低于城市下限时钳制到下限', () {
      final input = SalaryTaxInput(
        monthlyGross: 10000,
        city: beijing,
        housingFundRate: 0.01,
      );
      expect(input.housingFundRate, beijing.minHousingFundRate);
    });

    test('上海默认公积金比例为 7%', () {
      final shanghai = CityProfile.byKey('shanghai');
      expect(shanghai.defaultHousingFundRate, 0.07);
    });
  });

  group('专项附加扣除', () {
    test('扣除可降低应纳税所得额', () {
      final without = calculator.calculate(SalaryTaxInput(
        monthlyGross: 10000,
        city: beijing,
      ));
      final withDeduction = calculator.calculate(SalaryTaxInput(
        monthlyGross: 10000,
        city: beijing,
        monthlySpecialAdditionalDeduction: 2000,
      ));
      expect(withDeduction.annualPersonalIncomeTax,
          lessThan(without.annualPersonalIncomeTax));
      // 32,964 - 24,000 = 8,964 × 3%
      expect(withDeduction.annualPersonalIncomeTax, closeTo(8964 * 0.03, 0.01));
    });
  });

  group('边界情况', () {
    test('零收入不产生 NaN', () {
      final r =
          calculator.calculate(SalaryTaxInput(monthlyGross: 0, city: beijing));
      expect(r.annualPersonalIncomeTax, 0);
      expect(r.burdenRate, isNotNaN);
      expect(r.monthlyNet, isNotNaN);
    });

    test('未知城市回退到默认画像', () {
      expect(CityProfile.byKey('atlantis').name, '其他城市');
    });
  });
}
