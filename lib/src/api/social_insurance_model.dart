/// 非「单位职工」身份的社保与个税模型。
///
/// ## 为什么需要单独一套
///
/// [SalaryTaxCalculator] 建模的是「单位职工 + 五险一金 + 工资薪金」这一种情形：
/// 单位和个人各承担一部分、公积金有单位配缴、个税按综合所得年度汇算。
///
/// 但中国有大量人不是这个身份：
///
/// - **灵活就业人员**（个体经营、非全日制、网约车/外卖等新就业形态）：
///   以个人身份参加企业职工基本养老保险，**缴费比例 20% 全部由个人承担**
///   （其中 8% 进个人账户、12% 进统筹基金），缴费基数在当地全口径城镇单位
///   就业人员平均工资的 60%~300% 之间自选。**没有单位配缴**，
///   所以「隐藏层」在这里是 0 —— 这不是少了什么，而是身份本身没有这一层。
/// - **城乡居民**：居民医保按年定额缴费（2025 年度个人缴费 400 元/年），
///   居民养老保险按当地公布的档次年缴。既没有缴费基数概念，也没有单位配缴。
///
/// 用单位职工模型去算这两类人，会把「单位缴纳」那一栏凭空造出来，
/// 也会把基数钳制在错误的区间上。宁可分开建模。
///
/// ## 口径与时效
///
/// - 灵活就业养老 20%（12% 统筹 + 8% 个人账户）、基数 60%~300%：
///   人社部公开口径，全国统一规则，各地基数不同。
/// - 灵活就业职工医保：**各地比例差异大**（常见 7%~10%，部分城市不建个人账户），
///   因此不给固定默认值，由调用方按当地公布比例传入；不传则不计。
/// - 居民医保个人缴费 400 元/年（2025 年度）、财政补助 700 元/年：
///   国家医保局 财政部 国家税务总局《关于做好 2025 年城乡居民基本医疗保障
///   有关工作的通知》（医保发〔2025〕22 号）口径，各省不得低于。
/// - 经营所得五级超额累进 5%~35%：《个人所得税法》经营所得税率表。
///
/// 这些数字**每年都可能调整**，所以全部放在带 `effectiveYear` 的常量对象里，
/// 界面必须展示口径年份。
library;

/// 参保身份。
enum InsuranceIdentity {
  /// 单位职工（由 [SalaryTaxCalculator] 处理，此处仅作标识）。
  employee(label: '单位职工'),

  /// 灵活就业人员（个人身份参加企业职工基本养老保险）。
  flexibleEmployment(label: '灵活就业'),

  /// 城乡居民（居民养老 + 居民医保）。
  resident(label: '城乡居民');

  const InsuranceIdentity({required this.label});

  final String label;
}

// ---------------------------------------------------------------------------
// 灵活就业
// ---------------------------------------------------------------------------

/// 灵活就业社保缴费政策口径。
///
/// 全部为**全国统一规则**（基数上下限取决于当地社平工资，见调用方传入的城市画像）。
class FlexibleEmploymentPolicy {
  const FlexibleEmploymentPolicy({
    required this.effectiveYear,
    required this.pensionRate,
    required this.personalAccountRate,
    required this.baseTierMin,
    required this.baseTierMax,
  });

  /// 2026 年口径（人社部公开规则，全国统一）。
  static const FlexibleEmploymentPolicy current = FlexibleEmploymentPolicy(
    effectiveYear: 2026,
    pensionRate: 0.20,
    personalAccountRate: 0.08,
    baseTierMin: 0.6,
    baseTierMax: 3.0,
  );

  /// 口径年份，界面必须展示。
  final int effectiveYear;

  /// 养老保险缴费比例：20%（全部由个人承担）。
  final double pensionRate;

  /// 其中记入个人账户的比例：8%。其余 12% 进统筹基金。
  ///
  /// 这个区分对用户有意义：个人账户的钱是可继承的个人资产，
  /// 统筹部分才是真正的「交给社会」。
  final double personalAccountRate;

