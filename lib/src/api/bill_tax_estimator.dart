import 'bill_importer.dart';
import 'merchant_rate_library.dart';
import 'policy_model.dart';
import 'tax_knowledge_base.dart';

/// 账单支出的税额估算引擎。
///
/// 铁律实现：
/// - 账单金额是真实支出（用户提供），税率来自知识库品类匹配（模型）。
/// - 每条估算标注品类、法规依据与区间（小规模纳税人可能低至 3%）。
/// - 无法匹配品类的支出不产生税额数字，只计入"未识别"。
///
/// 优先级：商户实测税率库（≥10 张发票真值）> 知识库品类默认税率。
class BillTaxEstimator {
  final TaxKnowledgeBase _knowledgeBase;
  final List<MerchantRateProfile> _measuredProfiles;

  BillTaxEstimator({
    TaxKnowledgeBase? knowledgeBase,
    List<MerchantRateProfile>? measuredProfiles,
  })  : _knowledgeBase = knowledgeBase ?? TaxKnowledgeBase(),
        _measuredProfiles = measuredProfiles ?? const [];

  /// 小规模纳税人的通用征收率（估算区间下界）
  static const double smallTaxpayerRate = 0.03;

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
    final taxLow = entry.amount * smallTaxpayerRate / (1 + smallTaxpayerRate);

    return BillTaxEstimate(
      entry: entry,
      category: category,
      rate: rate,
      estimatedTax: taxHigh,
      taxRangeLow: taxLow,
      taxRangeHigh: taxHigh,
      basis: '按「${category.name}」${(rate * 100).toInt()}% 估算'
          '（${category.legalBasis}）；'
          '若商户为小规模纳税人，实际可能低至 3%',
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

/// 单笔账单支出的税额估算结果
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
