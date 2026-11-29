/// 统一税务台账：纳税足迹的**唯一**取数入口。
///
/// ## 为什么需要这一层
///
/// 在这个文件之前，页面各处各算各的：
/// `tax_footprint_view` 用 `fold(s + r.vatAmount)`，`tax_counter_view` 用它自己的一份，
/// `app_view_model` 再用一份，`share_card` 又只认工资侧。
/// 结果有三个后果：
///
/// 1. **口径不一致** —— 有人在算增值税，有人在算"增值税+消费税"，
///    同一批数据在两处显示不同数字；
/// 2. **税种丢失** —— [TaxRecord] 里已经算出的消费税、附加税在某些求和里被跳过；
/// 3. **证据等级混淆** —— 票面真值、工资推定、账单估算被加进同一个数，
///    用户看到"你贡献了 ¥X"却不知道其中多少是真凭据、多少是猜的。
///
/// 现在把取数收进 [TaxLedger]：所有对外的"税额合计"都必须经过它，
/// 并且每个子项都带 [TaxEvidence] 证据等级，界面可以如实分栏展示。
///
/// ## 证据等级
///
/// - [TaxEvidence.invoiceFace]：票面真值（发票二维码/电子发票文本），零估算
/// - [TaxEvidence.userDeclared]：用户申报（工资公式、直接税录入），依据用户输入
/// - [TaxEvidence.estimated]：模型估算（账单/小票推算），必须标区间且不入真值表
///
/// 三者累加时必须分开展示，不得混成一个"贡献总额"了事。
library;

import 'database_service.dart';
import 'direct_tax.dart';
import 'salary_tax_calculator.dart';
import 'social_insurance_model.dart';

/// 证据等级：决定一个税额数字有多可信。
enum TaxEvidence {
  /// 票面真值：来自发票面额，可直接引用。
  invoiceFace(
    label: '票面真值',
    description: '来自发票票面，可直接引用',
  ),

  /// 用户申报：用户输入 + 法定公式推导，依据可追溯但非凭据。
  userDeclared(
    label: '用户申报',
    description: '按用户输入与法定公式推导，非凭据',
  ),

  /// 模型估算：只能以区间呈现，不得写入真值统计。
  estimated(
    label: '估算',
    description: '模型按税率区间推算，仅作参考',
  );

  const TaxEvidence({required this.label, required this.description});

  final String label;
  final String description;

  /// 可信度排序：数值越小越可信。
  int get rank => index;
}

/// 税种分类：决定一个金额"是哪一种税"，用于分组展示与口径核对。
enum TaxKind {
  vat(label: '增值税'),
  consumptionTax(label: '消费税'),
  surcharge(label: '附加税'),
  personalIncomeTax(label: '个人所得税'),
  socialInsurance(label: '社会保险'),
  housingFund(label: '住房公积金'),
  propertyTax(label: '房产税'),
  vehiclePurchaseTax(label: '车辆购置税'),
  vehicleVesselTax(label: '车船税'),
  deedTax(label: '契税'),
  stampDuty(label: '印花税'),
  landUseTax(label: '城镇土地使用税'),
  other(label: '其他税种');

  const TaxKind({required this.label});

  final String label;

  /// 是否属于间接税（可转嫁，最终由消费者承担）。
  bool get isIndirect => switch (this) {
        TaxKind.vat || TaxKind.consumptionTax || TaxKind.surcharge => true,
        _ => false,
      };

  /// 是否属于直接税（纳税人自己承担，不可转嫁）。
  bool get isDirect =>
      !isIndirect &&
      this != TaxKind.socialInsurance &&
      this != TaxKind.housingFund;
}

/// 台账中的一条金额条目（最小粒度，整数分）。
class TaxLedgerEntry {
  const TaxLedgerEntry({
    required this.kind,
    required this.evidence,
    required this.amountCents,
    required this.label,
    this.occurredAt,
    this.source,
  });

  final TaxKind kind;
  final TaxEvidence evidence;

  /// 金额，单位分。负数表示冲减（如红字发票），目前一律非负。
  final int amountCents;

  /// 展示用标签，例如"发票 #12 · 海底捞"或"个人所得税（工资侧）"。
  final String label;

  /// 发生时间，用于按年/按月过滤。为 null 表示不参与时间过滤。
  final DateTime? occurredAt;

  /// 依据说明，例如"票面税额"、"车辆购置税法第十条"。
  final String? source;

  /// 金额（元），仅供展示。
  double get amountYuan => amountCents / 100;

  /// 金额文本，例如 `26548.67`。
  String get amountYuanText {
    final sign = amountCents < 0 ? '-' : '';
    final abs = amountCents.abs();
    return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }

  TaxLedgerEntry copyWith({
    TaxKind? kind,
    TaxEvidence? evidence,
    int? amountCents,
    String? label,
    DateTime? occurredAt,
    String? source,
  }) {
    return TaxLedgerEntry(
      kind: kind ?? this.kind,
      evidence: evidence ?? this.evidence,
      amountCents: amountCents ?? this.amountCents,
      label: label ?? this.label,
      occurredAt: occurredAt ?? this.occurredAt,
      source: source ?? this.source,
    );
  }
}

/// 按某一维度分组后的汇总。
class TaxLedgerGroup {
  const TaxLedgerGroup({
    required this.label,
    required this.amountCents,
    required this.count,
  });

  final String label;
  final int amountCents;
  final int count;

  double get amountYuan => amountCents / 100;

  String get amountYuanText => TaxLedgerSummary.yuanText(amountCents);
}

/// 台账汇总结果。
///
/// 关键设计：**总额永远拆开给**。调用方拿不到一个混着三种证据等级的"总额"，
/// 必须显式选择要展示哪一栏，避免界面回到"一个数糊住一切"的老路。
class TaxLedgerSummary {
  const TaxLedgerSummary({
    required this.entries,
    required this.byKind,
    required this.byEvidence,
  });

  static const TaxLedgerSummary empty = TaxLedgerSummary(
    entries: <TaxLedgerEntry>[],
    byKind: <TaxKind, TaxLedgerGroup>{},
    byEvidence: <TaxEvidence, TaxLedgerGroup>{},
  );

  final List<TaxLedgerEntry> entries;
  final Map<TaxKind, TaxLedgerGroup> byKind;
  final Map<TaxEvidence, TaxLedgerGroup> byEvidence;

  /// 指定证据等级的合计（分）。
  int centsOf(TaxEvidence evidence) => byEvidence[evidence]?.amountCents ?? 0;

  /// 指定税种的合计（分）。
  int centsOfKind(TaxKind kind) => byKind[kind]?.amountCents ?? 0;

  /// 票面真值合计（分）—— 应该被当作"确定的事实"引用。
  int get invoiceFaceCents => centsOf(TaxEvidence.invoiceFace);

  /// 用户申报合计（分）。
  int get userDeclaredCents => centsOf(TaxEvidence.userDeclared);

  /// 估算合计（分）—— 不得与上面两项相加成一个"总额"。
  int get estimatedCents => centsOf(TaxEvidence.estimated);

  /// 间接税合计（分），含三种证据等级；界面分栏时用 [centsOf]。
  int get indirectCents => byKind.entries
      .where((e) => e.key.isIndirect)
      .fold<int>(0, (sum, e) => sum + e.value.amountCents);

  /// 直接税合计（分）。
  int get directCents => byKind.entries
      .where((e) => e.key.isDirect)
      .fold<int>(0, (sum, e) => sum + e.value.amountCents);

  /// 社保与公积金合计（分）。
  int get socialCents => byKind.entries
      .where((e) =>
          e.key == TaxKind.socialInsurance || e.key == TaxKind.housingFund)
      .fold<int>(0, (sum, e) => sum + e.value.amountCents);

  /// 是否完全没有数据。
  bool get isEmpty => entries.isEmpty;

  /// 元文本（两位小数）。
  static String yuanText(int cents) {
    final sign = cents < 0 ? '-' : '';
    final abs = cents.abs();
    return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }
}

/// 把各种数据源汇成统一台账。
///
/// 所有方法都是纯函数：不读数据库、不发网络请求，输入什么算什么，便于单测。
class TaxLedger {
  const TaxLedger._();

  /// 元 → 分，四舍五入（half away from zero）。
  ///
  /// 上游有大量 double（票面金额、工资计算），进入台账前统一转成整数分，
  /// 避免下游求和出现浮点漂移。
  static int yuanToCents(double yuan) {
    if (yuan.isNaN || yuan.isInfinite) return 0;
    return (yuan * 100).round();
  }

  /// 从发票/消费记录（[TaxRecord]）构建条目。
  ///
  /// 每条 [TaxRecord] 会展开成最多三条 [TaxLedgerEntry]：
  /// 增值税、消费税、附加税。这样界面可以按税种分组，
  /// 也避免了"一个 record 只算增值税"的历史口径问题。
  ///
  /// [evidence] 缺省为票面真值；账单/小票推算出来的记录应显式传
  /// [TaxEvidence.estimated]。
  static List<TaxLedgerEntry> fromRecords(
    List<TaxRecord> records, {
    TaxEvidence evidence = TaxEvidence.invoiceFace,
    int? year,
  }) {
    final entries = <TaxLedgerEntry>[];
    for (final record in records) {
      if (year != null && record.dateTime.year != year) continue;

      final label = record.merchantName?.trim().isNotEmpty == true
          ? record.merchantName!.trim()
          : '未标注商户';
      final source = _recordSource(record);

      void add(TaxKind kind, double amount) {
        final cents = yuanToCents(amount);
        if (cents == 0) return;
        entries.add(TaxLedgerEntry(
          kind: kind,
          evidence: evidence,
          amountCents: cents,
          label: label,
          occurredAt: record.dateTime,
          source: source,
        ));
      }

      add(TaxKind.vat, record.vatAmount);
      add(TaxKind.consumptionTax, record.consumptionTaxAmount);
      add(TaxKind.surcharge, record.surchargeAmount);
    }
    return entries;
  }