  /// 缴费基数下限系数（当地社平工资的 60%）。
  final double baseTierMin;

  /// 缴费基数上限系数（300%）。
  final double baseTierMax;

  /// 进入统筹基金的比例 = 20% − 8% = 12%。
  double get pooledRate => pensionRate - personalAccountRate;

  /// 法规依据说明。
  static const String legalBasis = '人社部：灵活就业人员以个人身份参加企业职工基本养老保险，缴费基数在'
      '当地全口径城镇单位就业人员平均工资的 60%~300% 之间选择，缴费比例 20%'
      '（其中 8% 记入个人账户，12% 记入统筹基金）';
}

/// 灵活就业社保计算结果。
class FlexibleEmploymentBreakdown {
  const FlexibleEmploymentBreakdown({
    required this.monthlyIncome,
    required this.baseTier,
    required this.cappedBase,
    required this.baseFloor,
    required this.baseCap,
    required this.policy,
    required this.annualPension,
    required this.annualPersonalAccount,
    required this.annualPooled,
    required this.annualMedical,
    required this.medicalRateUsed,
  });

  /// 月收入（用户输入的实际收入，仅用于展示负担率）。
  final double monthlyIncome;

  /// 用户选择的缴费基数档位（0.6 ~ 3.0）。
  final double baseTier;

  /// 实际缴费基数（月）。
  final double cappedBase;

  /// 当地基数下限、上限（用于界面说明"为什么是这个数"）。
  final double baseFloor;
  final double baseCap;

  final FlexibleEmploymentPolicy policy;

  /// 年养老缴费 = 基数 × 20% × 12。
  final double annualPension;

  /// 其中个人账户部分 = 基数 × 8% × 12（可继承的个人资产）。
  final double annualPersonalAccount;

  /// 其中统筹部分 = 基数 × 12% × 12（交给社会统筹）。
  final double annualPooled;

  /// 年医保缴费（未传比例时为 0）。
  final double annualMedical;

  /// 实际使用的医保比例（0 表示未计入）。
  final double medicalRateUsed;

  /// 月缴费合计。
  double get monthlyTotal => (annualPension + annualMedical) / 12;

  /// 年缴费合计。
  double get annualTotal => annualPension + annualMedical;

  /// 占年收入比例。
  double get burdenRate =>
      monthlyIncome <= 0 ? 0 : annualTotal / (monthlyIncome * 12);

  /// 是否有单位配缴（灵活就业没有，恒为 0）。
  ///
  /// 保留这个显式 getter 而不是直接写 0，是为了让"隐藏层为 0"这件事
  /// 在代码里可见，避免以后有人套用职工模型时把它漏掉。
  double get annualEmployerContribution => 0;

  /// 口径说明，可直接展示。
  String get caliberNote =>
      '按 ${policy.effectiveYear} 年灵活就业口径：养老 ${(policy.pensionRate * 100).toStringAsFixed(0)}%'
      '（个人账户 ${(policy.personalAccountRate * 100).toStringAsFixed(0)}% '
      '+ 统筹 ${(policy.pooledRate * 100).toStringAsFixed(0)}%），'
      '基数取当地社平工资的 ${(baseTier * 100).toStringAsFixed(0)}%'
      '（区间 ${(policy.baseTierMin * 100).toStringAsFixed(0)}%~'
      '${(policy.baseTierMax * 100).toStringAsFixed(0)}%）；'
      '无单位配缴';
}

// ---------------------------------------------------------------------------
// 城乡居民
// ---------------------------------------------------------------------------

/// 城乡居民社保政策口径。
class ResidentPolicy {
  const ResidentPolicy({
    required this.effectiveYear,
    required this.medicalIndividualAnnual,
    required this.medicalGovernmentSubsidyAnnual,
    required this.legalBasis,
  });

