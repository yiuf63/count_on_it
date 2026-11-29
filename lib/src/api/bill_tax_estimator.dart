import 'bill_importer.dart';
import 'merchant_rate_library.dart';
import 'policy_model.dart';
import 'tax_knowledge_base.dart';

/// 账单支出的税额估算引擎。
///
/// 铁律实现：
/// - 账单金额是真实支出（用户提供），税率来自知识库品类匹配（模型）。
/// - 每条估算标注品类、法规依据与区间（区间下界见 [smallScaleLevyRate]）。
/// - 无法匹配品类的支出不产生税额数字，只计入"未识别"。
///
/// 优先级：商户实测税率库（≥10 张发票真值）> 知识库品类默认税率。
class BillTaxEstimator {
  final TaxKnowledgeBase _knowledgeBase;
  final List<MerchantRateProfile> _measuredProfiles;

  BillTaxEstimator({
    TaxKnowledgeBase? knowledgeBase,
    List<MerchantRateProfile>? measuredProfiles,
  })  : _knowledgeBase = knowledgeBase ?? TaxKnowledgeBase.current,
        _measuredProfiles = measuredProfiles ?? const [];

  /// 小规模纳税人适用 3% 征收率的应税销售收入，减按 1% 征收。
  ///
  /// 现行口径：财政部 税务总局公告 2023 年第 19 号（2023-08-01）——
  /// 「增值税小规模纳税人适用 3% 征收率的应税销售收入，减按 1% 征收率
  /// 征收增值税」，执行至 [smallScaleLevyRateUntil]。
  /// 来源：https://www.gov.cn/zhengce/zhengceku/202308/content_6896287.htm
  ///
  /// 这是估算区间的**下界**：账单里看不到商户的纳税人身份与销售额，
  /// 所以下界取「该商户是小规模纳税人且已按 1% 计征」这一最轻情形。
  /// 与之并列的更低下界是免征（月销售额 10 万元以下，含本数），
  /// 见 [smallScaleMonthlyExemptionQuota]。
  static const double smallScaleLevyRate = 0.01;

  /// 政策依据编号：财政部 税务总局公告 2023 年第 19 号。
  static const String smallScaleLevyLegalBasis = '财政部 税务总局公告 2023 年第 19 号';

  /// [smallScaleLevyRate] 的适用截止日（含当日）：2027-12-31。
  ///
  /// 公告第三条「本公告执行至 2027 年 12 月 31 日」。到期后若未续期，
  /// 征收率应恢复为 3%（即 [statutoryLevyRate]）。
  static final DateTime smallScaleLevyRateUntil = DateTime(2027, 12, 31);

  /// 法定征收率 3%（增值税法第十一条：简易计税方法征收率为百分之三）。
  ///
  /// 小规模纳税人的名义征收率是这一档，叠加 2023 年第 19 号公告后
  /// 才是 1%。政策到期后应回落到本档。
  static const double statutoryLevyRate = 0.03;

  /// 小规模纳税人免征增值税的月销售额上限（元）。
  ///
  /// 财政部 税务总局公告 2023 年第 19 号第一条：月销售额 10 万元以下
  /// （含本数）免征增值税。若商户在该额度内，发票/账单上的税额下界
  /// 实际为 0 —— 因此 [BillTaxEstimate.taxRangeLow] 只是"按 1% 计征"
  /// 的下界，不是"最低可能为 0"的绝对下界，basis 文案会说明这一点。
  static const double smallScaleMonthlyExemptionQuota = 100000.0;

  /// 取当前时点适用的小规模征收率。
  ///
  /// [at] 默认取当前时间：超过 2027-12-31 时返回法定征收率 3%。
  static double effectiveSmallScaleRate({DateTime? at}) {
    final now = at ?? DateTime.now();
    return now.isAfter(smallScaleLevyRateUntil)
        ? statutoryLevyRate
        : smallScaleLevyRate;
  }

  /// 对一笔支出做税额估算
  Future<BillTaxEstimate> estimate(BillEntry entry) async {
    // 优先级 1：商户实测税率库（来自本机发票真值，≥10 张）
    final measured = _matchMeasured(entry);
    if (measured != null) {
      final rate = measured.effectiveRate;
      final tax = entry.amount * rate / (1 + rate);
      return BillTaxEstimate(
        entry: entry,
        category: null,
        rate: rate,
        estimatedTax: tax,
        taxRangeLow: tax,
        taxRangeHigh: tax,
        basis: '按「${measured.merchantName}」实测税率 '
            '${(rate * 100).toStringAsFixed(1)}% '
            '（基于 ${measured.invoiceCount} 张发票真值）',
        fromMeasured: true,
      );
    }

    // 优先级 2：知识库品类匹配
    final categories = await _matchCategories(entry);
    if (categories.isEmpty) {
      return BillTaxEstimate.unmatched(entry);
    }

    final category = categories.first;
    final rate = category.vatRate;
    final taxHigh = entry.amount * rate / (1 + rate);

    // 区间下界：若商户是小规模纳税人，现行按 1% 减按征收（2023 年第 19 号）。
    final levyRate = effectiveSmallScaleRate();
    final taxLow = entry.amount * levyRate / (1 + levyRate);
    final levyPercent = (levyRate * 100).toStringAsFixed(0);
    final levyClause = levyRate == smallScaleLevyRate
        ? '按 $levyPercent% 减按征收（$smallScaleLevyLegalBasis，执行至 2027-12-31）'
        : '适用 $levyPercent% 法定征收率（$smallScaleLevyLegalBasis 已于 2027-12-31 到期）';

    return BillTaxEstimate(
      entry: entry,
      category: category,
      rate: rate,
      estimatedTax: taxHigh,
      taxRangeLow: taxLow,
      taxRangeHigh: taxHigh,
      basis: '按「${category.name}」${(rate * 100).toInt()}% 估算'
          '（${category.legalBasis}）；'
          '若商户为小规模纳税人，$levyClause，'
          '下界约 $levyPercent%；若其月销售额在 '
          '${(smallScaleMonthlyExemptionQuota / 10000).toStringAsFixed(0)}'
          ' 万元免征额内，则实际不产生增值税',
    );
  }