  static String _recordSource(TaxRecord record) {
    if (record.taxId != null && record.taxId!.isNotEmpty) {
      return '发票票面 ${record.taxId}';
    }
    return '票面税额';
  }

  /// 从工资侧税负光谱构建条目。
  ///
  /// 全部标为 [TaxEvidence.userDeclared]：工资数字是用户输入的，
  /// 公式是法定的，但没有任何凭据能证明用户真的拿了这份工资。
  static List<TaxLedgerEntry> fromSalary(
    SalaryTaxBreakdown breakdown, {
    int? year,
  }) {
    final occurredAt = DateTime(year ?? DateTime.now().year, 12, 31);
    final entries = <TaxLedgerEntry>[];

    void add(TaxKind kind, double amount, String label, String source) {
      final cents = yuanToCents(amount);
      if (cents == 0) return;
      entries.add(TaxLedgerEntry(
        kind: kind,
        evidence: TaxEvidence.userDeclared,
        amountCents: cents,
        label: label,
        occurredAt: occurredAt,
        source: source,
      ));
    }

    add(
      TaxKind.personalIncomeTax,
      breakdown.annualPersonalIncomeTax,
      '个人所得税',
      '综合所得年度累进税率表',
    );
    add(
      TaxKind.socialInsurance,
      breakdown.annualPersonalSocialInsurance,
      '社保（个人缴纳）',
      '养老 + 医疗 + 失业，个人缴纳部分',
    );
    add(
      TaxKind.housingFund,
      breakdown.housingFundPersonal.annual,
      '住房公积金（个人）',
      '强制储蓄性质，非税',
    );
    // 单位缴纳部分：从未到过用户手里，但确实是用户的劳动对价的一部分。
    add(
      TaxKind.socialInsurance,
      breakdown.annualEmployerContributions -
          breakdown.housingFundEmployer.annual,
      '社保（单位缴纳）',
      '养老 + 医疗 + 失业 + 工伤，单位缴纳部分',
    );
    add(
      TaxKind.housingFund,
      breakdown.housingFundEmployer.annual,
      '住房公积金（单位）',
      '强制储蓄性质，非税',
    );

    return entries;
  }

  /// 从用户申报的直接税条目构建台账条目。
  ///
  /// 直接税条目的 [DirectTaxEntry.amountCents] 已经是整数分，直接透传。
  static List<TaxLedgerEntry> fromDirectTax(
    List<DirectTaxEntry> directEntries, {
    int? year,
  }) {
    final entries = <TaxLedgerEntry>[];
    for (final entry in directEntries) {
      if (year != null && entry.paidAt.year != year) continue;
      entries.add(TaxLedgerEntry(
        kind: _mapDirectKind(entry.kind),
        evidence: TaxEvidence.userDeclared,
        amountCents: entry.amountCents,
        label: entry.note?.trim().isNotEmpty == true
            ? entry.note!.trim()
            : entry.kind.label,
        occurredAt: entry.paidAt,
        source: entry.sourceUrl ?? '用户申报',
      ));
    }
    return entries;
  }

  /// 从灵活就业社保结果构建条目。
  ///
  /// 关键区别：灵活就业**没有单位配缴**，所以只产生「个人缴纳」条目，
  /// 不会凭空造出隐藏层。统筹部分与个人账户分开列，
  /// 因为个人账户是可继承的个人资产，统筹才是真正交给社会的部分。
  static List<TaxLedgerEntry> fromFlexibleEmployment(
    FlexibleEmploymentBreakdown breakdown, {
    int? year,
  }) {
    final occurredAt = DateTime(year ?? DateTime.now().year, 12, 31);
    final entries = <TaxLedgerEntry>[];

    void add(TaxKind kind, double amount, String label, String source) {
      final cents = yuanToCents(amount);
      if (cents == 0) return;
      entries.add(TaxLedgerEntry(
        kind: kind,
        evidence: TaxEvidence.userDeclared,
        amountCents: cents,
        label: label,
        occurredAt: occurredAt,
        source: source,
      ));
    }

    add(
      TaxKind.socialInsurance,
      breakdown.annualPooled,
      '养老保险（统筹部分）',
      '灵活就业 ${(breakdown.policy.pensionRate * 100).toStringAsFixed(0)}% 中'
          '统筹 ${(breakdown.policy.pooledRate * 100).toStringAsFixed(0)}%',
    );
    add(
      TaxKind.socialInsurance,
      breakdown.annualMedical,
      '职工医保（个人缴纳）',
      '灵活就业职工医保，比例由当地公布',
    );
    return entries;
  }