  /// 2025 年度口径（医保发〔2025〕22 号）。
  static const ResidentPolicy current = ResidentPolicy(
    effectiveYear: 2025,
    medicalIndividualAnnual: 400,
    medicalGovernmentSubsidyAnnual: 700,
    legalBasis: '国家医保局 财政部 国家税务总局《关于做好 2025 年城乡居民'
        '基本医疗保障有关工作的通知》（医保发〔2025〕22 号）：'
        '居民医保个人缴费标准每人每年不低于 400 元，'
        '人均财政补助标准每人每年不低于 700 元',
  );

  final int effectiveYear;

  /// 居民医保个人缴费（元/年）：400。
  final double medicalIndividualAnnual;

  /// 人均财政补助（元/年）：700。**不是用户掏的钱**，单独展示。
  final double medicalGovernmentSubsidyAnnual;

  final String legalBasis;

  /// 财政补助占筹资总额的比例（帮助用户理解"个人交小头、国家补大头"）。
  double get subsidyShare =>
      medicalGovernmentSubsidyAnnual /
      (medicalIndividualAnnual + medicalGovernmentSubsidyAnnual);
}

/// 城乡居民社保计算结果。
class ResidentBreakdown {
  const ResidentBreakdown({
    required this.policy,
    required this.annualPensionContribution,
    required this.pensionTierNote,
    required this.annualMedicalContribution,
  });

  final ResidentPolicy policy;

  /// 居民养老保险年缴费（按当地公布档次自选）。
  final double annualPensionContribution;

  /// 养老保险档次说明（各地档次不同，不猜具体数字）。
  final String? pensionTierNote;

  /// 居民医保个人缴费年额。
  final double annualMedicalContribution;

  /// 个人年缴费合计（不含财政补助）。
  double get annualIndividualTotal =>
      annualPensionContribution + annualMedicalContribution;

  /// 财政补助（**不是个人负担**，只用于展示"国家补了多少"）。
  double get annualGovernmentSubsidy => policy.medicalGovernmentSubsidyAnnual;

  /// 无单位配缴。
  double get annualEmployerContribution => 0;

  /// 口径说明。
  String get caliberNote => '按 ${policy.effectiveYear} 年度城乡居民口径：'
      '居民医保个人缴费 ${policy.medicalIndividualAnnual.toStringAsFixed(0)} 元/年，'
      '财政补助 ${policy.medicalGovernmentSubsidyAnnual.toStringAsFixed(0)} 元/年'
      '（补助占筹资 '
      '${(policy.subsidyShare * 100).toStringAsFixed(0)}%，不由个人承担）；'
      '居民养老保险按当地公布档次缴纳';
}

// ---------------------------------------------------------------------------
// 经营所得个税（灵活就业常见所得类型）
// ---------------------------------------------------------------------------

/// 经营所得个人所得税（年度五级超额累进）。
///
/// 依据《个人所得税法》经营所得税率表：
/// 不超过 3 万 5%、3~9 万 10%、9~30 万 20%、30~50 万 30%、超过 50 万 35%。
///
/// 注意：这只是经营所得一种。灵活就业收入也可能是劳务报酬
/// （预扣 20%/30%/40%，年度并入综合所得汇算）或工资薪金，
/// 税负差别很大，所以本类不猜所得类型，由调用方明确传入。
class BusinessIncomeTaxCalculator {
  const BusinessIncomeTaxCalculator._();

  /// [上限, 税率, 速算扣除数]
  static const List<(double, double, double)> brackets = [
    (30000, 0.05, 0),
    (90000, 0.10, 1500),
    (300000, 0.20, 10500),
    (500000, 0.30, 40500),
    (double.infinity, 0.35, 65500),
  ];

  /// 经营所得的年度应纳税所得额 = 收入总额 − 成本 − 费用 − 损失 − 允许扣除项目。
  ///
  /// 本方法不猜扣除额：调用方必须传入 [taxableIncome]（可先用
  /// [taxableIncomeFrom] 按用户输入的扣除项估算）。
  static double taxOn(double taxableIncome) {
    if (taxableIncome <= 0) return 0;
    for (final (cap, rate, quickDeduction) in brackets) {
      if (taxableIncome <= cap) return taxableIncome * rate - quickDeduction;
    }
    return 0; // 不可达
  }