  /// 批量估算
  Future<BillImportSummary> estimateAll(List<BillEntry> entries) async {
    final matched = <BillTaxEstimate>[];
    var unmatchedCount = 0;

    for (final entry in entries) {
      final est = await estimate(entry);
      if (est.isMatched) {
        matched.add(est);
      } else {
        unmatchedCount++;
      }
    }

    final totalSpending = entries.fold<double>(0, (s, e) => s + e.amount);
    final matchedSpending =
        matched.fold<double>(0, (s, e) => s + e.entry.amount);
    final taxLow = matched.fold<double>(0, (s, e) => s + e.taxRangeLow);
    final taxHigh = matched.fold<double>(0, (s, e) => s + e.taxRangeHigh);

    return BillImportSummary(
      totalEntries: entries.length,
      matched: matched,
      unmatchedCount: unmatchedCount,
      totalSpending: totalSpending,
      matchedSpending: matchedSpending,
      estimatedTaxLow: taxLow,
      estimatedTaxHigh: taxHigh,
    );
  }

  /// 在实测档案里匹配商户（描述或交易对方包含商户名）
  MerchantRateProfile? _matchMeasured(BillEntry entry) {
    final texts = [entry.description, entry.counterparty ?? ''];
    for (final profile in _measuredProfiles) {
      if (!profile.isMeasured) continue;
      for (final text in texts) {
        if (text.isNotEmpty && text.contains(profile.merchantName)) {
          return profile;
        }
      }
    }
    return null;
  }

  Future<List<TaxCategory>> _matchCategories(BillEntry entry) async {
    // 优先用交易说明，其次用交易对方
    for (final text in [entry.description, entry.counterparty ?? '']) {
      if (text.isEmpty) continue;
      final categories = await _knowledgeBase.inferFromMerchant(text);
      if (categories.isNotEmpty) return categories;
    }
    return const [];
  }
}

/// 单笔账单支出的税额估算结果。
///
/// 区间语义：[taxRangeHigh] 是「按知识库品类税率（一般纳税人）」的上界，
/// [taxRangeLow] 是「商户为小规模纳税人、按 1% 减按征收」的下界；
/// 月销售额 10 万元以下的小规模纳税人免征，故真实税额可能低于
/// [taxRangeLow]（甚至为 0），该情形在 [basis] 文案中说明。
class BillTaxEstimate {
  final BillEntry entry;
  final TaxCategory? category;
  final double? rate;
  final double estimatedTax;
  final double taxRangeLow;
  final double taxRangeHigh;
  final String basis;

  /// 税率是否来自本机发票实测档案（优先级高于知识库默认值）
  final bool fromMeasured;

  const BillTaxEstimate({
    required this.entry,
    required this.category,
    required this.rate,
    required this.estimatedTax,
    required this.taxRangeLow,
    required this.taxRangeHigh,
    required this.basis,
    this.fromMeasured = false,
  });

  factory BillTaxEstimate.unmatched(BillEntry entry) => BillTaxEstimate(
        entry: entry,
        category: null,
        rate: null,
        estimatedTax: 0,
        taxRangeLow: 0,
        taxRangeHigh: 0,
        basis: '未识别品类，不产生税额估算',
      );

  bool get isMatched => category != null || fromMeasured;
}

/// 一次账单导入的汇总
class BillImportSummary {
  final int totalEntries;
  final List<BillTaxEstimate> matched;
  final int unmatchedCount;
  final double totalSpending;
  final double matchedSpending;
  final double estimatedTaxLow;
  final double estimatedTaxHigh;

  const BillImportSummary({
    required this.totalEntries,
    required this.matched,
    required this.unmatchedCount,
    required this.totalSpending,
    required this.matchedSpending,
    required this.estimatedTaxLow,
    required this.estimatedTaxHigh,
  });

  /// 覆盖率：能识别品类的支出占比
  double get coverage =>
      totalSpending == 0 ? 0 : matchedSpending / totalSpending;
}