  /// 从城乡居民社保结果构建条目。
  ///
  /// 只计个人缴费；财政补助不是用户掏的钱，不作为台账条目
  /// （界面可以单独展示「国家补了多少」，但那不是「你的贡献」）。
  static List<TaxLedgerEntry> fromResident(
    ResidentBreakdown breakdown, {
    int? year,
  }) {
    final occurredAt = DateTime(year ?? DateTime.now().year, 12, 31);
    final entries = <TaxLedgerEntry>[];

    void add(TaxKind kind, double amount, String label, String source) {
      final cents = yuanToCents(amount);
      if (cents == 0) return;
      entries.add(TaxLedgerEntry(
        kind: kind,
        evidence: TaxEvidence.userDeclared,
        amountCents: cents,
        label: label,
        occurredAt: occurredAt,
        source: source,
      ));
    }

    add(
      TaxKind.socialInsurance,
      breakdown.annualPensionContribution,
      '居民养老保险',
      breakdown.pensionTierNote ?? '按当地公布档次缴纳',
    );
    add(
      TaxKind.socialInsurance,
      breakdown.annualMedicalContribution,
      '城乡居民医保',
      '个人缴费 ${breakdown.policy.medicalIndividualAnnual.toStringAsFixed(0)} 元/年',
    );
    return entries;
  }

  static TaxKind _mapDirectKind(DirectTaxKind kind) => switch (kind) {
        DirectTaxKind.incomeTax => TaxKind.personalIncomeTax,
        DirectTaxKind.propertyTax => TaxKind.propertyTax,
        DirectTaxKind.vehiclePurchaseTax => TaxKind.vehiclePurchaseTax,
        DirectTaxKind.vehicleVesselTax => TaxKind.vehicleVesselTax,
        DirectTaxKind.deedTax => TaxKind.deedTax,
        DirectTaxKind.stampDuty => TaxKind.stampDuty,
        DirectTaxKind.landUseTax => TaxKind.landUseTax,
        DirectTaxKind.other => TaxKind.other,
      };

  /// 估算条目（账单/小票推算）的统一入口。
  ///
  /// 强制走 [TaxEvidence.estimated]：估算永远不得冒充真值。
  static List<TaxLedgerEntry> fromEstimate({
    required TaxKind kind,
    required int amountCents,
    required String label,
    required String source,
    DateTime? occurredAt,
  }) {
    if (amountCents == 0) return const [];
    return [
      TaxLedgerEntry(
        kind: kind,
        evidence: TaxEvidence.estimated,
        amountCents: amountCents,
        label: label,
        occurredAt: occurredAt,
        source: source,
      ),
    ];
  }

  /// 汇总台账条目。
  ///
  /// [year] 不为空时只统计该自然年（[TaxLedgerEntry.occurredAt] 为 null 的条目
  /// 视为常年有效，始终计入）。
  static TaxLedgerSummary summarize(
    List<TaxLedgerEntry> entries, {
    int? year,
  }) {
    final filtered = year == null
        ? entries
        : entries
            .where((e) => e.occurredAt == null || e.occurredAt!.year == year)
            .toList();

    final byKind = <TaxKind, int>{};
    final kindCount = <TaxKind, int>{};
    final byEvidence = <TaxEvidence, int>{};
    final evidenceCount = <TaxEvidence, int>{};

    for (final entry in filtered) {
      byKind.update(entry.kind, (v) => v + entry.amountCents,
          ifAbsent: () => entry.amountCents);
      kindCount.update(entry.kind, (v) => v + 1, ifAbsent: () => 1);
      byEvidence.update(entry.evidence, (v) => v + entry.amountCents,
          ifAbsent: () => entry.amountCents);
      evidenceCount.update(entry.evidence, (v) => v + 1, ifAbsent: () => 1);
    }

    return TaxLedgerSummary(
      entries: List.unmodifiable(filtered),
      byKind: Map.unmodifiable({
        for (final e in byKind.entries)
          e.key: TaxLedgerGroup(
            label: e.key.label,
            amountCents: e.value,
            count: kindCount[e.key] ?? 0,
          ),
      }),
      byEvidence: Map.unmodifiable({
        for (final e in byEvidence.entries)
          e.key: TaxLedgerGroup(
            label: e.key.label,
            amountCents: e.value,
            count: evidenceCount[e.key] ?? 0,
          ),
      }),
    );
  }
}