  /// 从收入与可扣除成本费用推出应纳税所得额。
  static double taxableIncomeFrom({
    required double annualRevenue,
    double deductibleCosts = 0,
    double deductibleBasic = 60000,
  }) {
    final taxable = annualRevenue - deductibleCosts - deductibleBasic;
    return taxable > 0 ? taxable : 0;
  }

  /// 适用税率（用于展示"你的边际税率是 X%"）。
  static double marginalRate(double taxableIncome) {
    if (taxableIncome <= 0) return 0;
    for (final (cap, rate, _) in brackets) {
      if (taxableIncome <= cap) return rate;
    }
    return 0.35;
  }
}

// ---------------------------------------------------------------------------
// 统一入口
// ---------------------------------------------------------------------------

/// 非单位职工身份的计算入口。
class NonEmployeeCalculator {
  const NonEmployeeCalculator._();

  /// 灵活就业社保计算。
  ///
  /// [baseTier] 为缴费基数档位（当地社平工资的倍数，0.6~3.0），
  /// 会被钳制到 [FlexibleEmploymentPolicy.current] 的区间内。
  ///
  /// [cityAverageMonthlySalary] 必须传当地全口径城镇单位就业人员月平均工资，
  /// 不能传全国平均数——基数上下限就是按它算的。
  ///
  /// [medicalRate] 为当地灵活就业职工医保缴费比例。**不给默认值**：
  /// 各地从 7% 到 10% 不等，部分城市不建个人账户，猜一个默认值
  /// 会让用户看到一个来源不明的数字。传 null 表示本次不计医保。
  static FlexibleEmploymentBreakdown flexibleEmployment({
    required double monthlyIncome,
    required double cityAverageMonthlySalary,
    double baseTier = 1.0,
    double? medicalRate,
    FlexibleEmploymentPolicy policy = FlexibleEmploymentPolicy.current,
  }) {
    final tier = baseTier.clamp(policy.baseTierMin, policy.baseTierMax);
    final floor = cityAverageMonthlySalary * policy.baseTierMin;
    final cap = cityAverageMonthlySalary * policy.baseTierMax;
    final base = (cityAverageMonthlySalary * tier).clamp(floor, cap);

    final annualPension = base * policy.pensionRate * 12;
    final annualPersonalAccount = base * policy.personalAccountRate * 12;
    final annualPooled = base * policy.pooledRate * 12;
    final effectiveMedicalRate =
        medicalRate == null ? 0.0 : medicalRate.clamp(0.0, 1.0);
    final annualMedical = base * effectiveMedicalRate * 12;

    return FlexibleEmploymentBreakdown(
      monthlyIncome: monthlyIncome,
      baseTier: tier,
      cappedBase: base,
      baseFloor: floor,
      baseCap: cap,
      policy: policy,
      annualPension: annualPension,
      annualPersonalAccount: annualPersonalAccount,
      annualPooled: annualPooled,
      annualMedical: annualMedical,
      medicalRateUsed: effectiveMedicalRate,
    );
  }

  /// 城乡居民社保计算。
  ///
  /// [pensionAnnual] 为当地居民养老保险所选档次的年缴费额；
  /// 各地档次从 100 元到数千元不等，**不设默认值**，不传则只计医保。
  static ResidentBreakdown resident({
    double pensionAnnual = 0,
    String? pensionTierNote,
    ResidentPolicy policy = ResidentPolicy.current,
  }) {
    return ResidentBreakdown(
      policy: policy,
      annualPensionContribution: pensionAnnual < 0 ? 0 : pensionAnnual,
      pensionTierNote: pensionTierNote,
      annualMedicalContribution: policy.medicalIndividualAnnual,
    );
  }
}
