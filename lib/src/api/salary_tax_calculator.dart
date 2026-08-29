/// 工资税负光谱计算器（纯本地、确定性计算）
///
/// 输入税前工资，输出三层"税负光谱"：
/// 1. 确定的税：个人所得税（国家累进公式）
/// 2. 强制缴纳：社保个人部分 + 公积金个人部分（从工资扣除，公积金可提取）
/// 3. 隐藏层：雇主为你缴纳的社保 + 公积金（从未到过你手里）
///
/// 原则：
/// - 所有公式与费率来自公开标准，不使用任何估算或假设
/// - 纯本地计算，数据永不离开设备
/// - 费率为各地公布口径的近似值，随政策调整，UI 需明示"以当地实际为准"
library;

/// 城市社保/公积金画像
///
/// 费率为各地公开公布口径（2024-2025 年度近似值）。
/// averageMonthlySalary 为该城市全口径平均工资，用于确定缴费基数上下限。
class CityProfile {
  final String name;

  /// 全口径平均工资（月），社保/公积金缴费基数 = clamp(工资, 下限, 3×平均)
  final double averageMonthlySalary;

  /// 缴费基数下限系数（通常为平均工资的 60%）
  final double baseFloorFactor;

  /// 最低工资标准（公积金缴费基数下限）
  final double minWage;

  // ---- 养老保险 ----
  final double pensionPersonalRate; // 个人，通常 8%
  final double pensionEmployerRate; // 单位，通常 16%

  // ---- 医疗保险 ----
  final double medicalPersonalRate; // 个人，通常 2%
  final double medicalPersonalFixed; // 个人固定额（如北京大病医疗 3 元/月）
  final double medicalEmployerRate; // 单位（含生育险合并后口径）

  // ---- 失业保险 ----
  final double unemploymentPersonalRate;
  final double unemploymentEmployerRate;

  // ---- 工伤保险（仅单位缴纳）----
  final double workInjuryEmployerRate; // 行业浮动，取常见档

  // ---- 住房公积金 ----
  final double defaultHousingFundRate; // 默认缴存比例（个人 = 单位）
  final double minHousingFundRate;
  final double maxHousingFundRate;

  const CityProfile({
    required this.name,
    required this.averageMonthlySalary,
    this.baseFloorFactor = 0.6,
    required this.minWage,
    this.pensionPersonalRate = 0.08,
    this.pensionEmployerRate = 0.16,
    this.medicalPersonalRate = 0.02,
    this.medicalPersonalFixed = 0,
    this.medicalEmployerRate = 0.09,
    this.unemploymentPersonalRate = 0.005,
    this.unemploymentEmployerRate = 0.005,
    this.workInjuryEmployerRate = 0.002,
    this.defaultHousingFundRate = 0.12,
    this.minHousingFundRate = 0.05,
    this.maxHousingFundRate = 0.12,
  });

  double get socialInsuranceBaseCap => averageMonthlySalary * 3;

  double get socialInsuranceBaseFloor => averageMonthlySalary * baseFloorFactor;

  /// 内置城市画像。费率为公开口径近似值，随政策调整。
  static const Map<String, CityProfile> builtIn = {
    'beijing': CityProfile(
      name: '北京',
      averageMonthlySalary: 11761,
      minWage: 2420,
      medicalPersonalFixed: 3,
      medicalEmployerRate: 0.098,
    ),
    'shanghai': CityProfile(
      name: '上海',
      averageMonthlySalary: 12183,
      minWage: 2690,
      medicalEmployerRate: 0.095,
      workInjuryEmployerRate: 0.0016,
      defaultHousingFundRate: 0.07,
      maxHousingFundRate: 0.07,
    ),
    'guangzhou': CityProfile(
      name: '广州',
      averageMonthlySalary: 10628,
      minWage: 2300,
      medicalEmployerRate: 0.055,
      unemploymentPersonalRate: 0.002,
      unemploymentEmployerRate: 0.0032,
    ),
    'shenzhen': CityProfile(
      name: '深圳',
      averageMonthlySalary: 12964,
      minWage: 2360,
      medicalEmployerRate: 0.052,
      unemploymentPersonalRate: 0.003,
      unemploymentEmployerRate: 0.007,
      workInjuryEmployerRate: 0.0014,
      defaultHousingFundRate: 0.05,
    ),
    'hangzhou': CityProfile(
      name: '杭州',
      averageMonthlySalary: 12470,
      minWage: 2490,
      medicalEmployerRate: 0.095,
      unemploymentPersonalRate: 0.005,
      unemploymentEmployerRate: 0.005,
    ),
    'chengdu': CityProfile(
      name: '成都',
      averageMonthlySalary: 9141,
      minWage: 2100,
      medicalEmployerRate: 0.077,
      unemploymentPersonalRate: 0.004,
      unemploymentEmployerRate: 0.006,
    ),
    'wuhan': CityProfile(
      name: '武汉',
      averageMonthlySalary: 9487,
      minWage: 2010,
      medicalEmployerRate: 0.08,
      unemploymentPersonalRate: 0.003,
      unemploymentEmployerRate: 0.007,
    ),
    'other': CityProfile(
      name: '其他城市',
      averageMonthlySalary: 8000,
      minWage: 2000,
    ),
  };

  static CityProfile byKey(String key) => builtIn[key] ?? builtIn['other']!;
}

/// 工资税负计算输入
class SalaryTaxInput {
  /// 税前月收入
  final double monthlyGross;

  final CityProfile city;

  /// 公积金缴存比例（个人 = 单位），须在城市的 [min, max] 区间内
  final double housingFundRate;

  /// 每月专项附加扣除合计（子女教育、住房贷款利息、赡养老人等），默认 0
  final double monthlySpecialAdditionalDeduction;

  SalaryTaxInput({
    required this.monthlyGross,
    CityProfile? city,
    double? housingFundRate,
    this.monthlySpecialAdditionalDeduction = 0,
  })  : city = city ?? CityProfile.byKey('other'),
        housingFundRate = _clampHousingFundRate(
            housingFundRate, city ?? CityProfile.byKey('other'));

  static double _clampHousingFundRate(double? rate, CityProfile city) {
    final r = rate ?? city.defaultHousingFundRate;
    return r.clamp(city.minHousingFundRate, city.maxHousingFundRate);
  }
}

/// 单条缴纳明细
class ContributionLine {
  final String label;
  final double monthly;
  final double annual;

  const ContributionLine({
    required this.label,
    required this.monthly,
    required this.annual,
  });
}

/// 税负光谱计算结果
class SalaryTaxBreakdown {
  final SalaryTaxInput input;

  /// 社保缴费基数（月，已按上下限钳制）
  final double socialInsuranceBase;

  /// 公积金缴费基数（月，已按上下限钳制）
  final double housingFundBase;

  // ---- 第一层：确定的税 ----
  final double annualPersonalIncomeTax;

  // ---- 第二层：强制缴纳（个人部分，从工资扣除）----
  final ContributionLine pensionPersonal;
  final ContributionLine medicalPersonal;
  final ContributionLine unemploymentPersonal;
  final ContributionLine housingFundPersonal;

  // ---- 第三层：隐藏层（单位缴纳，从未到过你手里）----
  final ContributionLine pensionEmployer;
  final ContributionLine medicalEmployer;
  final ContributionLine unemploymentEmployer;
  final ContributionLine workInjuryEmployer;
  final ContributionLine housingFundEmployer;

  const SalaryTaxBreakdown({
    required this.input,
    required this.socialInsuranceBase,
    required this.housingFundBase,
    required this.annualPersonalIncomeTax,
    required this.pensionPersonal,
    required this.medicalPersonal,
    required this.unemploymentPersonal,
    required this.housingFundPersonal,
    required this.pensionEmployer,
    required this.medicalEmployer,
    required this.unemploymentEmployer,
    required this.workInjuryEmployer,
    required this.housingFundEmployer,
  });

  double get annualGross => input.monthlyGross * 12;

  /// 第二层合计（个人缴纳）
  double get annualPersonalContributions =>
      pensionPersonal.annual +
      medicalPersonal.annual +
      unemploymentPersonal.annual +
      housingFundPersonal.annual;

  /// 个人社保部分（不含公积金，公积金性质是强制储蓄）
  double get annualPersonalSocialInsurance =>
      pensionPersonal.annual +
      medicalPersonal.annual +
      unemploymentPersonal.annual;

  /// 第三层合计（单位缴纳）= "你从未见过的钱"
  double get annualEmployerContributions =>
      pensionEmployer.annual +
      medicalEmployer.annual +
      unemploymentEmployer.annual +
      workInjuryEmployer.annual +
      housingFundEmployer.annual;

  /// 年度总负担 = 个税 + 个人缴纳 + 单位缴纳
  double get annualTotalBurden =>
      annualPersonalIncomeTax +
      annualPersonalContributions +
      annualEmployerContributions;

  /// 你的真实劳动报酬 = 税前工资 + 单位为你缴的部分
  double get annualTrueCompensation =>
      annualGross + annualEmployerContributions;

  /// 月到手工资 = 税前 - 个人缴纳 - 月均个税
  double get monthlyNet =>
      input.monthlyGross -
      (annualPersonalContributions / 12) -
      (annualPersonalIncomeTax / 12);

  /// 综合负担率 = 总负担 / 真实劳动报酬
  double get burdenRate => annualTrueCompensation == 0
      ? 0
      : annualTotalBurden / annualTrueCompensation;

  /// 税收自由日：一年中的第几天起，你不再"为负担打工"
  /// （总负担 ÷ 日均真实劳动报酬）
  int get taxFreedomDayOfYear => (burdenRate * 365).ceil().clamp(1, 365);

  /// 月均个税
  double get monthlyPersonalIncomeTax => annualPersonalIncomeTax / 12;
}

/// 工资税负光谱计算器
class SalaryTaxCalculator {
  const SalaryTaxCalculator();

  /// 个税累进税率表（综合所得，年度）
  /// [上限, 税率, 速算扣除数]
  static const List<(double, double, double)> _brackets = [
    (36000, 0.03, 0),
    (144000, 0.10, 2520),
    (300000, 0.20, 16920),
    (420000, 0.25, 31920),
    (660000, 0.30, 52920),
    (960000, 0.35, 85920),
    (double.infinity, 0.45, 181920),
  ];

  /// 年度基本减除费用（起征点）
  static const double annualBasicDeduction = 60000;

  /// 计算年度个人所得税
  double annualPersonalIncomeTax({
    required double annualGross,
    required double annualPersonalSocialInsurance,
    required double annualHousingFundPersonal,
    required double annualSpecialAdditionalDeduction,
  }) {
    final taxable = annualGross -
        annualPersonalSocialInsurance -
        annualHousingFundPersonal -
        annualBasicDeduction -
        annualSpecialAdditionalDeduction;
    if (taxable <= 0) return 0;

    for (final (cap, rate, quickDeduction) in _brackets) {
      if (taxable <= cap) return taxable * rate - quickDeduction;
    }
    return 0; // 不可达
  }

  /// 完整税负光谱计算
  SalaryTaxBreakdown calculate(SalaryTaxInput input) {
    final city = input.city;
    final gross = input.monthlyGross;

    // 缴费基数钳制
    final siBase =
        gross.clamp(city.socialInsuranceBaseFloor, city.socialInsuranceBaseCap);
    final hfBase = gross.clamp(city.minWage, city.socialInsuranceBaseCap);
    final hfRate = input.housingFundRate;

    ContributionLine line(String label, double monthly) =>
        ContributionLine(label: label, monthly: monthly, annual: monthly * 12);

    // 第二层：个人缴纳
    final pensionP = line('养老保险（个人 8%）', siBase * city.pensionPersonalRate);
    final medicalP = line('医疗保险（个人 2%）',
        siBase * city.medicalPersonalRate + city.medicalPersonalFixed);
    final unemploymentP =
        line('失业保险（个人）', siBase * city.unemploymentPersonalRate);
    final housingFundP = line('住房公积金（个人）', hfBase * hfRate);

    // 第三层：单位缴纳
    final pensionE = line('养老保险（单位）', siBase * city.pensionEmployerRate);
    final medicalE = line('医疗保险（单位）', siBase * city.medicalEmployerRate);
    final unemploymentE =
        line('失业保险（单位）', siBase * city.unemploymentEmployerRate);
    final workInjuryE = line('工伤保险（单位）', siBase * city.workInjuryEmployerRate);
    final housingFundE = line('住房公积金（单位）', hfBase * hfRate);

    final personalSI = pensionP.annual + medicalP.annual + unemploymentP.annual;

    final incomeTax = annualPersonalIncomeTax(
      annualGross: gross * 12,
      annualPersonalSocialInsurance: personalSI,
      annualHousingFundPersonal: housingFundP.annual,
      annualSpecialAdditionalDeduction:
          input.monthlySpecialAdditionalDeduction * 12,
    );

    return SalaryTaxBreakdown(
      input: input,
      socialInsuranceBase: siBase,
      housingFundBase: hfBase,
      annualPersonalIncomeTax: incomeTax,
      pensionPersonal: pensionP,
      medicalPersonal: medicalP,
      unemploymentPersonal: unemploymentP,
      housingFundPersonal: housingFundP,
      pensionEmployer: pensionE,
      medicalEmployer: medicalE,
      unemploymentEmployer: unemploymentE,
      workInjuryEmployer: workInjuryE,
      housingFundEmployer: housingFundE,
    );
  }
}
