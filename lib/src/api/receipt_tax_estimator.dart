import 'dart:math' as math;

import 'policy_model.dart';
import 'tax_knowledge_base.dart';

// ---------------------------------------------------------------------------
// 基础工具：整数分舍入与展示格式化
// ---------------------------------------------------------------------------

/// 整数分的四舍五入除法（0.5 分向上），所有金额运算都走整数。
///
/// 小票金额一律用 `int`（单位：分），禁止 double 参与累加，避免
/// `0.1 + 0.2 != 0.3` 一类的浮点漂移把对账结果污染掉。
int _roundDiv(int numerator, int denominator) {
  assert(denominator > 0, 'denominator 必须为正');
  if (numerator >= 0) {
    return (2 * numerator + denominator) ~/ (2 * denominator);
  }
  return -_roundDiv(-numerator, denominator);
}

String _formatBasisPoints(int basisPoints) {
  if (basisPoints % 100 == 0) {
    return '${basisPoints ~/ 100}%';
  }
  return '${(basisPoints / 100).toStringAsFixed(2)}%';
}

String _formatPercent(double ratio) {
  final percent = ratio * 100;
  if ((percent - percent.roundToDouble()).abs() < 1e-9) {
    return '${percent.round()}%';
  }
  return '${percent.toStringAsFixed(2)}%';
}

String _formatCents(int cents) => '¥${(cents / 100).toStringAsFixed(2)}';

String _normalizeText(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'\s+'), '');

// ---------------------------------------------------------------------------
// 离散假说：一条税率假说 = 增值税率 + 从价消费税率
// ---------------------------------------------------------------------------

/// 一条离散税率假说。
///
/// 税率以「万分之一」为单位的整数保存（[vatBasisPoints]），
/// 这样 `13%` 就是 `1300`，可以精确参与整数运算，不受 double 表示误差影响。
///
/// 「价内消费税」与增值税联立求解：小票含税价 P、增值税率 rv、从价消费税率 rc 时
///
/// ```text
/// N（不含税销售额） = P / (1 + rv + rc)
/// VAT = N · rv
/// CT  = N · rc
/// ```
///
/// 因此 [netCentsFor] 的分母是 `1 + rv + rc`，而不是 `1 + rv`。
class RateHypothesis {
  RateHypothesis({
    required this.vatBasisPoints,
    this.consumptionTaxBasisPoints = 0,
    this.legalBasis = '',
    String? label,
    this.categoryId,
    this.categoryName,
  }) : label = label ??
            (consumptionTaxBasisPoints == 0
                ? _formatBasisPoints(vatBasisPoints)
                : '${_formatBasisPoints(vatBasisPoints)}'
                    ' + 消费税 ${_formatBasisPoints(consumptionTaxBasisPoints)}');

  /// 增值税率，单位万分之一（1300 = 13%）。
  final int vatBasisPoints;

  /// 从价消费税率，单位万分之一（2000 = 20%）。从量/复合的从量部分不在这里。
  final int consumptionTaxBasisPoints;

  /// 面向用户展示的短标签，如「一般纳税人 13%」「13% + 消费税 20%」。
  final String label;

  /// 法规依据（来自 [TaxCategory.legalBasis] 或法定税率条款）。
  final String legalBasis;

  /// 若来自知识库品类，记录品类 id / 名称，便于追溯。
  final String? categoryId;
  final String? categoryName;

  double get vatRate => vatBasisPoints / 10000.0;

  double get consumptionTaxRate => consumptionTaxBasisPoints / 10000.0;

  /// 含税价里税金所占比例：(rv + rc) / (1 + rv + rc)。
  ///
  /// 用来和「商户实测有效税率」比对——发票上的 `税额/价税合计` 正是这个量。
  double get inclusiveTaxShare {
    final denominator = 10000 + vatBasisPoints + consumptionTaxBasisPoints;
    return (vatBasisPoints + consumptionTaxBasisPoints) / denominator;
  }

  int get _denominator => 10000 + vatBasisPoints + consumptionTaxBasisPoints;

  /// 不含税销售额 N = P / (1 + rv + rc)，四舍五入到分。
  int netCentsFor(int amountCents) =>
      _roundDiv(amountCents * 10000, _denominator);

  /// 税负合计（增值税 + 从价消费税）= P − N。
  ///
  /// 用减法而不是单独四舍五入两项，保证 `net + tax == P` 严格成立，
  /// 不会出现 ±1 分的加和漂移。
  int taxCentsFor(int amountCents) => amountCents - netCentsFor(amountCents);

  /// 增值税部分（按不含税销售额计征）。
  int vatCentsFor(int amountCents) =>
      _roundDiv(netCentsFor(amountCents) * vatBasisPoints, 10000);

  /// 从价消费税部分。分项各自四舍五入后与 [taxCentsFor] 可能差 1 分，
  /// 合计口径以 [taxCentsFor] 为准。
  int consumptionTaxCentsFor(int amountCents) =>
      _roundDiv(netCentsFor(amountCents) * consumptionTaxBasisPoints, 10000);

  /// 同增值税档、但不计从价消费税的变体。
  RateHypothesis withoutConsumptionTax() {
    if (consumptionTaxBasisPoints == 0) return this;
    return RateHypothesis(
      vatBasisPoints: vatBasisPoints,
      legalBasis: legalBasis,
      categoryId: categoryId,
      categoryName: categoryName,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RateHypothesis &&
      other.vatBasisPoints == vatBasisPoints &&
      other.consumptionTaxBasisPoints == consumptionTaxBasisPoints;

  @override
  int get hashCode => Object.hash(vatBasisPoints, consumptionTaxBasisPoints);

  @override
  String toString() => 'RateHypothesis($label)';
}

/// 现行法定税率集合。离散且小：3 档一般纳税人增值税 + 3 档小规模征收率。
///
/// 集合之外不允许出现税率数字；含消费税的假说由知识库品类
/// （[forCategory]）派生，仍然可追溯到 `legalBasis`。
abstract final class LegalRateHypotheses {
  /// 增值税三档税率。依据《中华人民共和国增值税法》（2026-01-01 施行）。
  static const String vatLawBasis =
      '《中华人民共和国增值税法》（2026-01-01 施行）三档税率 13%/9%/6%';

  /// 小规模纳税人：法定征收率 3%，现行减按 1%，月销售额 10 万元以下免征。
  static const String smallScaleBasis = '小规模纳税人：征收率 3%（《增值税暂行条例》第十二条）；'
      '现行减按 1%（财政部 税务总局公告 2023 年第 19 号，执行至 2027-12-31）；'
      '月销售额 10 万元以下免征（0%）';

  static final RateHypothesis general13 = RateHypothesis(
    vatBasisPoints: 1300,
    label: '一般纳税人 13%',
    legalBasis: vatLawBasis,
  );

  static final RateHypothesis general9 = RateHypothesis(
    vatBasisPoints: 900,
    label: '一般纳税人 9%',
    legalBasis: vatLawBasis,
  );

  static final RateHypothesis general6 = RateHypothesis(
    vatBasisPoints: 600,
    label: '一般纳税人 6%',
    legalBasis: vatLawBasis,
  );

  static final RateHypothesis smallScale1 = RateHypothesis(
    vatBasisPoints: 100,
    label: '小规模减按 1%',
    legalBasis: smallScaleBasis,
  );

  static final RateHypothesis smallScale3 = RateHypothesis(
    vatBasisPoints: 300,
    label: '小规模 3%',
    legalBasis: smallScaleBasis,
  );

  static final RateHypothesis exempt = RateHypothesis(
    vatBasisPoints: 0,
    label: '小规模免征 0%',
    legalBasis: smallScaleBasis,
  );

  /// 默认假说全集（顺序固定，保证确定性）。
  static List<RateHypothesis> get standard => List.unmodifiable([
        general13,
        general9,
        general6,
        smallScale1,
        smallScale3,
        exempt,
      ]);

  /// 由知识库品类派生假说：增值税率取 `vatRate`，从价消费税取配置里的从价部分。
  ///
  /// 从量/复合计征的从量部分无法从金额反推（需要数量单位），
  /// 这里只保留从价部分，由调用方在小票结果上标记 `partial`。
  static RateHypothesis forCategory(TaxCategory category) {
    final vatBasisPoints = (category.vatRate * 10000).round();
    final config = category.consumptionTax;
    var consumptionTaxBasisPoints = 0;
    if (config != null) {
      switch (config.type) {
        case ConsumptionTaxType.adValorem:
          consumptionTaxBasisPoints = ((config.rate ?? 0) * 10000).round();
        case ConsumptionTaxType.composite:
          consumptionTaxBasisPoints =
              ((config.compositeRate ?? 0) * 10000).round();
        case ConsumptionTaxType.specific:
          // 从量计征：从价率为 0，税额完全取决于数量，无法从金额反推。
          consumptionTaxBasisPoints = 0;
      }
    }
    // 与法定档完全一致时复用标准假说，避免后验被两个等价假说拆开。
    for (final hypothesis in standard) {
      if (hypothesis.vatBasisPoints == vatBasisPoints &&
          hypothesis.consumptionTaxBasisPoints == consumptionTaxBasisPoints) {
        return hypothesis;
      }
    }
    return RateHypothesis(
      vatBasisPoints: vatBasisPoints,
      consumptionTaxBasisPoints: consumptionTaxBasisPoints,
      legalBasis: category.legalBasis,
      categoryId: category.id,
      categoryName: category.name,
    );
  }

  /// 由票面印刷的税率构造假说（L0 证据；允许落在法定档之外，但会标注）。
  static RateHypothesis fromPrintedRate(double rate) {
    final basisPoints = (rate * 10000).round();
    for (final hypothesis in standard) {
      if (hypothesis.vatBasisPoints == basisPoints) {
        return hypothesis;
      }
    }
    return RateHypothesis(
      vatBasisPoints: basisPoints,
      label: '票面 ${_formatBasisPoints(basisPoints)}',
      legalBasis: '小票票面印刷税率',
    );
  }
}

// ---------------------------------------------------------------------------
// 输入数据模型（金额全部整数分）
// ---------------------------------------------------------------------------

/// 小票行项。金额单位：分。
class ReceiptLine {
  const ReceiptLine({
    required this.name,
    required this.amountCents,
    this.quantity,
    this.unitPriceCents,
  })  : assert(amountCents >= 0, '行项金额必须为非负整数分'),
        assert(quantity == null || quantity > 0, '数量必须为正');

  /// 品名（小票上印的商品/服务名称）。
  final String name;

  /// 含税金额，单位分。
  final int amountCents;

  /// 数量（可空；从量消费税需要）。
  final int? quantity;

  /// 单价，单位分（可空）。
  final int? unitPriceCents;

  @override
  bool operator ==(Object other) =>
      other is ReceiptLine &&
      other.name == name &&
      other.amountCents == amountCents &&
      other.quantity == quantity &&
      other.unitPriceCents == unitPriceCents;

  @override
  int get hashCode => Object.hash(name, amountCents, quantity, unitPriceCents);

  @override
  String toString() => 'ReceiptLine($name, $amountCents 分)';
}

/// 一张已扫描发票的税额事实（来自发票二维码：价税合计 + 税额）。
class MerchantInvoice {
  const MerchantInvoice({required this.totalCents, required this.taxCents});

  /// 价税合计，单位分。
  final int totalCents;

  /// 增值税额，单位分。
  final int taxCents;

  /// 该发票的有效税率 = 税额 / 价税合计（单税率发票时恰为 r/(1+r)）。
  double get taxShare => totalCents == 0 ? 0 : taxCents / totalCents;
}

/// 某个商户的实测税率证据（用户自己扫过的发票真值）。
///
/// 这是「多张小票累计一致性」的载体：每多扫一张发票，
/// 似然乘子相乘、后验收窄；离散度变大则说明是多品类商户，
/// 自动降级为弱先验。
class MerchantRateEvidence {
  MerchantRateEvidence({
    required this.merchantName,
    required List<MerchantInvoice> invoices,
  }) : invoices = List.unmodifiable(
          invoices.where((invoice) => invoice.totalCents > 0),
        );

  /// 判定「实测」的最低发票张数（沿用仓库 Q10 共识）。
  static const int measuredThreshold = 10;

  final String merchantName;
  final List<MerchantInvoice> invoices;

  int get invoiceCount => invoices.length;

  bool get isMeasured => invoiceCount >= measuredThreshold;

  int get totalCents => invoices.fold<int>(0, (sum, i) => sum + i.totalCents);

  int get taxCents => invoices.fold<int>(0, (sum, i) => sum + i.taxCents);

  /// 金额加权的有效税率 = Σ税额 / Σ价税合计。
  double get weightedRate => totalCents == 0 ? 0 : taxCents / totalCents;

  /// 单张发票有效税率的离散度（最大值 − 最小值）。
  double get rateDispersion {
    if (invoices.length < 2) return 0;
    var minRate = double.infinity;
    var maxRate = 0.0;
    for (final invoice in invoices) {
      final share = invoice.taxShare;
      minRate = math.min(minRate, share);
      maxRate = math.max(maxRate, share);
    }
    return maxRate - minRate;
  }

  /// 多品类商户：不同发票的有效税率明显不同，混出来的率不能逐行套用。
  bool get hasRateDispersion => rateDispersion > 0.005;
}

/// 一次小票推算的输入。
class ReceiptInput {
  const ReceiptInput({
    required this.lines,
    this.printedTotalCents,
    this.printedTaxCents,
    this.printedNetCents,
    this.printedVatRate,
    this.merchantName,
    this.merchantEvidence,
  });

  final List<ReceiptLine> lines;

  /// 票面「合计」金额，单位分。
  final int? printedTotalCents;

  /// 票面印刷的税额，单位分。
  final int? printedTaxCents;

  /// 票面印刷的不含税金额，单位分。
  final int? printedNetCents;

  /// 票面印刷的增值税率（如 0.13）。
  final double? printedVatRate;

  final String? merchantName;

  /// 该商户的历史发票真值（可空）。
  final MerchantRateEvidence? merchantEvidence;
}

// ---------------------------------------------------------------------------
// 输出数据模型
// ---------------------------------------------------------------------------

/// 本次估算的「最强证据」来源。声明顺序即强度降序。
enum EstimateEvidence {
  /// L0：票面印刷税率。
  facePrintedRate('票面印刷税率'),

  /// L0：票面印刷税额。
  facePrintedTax('票面印刷税额'),

  /// L1：商户实测（≥10 张发票）。
  merchantMeasured('商户实测税率'),

  /// L1：商户观测（1–9 张发票）。
  merchantObserved('商户观测税率'),

  /// L2：品类先验。
  categoryPrior('品类先验'),

  /// L4：价格尾数弱先验。
  priceTailPrior('价格尾数弱先验'),

  /// L3：纳税人类型先验（无任何具体证据）。
  taxpayerTypePrior('纳税人类型先验'),

  /// 没有任何可用证据（如票面自校验失败）。
  none('无有效证据');

  const EstimateEvidence(this.label);

  final String label;
}

/// 单行估算结果。
class LineEstimate {
  LineEstimate({
    required this.line,
    required Map<RateHypothesis, double> posterior,
    required this.expectedTaxCents,
    required this.mostLikelyTaxCents,
    required this.intervalLowCents,
    required this.intervalHighCents,
    required this.confidence,
    required this.basis,
    required this.mode,
    required this.expectedVatCents,
    required this.expectedConsumptionTaxCents,
    required this.expectedNetCents,
    required this.partial,
  }) : posterior = Map<RateHypothesis, double>.unmodifiable(posterior);

  final ReceiptLine line;

  /// 归一化后的后验：假说 → 概率（和为 1）。
  final Map<RateHypothesis, double> posterior;

  /// 期望税额 = Σ p(h) · tax(h)，四舍五入到分。**不是**区间中点。
  final int expectedTaxCents;

  /// 后验概率最大的税额（即 UI 文案里的「最可能 ¥X」）。
  ///
  /// 与 [expectedTaxCents] 是两个不同口径：期望会被小概率的其它税率档
  /// 拉偏（例如 13% 后验 0.97、其余 0.03 落在 9%/6% 上时，
  /// 期望略低于 13% 对应的税额）。对外展示「最可能金额」时用这个值，
  /// 做统计汇总时用 [expectedTaxCents]。
  final int mostLikelyTaxCents;

  /// 95% 最高后验密度区间（最短覆盖 95% 概率的区间，可非对称）。
  final int intervalLowCents;
  final int intervalHighCents;

  /// 1 − 归一化后验熵；单点假说时为 1.0。
  final double confidence;

  /// 本行依据说明（哪层证据支撑）。
  final String basis;

  /// 后验众数假说。
  final RateHypothesis mode;

  final int expectedVatCents;
  final int expectedConsumptionTaxCents;
  final int expectedNetCents;

  /// 该品类含从量/复合消费税的从量部分，当前只算了从价部分。
  final bool partial;

  int get intervalWidthCents => intervalHighCents - intervalLowCents;

  double get modalProbability => posterior[mode] ?? 0;
}

/// 整张小票的估算结果。
class ReceiptEstimate {
  const ReceiptEstimate({
    required this.lines,
    required this.totalTaxCents,
    required this.mostLikelyTotalTaxCents,
    required this.intervalLowCents,
    required this.intervalHighCents,
    required this.strongestEvidence,
    required this.notes,
    required this.insufficient,
    required this.confidence,
    required this.reconciled,
    required this.partial,
    required this.totalAmountCents,
    this.merchantName,
  });

  /// 证据不足时的空结果（不编数字）。
  factory ReceiptEstimate.insufficient({
    required List<String> notes,
    String? merchantName,
    int totalAmountCents = 0,
  }) {
    return ReceiptEstimate(
      lines: const [],
      totalTaxCents: 0,
      mostLikelyTotalTaxCents: 0,
      intervalLowCents: 0,
      intervalHighCents: 0,
      strongestEvidence: EstimateEvidence.none,
      notes: List.unmodifiable(notes),
      insufficient: true,
      confidence: 0,
      reconciled: true,
      partial: false,
      totalAmountCents: totalAmountCents,
      merchantName: merchantName,
    );
  }

  final List<LineEstimate> lines;

  /// 期望税额（Σ 各行期望），不是区间中点。统计汇总用这个口径。
  final int totalTaxCents;

  /// 后验概率最大的整票税额（UI「最可能 ¥X」用这个口径）。
  ///
  /// 与 [totalTaxCents] 可能不同：期望会被低概率档位拉偏。
  final int mostLikelyTotalTaxCents;

  /// 95% 最高后验密度区间（由各行税率分布卷积得到，可非对称）。
  final int intervalLowCents;
  final int intervalHighCents;

  final EstimateEvidence strongestEvidence;

  /// 推理过程说明（对账结果、降级原因、法规依据等），可直接给 UI 展示。
  final List<String> notes;

  /// 后验过散（confidence < 0.4）或输入无效：调用方不应展示数字。
  final bool insufficient;

  final double confidence;

  /// 行项金额与票面合计是否对得上（容差 1 分）。
  final bool reconciled;

  /// 含从量/复合消费税品类但缺少数量单位，只算了从价部分。
  final bool partial;

  /// 参与估算的金额（票面对账失败时为票面合计，否则为行项之和）。
  final int totalAmountCents;

  final String? merchantName;

  int get intervalWidthCents => intervalHighCents - intervalLowCents;

  /// 是否给出「精确值」（证据充分且区间宽度 0）。
  bool get isPrecise => !insufficient && intervalWidthCents == 0;

  /// UI 文案模板：`最可能 ¥X（Y%，依据 Z），区间 ¥A–¥B`。
  ///
  /// 区间宽于 1 元时显式加「估算」前缀；证据不足时直接拒绝出数。
  String get displayText {
    if (insufficient) {
      return '证据不足，不估算税额';
    }
    final tax = _formatCents(mostLikelyTotalTaxCents);
    final percent = (confidence * 100).toStringAsFixed(0);
    final basis = strongestEvidence.label;
    if (intervalWidthCents == 0) {
      return '$tax（$percent%，依据：$basis）';
    }
    final low = _formatCents(intervalLowCents);
    final high = _formatCents(intervalHighCents);
    final prefix = intervalWidthCents > 100 ? '估算 ' : '';
    return '$prefix最可能 $tax（$percent%，依据：$basis），区间 $low–$high';
  }
}

// ---------------------------------------------------------------------------
// 内部证据结构
// ---------------------------------------------------------------------------

/// 单行品名/商户名 → 税目匹配结果。
class _LineMatch {
  const _LineMatch({
    required this.targets,
    required this.categoryNames,
    required this.legalBasis,
    required this.fromMerchant,
    required this.partial,
  });

  static const _LineMatch empty = _LineMatch(
    targets: [],
    categoryNames: [],
    legalBasis: null,
    fromMerchant: false,
    partial: false,
  );

  final List<RateHypothesis> targets;
  final List<String> categoryNames;
  final String? legalBasis;

  /// 是否只是靠商户名匹配到的（弱一些）。
  final bool fromMerchant;

  /// 品类含从量/复合消费税的从量部分。
  final bool partial;

  bool get matched => targets.isNotEmpty;
}

/// 逐行贝叶斯结果 + 用到的证据开关。
class _BayesResult {
  const _BayesResult({
    required this.lines,
    required this.usedPriceTail,
    required this.usedCategory,
  });

  final List<LineEstimate> lines;
  final bool usedPriceTail;
  final bool usedCategory;
}

/// 票面税额的分配搜索结果。
class _AssignmentSearch {
  const _AssignmentSearch({
    required this.posteriors,
    required this.bestErrorCents,
    required this.optimalCount,
  });

  final List<Map<RateHypothesis, double>> posteriors;
  final int bestErrorCents;
  final int optimalCount;
}

// ---------------------------------------------------------------------------
// 小票税额推算器
// ---------------------------------------------------------------------------

/// 小票负税推算器：分层证据 + 离散假说贝叶斯后验 + 票面自校验。
///
/// ## 为什么不是「算得更准」
///
/// 单看总金额在信息论上无法推出税率：任何总额都与任何税率相容
/// （`P / (1 + r)` 总能算出一个"不含税价"）。税率信号只能来自
///
/// * **L0 票面印刷**的税额或税率（法定真值，优先级最高）；
/// * **L1 商户实测**：用户自己扫过的发票真值（多张累计一致性）；
/// * **L2 品类先验**：买了什么（品名 → 税收分类 → 法定税率）；
/// * **L3 纳税人类型先验**：一般纳税人三档 vs 小规模 1%/3%/0%；
/// * **L4 价格尾数弱先验**：唯一能从金额本身挤出的一点信号，权重必须很低。
///
/// 目标因此不是「更准」，而是「不确定性可度量、可累积、可自我纠正」：
/// 输出**后验分布**（期望值 + 95% 最高后验密度区间 + 熵置信度），
/// 后验太散时返回 insufficient，宁可不给数字也不编一个。
///
/// ## 数学定义
///
/// 对每一行，离散假说集合 `H` = 法定档 ∪ 知识库品类派生档（含消费税联立）
/// ∪ 票面自定义档。先验 `p0(h)` 是一张**归一化**的分布：
///
/// 1. 品类命中（L2）：把 `categoryMatchCertainty = 0.9` 的概率质量压在命中档上；
///    若命中档带从价消费税，再按 `consumptionTaxApplicability` 把其中一部分
///    分给「同增值税档但不计消费税」的变体（诚实承认品类可能误配）。
///    剩余 `0.1` 按 L3 纳税人类型先验分给其余档位。
/// 2. 品类未命中：`p0(h)` 直接就是 L3 纳税人类型先验。
///
/// 似然乘子：
///
/// * **L1 商户** `Π_i L(h ; 发票_i)`：把假说的含税税负比 `(rv+rc)/(1+rv+rc)`
///   与发票实测的 `税额/价税合计` 做「混合高斯对数似然」——
///   单税率发票时两者几乎完全相等（误差只来自分位四舍五入），
///   多税率发票时则是混合值（宽成分兜底）。
/// * **L4 尾数**：含税价以 `.00/.50/.90` 结尾且反推的不含税金额整洁时加分，
///   乘子上限 [priceTailMaxBoost]，永远压不过品类证据。
///
/// 后验 `p(h | E) ∝ p0(h) · L1(h) · L4(h)`，归一化。
///
/// * 期望税额 `E[T] = Σ p(h) · tax(h)`，四舍五入到分（不是区间中点）。
/// * 区间：对离散税额分布取「覆盖 95% 概率的最短连续区间」= HPD 区间，
///   允许非对称；整票区间由逐行分布卷积得到。
/// * 置信度 `1 − H(p) / ln(n)`，`n` 为税额取值支撑集大小；单点假说时为 1。
///
/// 依赖 [TaxKnowledgeBase] 做品名 → 税目匹配（默认 `TaxKnowledgeBase()`）。
/// 本类不改知识库文件；因 `inferFromMerchant` / `search` 是异步 API，
/// 这里用组合方式实现一个确定性的同步匹配，便于逐行计算与单测。
class ReceiptTaxEstimator {
  ReceiptTaxEstimator({TaxKnowledgeBase? knowledgeBase})
      : knowledgeBase = knowledgeBase ?? TaxKnowledgeBase.current;

  final TaxKnowledgeBase knowledgeBase;

  /// 置信度低于该值时返回 insufficient（仓库铁律：无来源的数字不显示）。
  static const double insufficientConfidenceThreshold = 0.4;

  /// 品类命中（L2）时压在命中档上的概率质量。
  ///
  /// 0.97 是**建模假设**而非统计结论：品名清晰命中税收分类时通常很可靠，
  /// 但仍有品名歧义、税收分类调整、商户实际适用征收率等模型误差，
  /// 故不设为 1，也不低到让 95% 区间跨档（那会让估算失去意义）。
  static const double categoryMatchCertainty = 0.97;

  /// 只靠商户名匹配到品类时的同口径质量（更弱：商户可能经营多品类）。
  static const double merchantCategoryCertainty = 0.6;

  /// 命中档带从价消费税时，假设消费税确实适用的概率。
  static const double consumptionTaxApplicability = 0.75;

  /// L4 价格尾数证据的乘子上限（弱先验，不能翻盘）。
  static const double priceTailMaxBoost = 2.2;

  /// L1 商户似然的下限：观测不能把其他法定税率彻底归零
  /// （同一商户可能同时卖不同税率的商品）。
  static const double merchantLikelihoodFloor = 1e-4;

  /// 商户证据降级为弱先验后的影响下限：最多把某档权重压到 1/25。
  ///
  /// 这保证「多品类商户」的混合率不会推翻 L2 品类先验——
  /// 证据层级不能被越级覆盖。
  static const double weakMerchantFloor = 0.04;

  /// 行项金额与票面合计的对账容差（分）。
  static const int reconciliationToleranceCents = 1;

  /// 覆盖目标概率质量（95% HPD）。
  static const double targetIntervalMass = 0.95;

  /// 逐行精确枚举的上限（行数 × 假说数的组合上限）。
  static const int maxEnumeratedLines = 6;
  static const int maxEnumerationCombinations = 200000;

  /// 卷积求整票区间的行数上限；超过则用逐行区间求和的保守外扩。
  static const int maxConvolutionLines = 6;

  // -------------------------------------------------------------------------
  // 对外主入口
  // -------------------------------------------------------------------------

  /// 对一张小票做税额推算。纯函数：无网络、无随机、可重复。
  ReceiptEstimate estimate(ReceiptInput input) {
    final notes = <String>[];
    final lines = input.lines;

    if (lines.isEmpty) {
      return ReceiptEstimate.insufficient(
        notes: const ['小票没有可识别的行项，无法估算税额'],
        merchantName: input.merchantName,
      );
    }

    final lineSumCents =
        lines.fold<int>(0, (sum, line) => sum + line.amountCents);
    if (lineSumCents <= 0) {
      return ReceiptEstimate.insufficient(
        notes: const ['行项金额合计为 0，无法估算税额'],
        merchantName: input.merchantName,
      );
    }

    // 票面金额对账（a）：行项之和 vs 票面合计，容差 1 分。
    final printedTotal = input.printedTotalCents;
    final reconciled = printedTotal == null ||
        (printedTotal - lineSumCents).abs() <= reconciliationToleranceCents;

    // 票面自校验（c）：不含税 + 税额 == 合计。
    final faceTotalsConsistent = _checkPrintedTotals(input, notes);

    // 每行品类匹配（L2 的原料）。
    final matches = <_LineMatch>[
      for (final line in lines) _matchLine(line, input.merchantName),
    ];

    // 假说全集：法定档 + 品类派生（含消费税联立）+ 票面自定义档。
    final universe = _buildUniverse(input, matches);

    final merchant = input.merchantEvidence;
    final mixedLineCategories = _distinctTargetCount(matches) > 1;
    final merchantIsWeak =
        merchant != null && (merchant.hasRateDispersion || mixedLineCategories);

    // ---- L0-a：票面印刷税率 —— 直接采用 ----
    final printedRate = input.printedVatRate;
    if (printedRate != null) {
      if (merchant != null) {
        notes.add('票面印刷税率优先于商户历史实测率。');
      }
      return _fromPrintedRate(
        input: input,
        matches: matches,
        universe: universe,
        notes: notes,
        reconciled: reconciled,
        printedRate: printedRate,
      );
    }

    // ---- L0-b：票面印刷税额（票面内部自洽时直接采用） ----
    final printedTax = input.printedTaxCents;
    if (printedTax != null && faceTotalsConsistent) {
      if (merchant != null) {
        notes.add('票面税额优先于商户历史实测率。');
      }
      return _fromPrintedTax(
        input: input,
        matches: matches,
        universe: universe,
        notes: notes,
        reconciled: reconciled,
        printedTaxCents: printedTax,
      );
    }
    if (printedTax != null) {
      notes.add('票面税额与票面不含税金额无法自洽，不直接采信票面税额，'
          '改用分层后验估算。');
    }

    // ---- 对账失败（a）：放宽为整票单一税率，不给精确值 ----
    if (!reconciled) {
      return _fromRelaxedSingleRate(
        input: input,
        matches: matches,
        universe: universe,
        notes: notes,
        merchant: merchant,
        lineSumCents: lineSumCents,
        printedTotalCents: printedTotal,
      );
    }

    // ---- 普通路径：L3 先验 → L2 品类 → L1 商户似然 → L4 尾数 ----
    _addMerchantNotes(notes, merchant, merchantIsWeak, mixedLineCategories);
    final bayes = _bayesianLines(
      input: input,
      matches: matches,
      universe: universe,
      merchant: merchant,
      merchantIsWeak: merchantIsWeak,
    );
    if (bayes.usedPriceTail) {
      notes.add('价格尾数（.00/.50/.90 结尾）提示商家按含税价定价：'
          '反推出的不含税金额越整洁，越支持该档税率，'
          '最高给 ${priceTailMaxBoost.toStringAsFixed(1)} 倍弱先验权重。');
    }
    if (matches.any((match) => match.partial)) {
      notes.add('部分行项属于从量/复合计征消费税品类，缺少数量单位：'
          '只计算了从价部分（partial），实际税负更高。');
    }

    return _assemble(
      input: input,
      lineEstimates: bayes.lines,
      notes: notes,
      strongestEvidence: _strongestEvidence(
        merchant: merchant,
        usedCategory: bayes.usedCategory,
        usedPriceTail: bayes.usedPriceTail,
      ),
      reconciled: true,
    );
  }

  /// 品名 → 税目匹配（同步、确定性；供分层规则表与测试直接使用）。
  ///
  /// 匹配规则：取「命中关键词最长」的税目（越长越具体）；
  /// 同分税目都保留，后验按并列分摊品类质量。
  List<TaxCategory> matchCategories(String text) {
    final normalized = _normalizeText(text);
    if (normalized.isEmpty) return const [];
    var bestScore = 0;
    final best = <TaxCategory>[];
    for (final category in knowledgeBase.getAll()) {
      var score = 0;
      for (final candidate in _categoryStrings(category)) {
        final keyword = _normalizeText(candidate);
        if (keyword.length < 2) continue;
        if (normalized.contains(keyword) && keyword.length > score) {
          score = keyword.length;
        }
      }
      if (score == 0) continue;
      if (score > bestScore) {
        bestScore = score;
        best
          ..clear()
          ..add(category);
      } else if (score == bestScore) {
        best.add(category);
      }
    }
    return List.unmodifiable(best);
  }

  // -------------------------------------------------------------------------
  // L0 票面
  // -------------------------------------------------------------------------

  /// L0-a：票面印刷税率。
  ///
  /// 增值税率确定后，若该档仍可与不同的消费税负组合（如白酒 13%+20%），
  /// 后验不会退化到单点，会如实给出非零区间。
  ReceiptEstimate _fromPrintedRate({
    required ReceiptInput input,
    required List<_LineMatch> matches,
    required List<RateHypothesis> universe,
    required List<String> notes,
    required bool reconciled,
    required double printedRate,
  }) {
    final printed = LegalRateHypotheses.fromPrintedRate(printedRate);
    var candidates = universe
        .where(
            (hypothesis) => hypothesis.vatBasisPoints == printed.vatBasisPoints)
        .toList();
    if (candidates.isEmpty) candidates = [printed];

    if (candidates.length == 1) {
      notes.add('票面印刷增值税率 ${_formatPercent(printedRate)}：'
          '直接采用，税额区间宽度为 0。');
    } else {
      notes.add('票面只印了增值税率 ${_formatPercent(printedRate)}，'
          '该档仍可与不同从价消费税负组合，税额区间不为 0。');
    }

    final lineEstimates = <LineEstimate>[];
    for (var index = 0; index < input.lines.length; index++) {
      final base = _basePrior(
        match: matches[index],
        universe: candidates,
        certainty: _certaintyFor(matches[index]),
      );
      var posterior = _normalize({
        for (final hypothesis in candidates)
          hypothesis: (base[hypothesis] ?? 0) *
              _priceTailWeight(hypothesis, input.lines[index]),
      });
      if (posterior.isEmpty) {
        // 保险：票面税率与所有证据都相斥时，退化为该档内的均匀分布，
        // 绝不返回空后验（空后验等于没有答案，而这里答案至少有票面税率）。
        posterior = _normalize({
          for (final hypothesis in candidates) hypothesis: 1,
        });
        notes.add('票面印刷的增值税率与品类证据冲突，'
            '按票面档位内均匀分布处理。');
      }
      lineEstimates.add(
        _summarizeLine(
          line: input.lines[index],
          posterior: posterior,
          basis: '票面印刷增值税率 ${_formatPercent(printedRate)}',
          partial: matches[index].partial,
        ),
      );
    }

    return _assemble(
      input: input,
      lineEstimates: lineEstimates,
      notes: notes,
      strongestEvidence: EstimateEvidence.facePrintedRate,
      reconciled: reconciled,
    );
  }

  /// L0-b：票面印刷税额。
  ///
  /// 整票税额以票面为准（区间宽度 0，confidence 1.0）；
  /// 逐行归属用「离散假说组合上的分配搜索」求解（b）：
  /// 命中（误差 ≤ 1 分）则用该分配替换逐行后验，confidence 提升。
  ReceiptEstimate _fromPrintedTax({
    required ReceiptInput input,
    required List<_LineMatch> matches,
    required List<RateHypothesis> universe,
    required List<String> notes,
    required bool reconciled,
    required int printedTaxCents,
  }) {
    final search = _searchAssignment(
      lines: input.lines,
      universe: universe,
      targetTaxCents: printedTaxCents,
    );

    final lineEstimates = <LineEstimate>[];
    if (search.bestErrorCents <= reconciliationToleranceCents) {
      notes.add('票面税额对齐：在离散税率组合中找到与票面税额 '
          '${_formatCents(printedTaxCents)} 相差不超过 1 分的分配'
          '（最优解 ${search.optimalCount} 个，误差 ${search.bestErrorCents} 分）。');
      for (var index = 0; index < input.lines.length; index++) {
        lineEstimates.add(
          _summarizeLine(
            line: input.lines[index],
            posterior: search.posteriors[index],
            basis: '票面税额分配搜索（对齐票面税额 '
                '${_formatCents(printedTaxCents)}）',
            partial: matches[index].partial,
          ),
        );
      }
    } else {
      notes.add('票面税额 ${_formatCents(printedTaxCents)} '
          '无法由行项税率组合解释（最优误差 ${search.bestErrorCents} 分），'
          '逐行后验保留分层结果，整票税额仍以票面为准。');
      final bayes = _bayesianLines(
        input: input,
        matches: matches,
        universe: universe,
        merchant: input.merchantEvidence,
        merchantIsWeak: input.merchantEvidence?.hasRateDispersion ?? false,
      );
      lineEstimates.addAll(bayes.lines);
    }

    return _assemble(
      input: input,
      lineEstimates: lineEstimates,
      notes: notes,
      strongestEvidence: EstimateEvidence.facePrintedTax,
      reconciled: reconciled,
      exactTotalTaxCents: printedTaxCents,
    );
  }

  /// 票面自校验：不含税 + 税额 == 合计（容差 1 分）。返回是否自洽。
  bool _checkPrintedTotals(ReceiptInput input, List<String> notes) {
    final net = input.printedNetCents;
    final tax = input.printedTaxCents;
    final total = input.printedTotalCents;
    if (net == null || tax == null || total == null) return true;
    final sum = net + tax;
    final difference = (sum - total).abs();
    if (difference <= reconciliationToleranceCents) {
      notes.add('票面自校验：不含税 ${_formatCents(net)} + 税额 '
          '${_formatCents(tax)} = ${_formatCents(sum)}，'
          '与合计 ${_formatCents(total)} 一致（容差 1 分）。');
      return true;
    }
    notes.add('票面自校验失败：不含税 ${_formatCents(net)} + 税额 '
        '${_formatCents(tax)} = ${_formatCents(sum)}，'
        '与合计 ${_formatCents(total)} 相差 ${_formatCents(difference)}'
        '（超过 1 分容差）。');
    return false;
  }

  // -------------------------------------------------------------------------
  // 对账失败：整票单一税率
  // -------------------------------------------------------------------------

  /// 行项与合计对不上时放弃逐行归属，按整票单一税率估算。
  ///
  /// 金额只取票面合计（更可信），品类证据只能弱化使用（无法归到具体金额），
  /// 因此区间通常很宽——这正是「不输出精确值」的含义。
  ReceiptEstimate _fromRelaxedSingleRate({
    required ReceiptInput input,
    required List<_LineMatch> matches,
    required List<RateHypothesis> universe,
    required List<String> notes,
    required MerchantRateEvidence? merchant,
    required int lineSumCents,
    required int printedTotalCents,
  }) {
    notes.add('行项合计 ${_formatCents(lineSumCents)} 与票面合计 '
        '${_formatCents(printedTotalCents)} 相差 '
        '${_formatCents((printedTotalCents - lineSumCents).abs())}，'
        '超过 1 分容差：放弃逐行估算，改按整票单一税率估算。');

    final synthetic = ReceiptLine(
      name: '整票（行项与合计不符，按合计估算）',
      amountCents: printedTotalCents,
    );

    // 所有行项目标的并集，只给弱质量（无法把税率归到具体金额上）。
    final targets = <RateHypothesis>[];
    for (final match in matches) {
      for (final hypothesis in match.targets) {
        if (!targets.contains(hypothesis)) targets.add(hypothesis);
      }
    }

    final weights = <RateHypothesis, double>{};
    var usedPriceTail = false;
    for (final hypothesis in universe) {
      var weight = _taxpayerPrior(hypothesis) / _taxpayerPriorSum(universe);
      var merchantWeight = _merchantWeight(
        hypothesis,
        merchant,
        weak: true,
      );
      if (targets.contains(hypothesis)) {
        weight = 0.6 / targets.length * merchantWeight;
      } else if (hypothesis.consumptionTaxBasisPoints == 0 &&
          targets.any((target) =>
              target.vatBasisPoints == hypothesis.vatBasisPoints &&
              target.consumptionTaxBasisPoints > 0)) {
        weight = 0.6 *
            (1 - consumptionTaxApplicability) /
            targets.length *
            merchantWeight;
      } else {
        weight = 0.4 * weight * merchantWeight;
      }
      final priceTail = _priceTailWeight(hypothesis, synthetic);
      if (priceTail != 1) usedPriceTail = true;
      weights[hypothesis] = weight * priceTail;
    }

    final estimate = _summarizeLine(
      line: synthetic,
      posterior: _normalize(weights),
      basis: '整票估算（行项与合计不符，未逐行归类）',
      partial: matches.any((match) => match.partial),
    );

    return _assemble(
      input: input,
      lineEstimates: [estimate],
      notes: notes,
      strongestEvidence: _strongestEvidence(
        merchant: merchant,
        usedCategory: targets.isNotEmpty,
        usedPriceTail: usedPriceTail,
      ),
      reconciled: false,
      totalAmountOverride: printedTotalCents,
    );
  }

  // -------------------------------------------------------------------------
  // 普通路径：逐行贝叶斯
  // -------------------------------------------------------------------------

  _BayesResult _bayesianLines({
    required ReceiptInput input,
    required List<_LineMatch> matches,
    required List<RateHypothesis> universe,
    required MerchantRateEvidence? merchant,
    required bool merchantIsWeak,
  }) {
    final estimates = <LineEstimate>[];
    var usedPriceTail = false;
    var usedCategory = false;

    for (var index = 0; index < input.lines.length; index++) {
      final line = input.lines[index];
      final base = _basePrior(
        match: matches[index],
        universe: universe,
        certainty: _certaintyFor(matches[index]),
      );
      final weights = <RateHypothesis, double>{};
      var priceTailUsed = false;
      for (final hypothesis in universe) {
        final priceTail = _priceTailWeight(hypothesis, line);
        if (priceTail != 1) priceTailUsed = true;
        weights[hypothesis] = (base[hypothesis] ?? 0) *
            _merchantWeight(hypothesis, merchant, weak: merchantIsWeak) *
            priceTail;
      }
      if (priceTailUsed) usedPriceTail = true;
      if (matches[index].matched) usedCategory = true;
      estimates.add(
        _summarizeLine(
          line: line,
          posterior: _normalize(weights),
          basis: _lineBasis(
            match: matches[index],
            usedMerchant: merchant != null && merchant.invoiceCount > 0,
            usedPriceTail: priceTailUsed,
          ),
          partial: matches[index].partial,
        ),
      );
    }

    return _BayesResult(
      lines: estimates,
      usedPriceTail: usedPriceTail,
      usedCategory: usedCategory,
    );
  }

  // -------------------------------------------------------------------------
  // 先验与似然
  // -------------------------------------------------------------------------

  double _certaintyFor(_LineMatch match) =>
      match.fromMerchant ? merchantCategoryCertainty : categoryMatchCertainty;

  /// L3 纳税人类型先验（未归一化权重）。
  ///
  /// 这是**主观基础概率**，不是统计结论：小规模纳税人户数占绝大多数，
  /// 但消费额集中在大商户，所以给小规模合计 0.45、一般纳税人合计 0.55。
  /// 任何一层证据（品类、商户、票面）都能把先验放大或压制 10 倍以上，
  /// 因此它只在完全没有证据时才主导结果。
  double _taxpayerPrior(RateHypothesis hypothesis) {
    if (hypothesis.consumptionTaxBasisPoints > 0) {
      // 没有品类证据时，含消费税的档位本身很少见。
      return 0.02;
    }
    switch (hypothesis.vatBasisPoints) {
      case 1300:
        return 0.22;
      case 900:
        return 0.18;
      case 600:
        return 0.15;
      case 100:
        return 0.30;
      case 300:
        return 0.10;
      case 0:
        return 0.05;
      default:
        // 票面出现的非标准档：给低权重，但不直接归零。
        return 0.08;
    }
  }

  double _taxpayerPriorSum(Iterable<RateHypothesis> universe) {
    var sum = 0.0;
    for (final hypothesis in universe) {
      sum += _taxpayerPrior(hypothesis);
    }
    return sum <= 0 ? 1 : sum;
  }

  /// 归一化先验分布 `p0(h)`。
  ///
  /// * 品类命中（L2）：`certainty` 的质量给命中档；命中档带从价消费税时，
  ///   按 [consumptionTaxApplicability] 把一部分分给「同增值税档不计消费税」变体；
  ///   剩余质量按 L3 先验分给其余档。
  /// * 未命中：直接是 L3 先验。
  Map<RateHypothesis, double> _basePrior({
    required _LineMatch match,
    required List<RateHypothesis> universe,
    required double certainty,
  }) {
    final result = <RateHypothesis, double>{};
    // 只在当前假说全集内部分配质量：票面只印了某一档增值税率时，
    // 品类派生的其它档位不在全集里，此时品类证据只能作废（退回 L3 先验），
    // 否则会出现"后验为空"的技术性失败。
    final targets =
        match.targets.where((target) => universe.contains(target)).toList();
    if (targets.isNotEmpty) {
      final perTarget = certainty / targets.length;
      for (final target in targets) {
        if (target.consumptionTaxBasisPoints > 0) {
          _addMass(result, target, perTarget * consumptionTaxApplicability);
          _addMass(
            result,
            target.withoutConsumptionTax(),
            perTarget * (1 - consumptionTaxApplicability),
          );
        } else {
          _addMass(result, target, perTarget);
        }
      }
    }

    var assigned = 0.0;
    for (final mass in result.values) {
      assigned += mass;
    }
    final remainder = math.max(0.0, 1 - assigned);

    final rest = universe.where((h) => !result.containsKey(h)).toList();
    final restPriorSum = _taxpayerPriorSum(rest);
    if (rest.isNotEmpty && remainder > 0) {
      for (final hypothesis in rest) {
        result[hypothesis] =
            remainder * _taxpayerPrior(hypothesis) / restPriorSum;
      }
    } else if (remainder > 0) {
      // 没有剩余档位可分配（如票面只允许同档假说）：按现有质量归一。
      final total = assigned <= 0 ? 1.0 : assigned;
      return {
        for (final entry in result.entries) entry.key: entry.value / total,
      };
    }
    return result;
  }

  void _addMass(
    Map<RateHypothesis, double> target,
    RateHypothesis hypothesis,
    double mass,
  ) {
    target[hypothesis] = (target[hypothesis] ?? 0) + mass;
  }

  /// L1 商户似然：多张发票的**对数**似然累加（避免 10+ 张后浮点下溢）。
  ///
  /// 单税率发票的 `税额/价税合计` 恰好等于 `(rv+rc)/(1+rv+rc)`；
  /// 但发票可能是多税率混合值、也可能是渠道价与票面价不一致，
  /// 所以每张发票用「窄（分位舍入）+ 宽（模型误差）」的混合成分：
  ///
  /// ```text
  /// L_i(h) = 0.75 · N(ln(share_h / share_i) ; 0, σ_round)
  ///         + 0.25 · N(ln(share_h / share_i) ; 0, σ_model)
  /// ```
  ///
  /// **多品类商户（`weak`）的证据必须被限幅**：此时商户率只是混合值，
  /// 最多只能把某档的权重压到 [weakMerchantFloor] 倍，
  /// 不能推翻 L2 的品类先验（否则「谁卖的」会压过「买了什么」，
  /// 违背证据层级）。单税率商户（`strong`）则不做此限幅——
  /// 一张实打实的发票和品类推断冲突时，应该以发票为准。
  double _merchantWeight(
    RateHypothesis hypothesis,
    MerchantRateEvidence? merchant, {
    required bool weak,
  }) {
    if (merchant == null || merchant.invoiceCount == 0) return 1;
    if (weak) {
      // 弱先验：跨发票取宽成分的平均似然，且限幅到 [floor, 1]。
      var logWeight = 0.0;
      for (final invoice in merchant.invoices) {
        final likelihood = _invoiceLikelihood(
          hypothesis.inclusiveTaxShare,
          invoice,
          weak: true,
        );
        logWeight += math.log(math.max(likelihood, 1e-6));
      }
      final averaged = math.exp(logWeight / merchant.invoices.length);
      return averaged.clamp(weakMerchantFloor, 1.0);
    }

    var logWeight = 0.0;
    for (final invoice in merchant.invoices) {
      final likelihood = _invoiceLikelihood(
        hypothesis.inclusiveTaxShare,
        invoice,
        weak: false,
      );
      if (likelihood <= 0) return merchantLikelihoodFloor;
      logWeight += math.log(likelihood);
      if (logWeight < -46) {
        // e^-46 ≈ 1e-20，已经低于噪声地板，直接截断。
        return merchantLikelihoodFloor;
      }
    }
    return math.max(merchantLikelihoodFloor, math.exp(logWeight));
  }

  /// 单张发票对某假说的似然。
  double _invoiceLikelihood(
    double theoreticalShare,
    MerchantInvoice invoice, {
    required bool weak,
  }) {
    final observedShare = invoice.taxShare;
    if (observedShare <= 0 && theoreticalShare <= 0) return 1;
    if (observedShare <= 0 || theoreticalShare <= 0) return 0;

    final logRatio = math.log(theoreticalShare / observedShare);
    double gaussian(double sigma) =>
        math.exp(-0.5 * math.pow(logRatio / sigma, 2).toDouble());

    // 分位四舍五入造成的相对误差上限：0.5 分 / 税额。
    final roundingSigma =
        (0.5 / math.max(1, invoice.taxCents)).clamp(0.004, 0.05);

    // 宽成分 σ：容忍「发票是混税率、或票面价与实付价不同」这类模型误差。
    const modelSigma = 0.08;

    if (weak) {
      // 多品类商户：只用很宽的成分（混合税率的不确定性很大）。
      return math.max(gaussian(0.3), 1e-6);
    }
    return 0.75 * gaussian(roundingSigma) + 0.25 * gaussian(modelSigma);
  }

  /// L4 价格尾数弱先验：小票含税价常见 `.00/.50/.90` 结尾，
  /// 说明商家以含税价为定价基准；此时反推出的不含税金额越整洁越支持该假说。
  ///
  /// 乘子上限 [priceTailMaxBoost]，永远压不过 L2 的品类证据。
  double _priceTailWeight(RateHypothesis hypothesis, ReceiptLine line) {
    final amountCents = line.amountCents;
    // 金额太小（不足 1 元）时尾数信息没有意义。
    if (amountCents < 100) return 1;
    final tail = amountCents % 100;
    final looksTaxInclusivePriced = tail == 0 || tail == 50 || tail == 90;
    if (!looksTaxInclusivePriced) return 1;
    final net = hypothesis.netCentsFor(amountCents);
    if (net % 100 == 0) return priceTailMaxBoost;
    if (net % 50 == 0) return 1.7;
    if (net % 10 == 0) return 1.3;
    return 0.85;
  }

  // -------------------------------------------------------------------------
  // 品类匹配
  // -------------------------------------------------------------------------

  _LineMatch _matchLine(ReceiptLine line, String? merchantName) {
    final byItem = _matchText(line.name);
    if (byItem.matched) return byItem;
    if (merchantName == null || merchantName.trim().isEmpty) {
      return _LineMatch.empty;
    }
    final byMerchant = _matchText(merchantName);
    if (!byMerchant.matched) return _LineMatch.empty;
    return _LineMatch(
      targets: byMerchant.targets,
      categoryNames: byMerchant.categoryNames,
      legalBasis: byMerchant.legalBasis,
      fromMerchant: true,
      partial: byMerchant.partial,
    );
  }

  _LineMatch _matchText(String text) {
    final categories = matchCategories(text);
    if (categories.isEmpty) return _LineMatch.empty;
    final targets = <RateHypothesis>[];
    final names = <String>[];
    for (final category in categories) {
      final hypothesis = LegalRateHypotheses.forCategory(category);
      if (!targets.contains(hypothesis)) {
        targets.add(hypothesis);
        names.add(category.name);
      }
    }
    return _LineMatch(
      targets: targets,
      categoryNames: names,
      legalBasis: categories.first.legalBasis,
      fromMerchant: false,
      partial: categories.any(_hasPartialConsumptionTax),
    );
  }

  Iterable<String> _categoryStrings(TaxCategory category) sync* {
    yield category.name;
    yield* category.keywords;
    yield* category.examples;
  }

  bool _hasPartialConsumptionTax(TaxCategory category) {
    final config = category.consumptionTax;
    if (config == null) return false;
    switch (config.type) {
      case ConsumptionTaxType.adValorem:
        return false;
      case ConsumptionTaxType.specific:
        return true;
      case ConsumptionTaxType.composite:
        return config.compositeAmountPerUnit != null;
    }
  }

  // -------------------------------------------------------------------------
  // 票面税额分配搜索（b）
  // -------------------------------------------------------------------------

  /// 在离散假说组合上搜索使 `|Σ tax_i(r_i) − T|` 最小的分配。
  ///
  /// 行项少时枚举所有组合；行项多时贪心 + 局部搜索。
  /// 多个并列最优解时按出现次数取边际后验，而不是武断选一个。
  _AssignmentSearch _searchAssignment({
    required List<ReceiptLine> lines,
    required List<RateHypothesis> universe,
    required int targetTaxCents,
  }) {
    final lineCount = lines.length;
    if (universe.isEmpty) {
      return _AssignmentSearch(
        posteriors: List.generate(lineCount, (_) => const {}),
        bestErrorCents: 0,
        optimalCount: 0,
      );
    }

    if (_canEnumerate(universe.length, lineCount)) {
      final counts = List.generate(
        lineCount,
        (_) => <RateHypothesis, int>{},
      );
      final pick = List<int>.filled(lineCount, 0);
      var bestError = -1;
      var optimalCount = 0;

      void record() {
        for (var index = 0; index < lineCount; index++) {
          final hypothesis = universe[pick[index]];
          counts[index][hypothesis] = (counts[index][hypothesis] ?? 0) + 1;
        }
        optimalCount++;
      }

      void recurse(int index, int sum) {
        if (index == lineCount) {
          final error = (sum - targetTaxCents).abs();
          if (bestError < 0 || error < bestError) {
            bestError = error;
            optimalCount = 0;
            for (final counter in counts) {
              counter.clear();
            }
            record();
          } else if (error == bestError) {
            record();
          }
          return;
        }
        for (var hypothesisIndex = 0;
            hypothesisIndex < universe.length;
            hypothesisIndex++) {
          pick[index] = hypothesisIndex;
          recurse(
            index + 1,
            sum +
                universe[hypothesisIndex].taxCentsFor(lines[index].amountCents),
          );
        }
      }

      recurse(0, 0);

      final posteriors = <Map<RateHypothesis, double>>[
        for (final counter in counts)
          {
            for (final entry in counter.entries)
              entry.key: entry.value / optimalCount,
          },
      ];
      return _AssignmentSearch(
        posteriors: posteriors,
        bestErrorCents: bestError < 0 ? 0 : bestError,
        optimalCount: optimalCount,
      );
    }

    // 贪心 + 局部搜索（行项多时的确定性近似）。
    final pick = List<int>.filled(lineCount, 0);
    for (var index = 0; index < lineCount; index++) {
      var bestIndex = 0;
      var bestScore = -1.0;
      for (var hypothesisIndex = 0;
          hypothesisIndex < universe.length;
          hypothesisIndex++) {
        final score = _taxpayerPrior(universe[hypothesisIndex]);
        if (score > bestScore) {
          bestScore = score;
          bestIndex = hypothesisIndex;
        }
      }
      pick[index] = bestIndex;
    }

    int errorOf() {
      var sum = 0;
      for (var index = 0; index < lineCount; index++) {
        sum += universe[pick[index]].taxCentsFor(lines[index].amountCents);
      }
      return (sum - targetTaxCents).abs();
    }

    var currentError = errorOf();
    for (var iteration = 0; iteration < 12; iteration++) {
      var improved = false;
      for (var index = 0; index < lineCount; index++) {
        final original = pick[index];
        var bestChoice = original;
        var bestChoiceError = currentError;
        for (var hypothesisIndex = 0;
            hypothesisIndex < universe.length;
            hypothesisIndex++) {
          if (hypothesisIndex == original) continue;
          pick[index] = hypothesisIndex;
          final trialError = errorOf();
          if (trialError < bestChoiceError) {
            bestChoiceError = trialError;
            bestChoice = hypothesisIndex;
          }
          pick[index] = original;
        }
        if (bestChoiceError < currentError) {
          pick[index] = bestChoice;
          currentError = bestChoiceError;
          improved = true;
        }
      }
      if (!improved) break;
    }

    final posteriors = <Map<RateHypothesis, double>>[
      for (var index = 0; index < lineCount; index++)
        {universe[pick[index]]: 1.0},
    ];
    return _AssignmentSearch(
      posteriors: posteriors,
      bestErrorCents: currentError,
      optimalCount: 1,
    );
  }

  bool _canEnumerate(int universeSize, int lineCount) {
    if (lineCount > maxEnumeratedLines) return false;
    var combinations = 1;
    for (var index = 0; index < lineCount; index++) {
      combinations *= universeSize;
      if (combinations > maxEnumerationCombinations) return false;
    }
    return true;
  }

  // -------------------------------------------------------------------------
  // 汇总：期望值 / HPD 区间 / 置信度
  // -------------------------------------------------------------------------

  LineEstimate _summarizeLine({
    required ReceiptLine line,
    required Map<RateHypothesis, double> posterior,
    required String basis,
    required bool partial,
  }) {
    final entries = posterior.entries.toList();
    if (entries.isEmpty) {
      throw StateError('后验为空：${line.name} 没有任何可用假说');
    }

    var expectedTax = 0.0;
    var expectedVat = 0.0;
    var expectedConsumptionTax = 0.0;
    var expectedNet = 0.0;
    final byTaxValue = <int, double>{};
    for (final entry in entries) {
      final probability = entry.value;
      final hypothesis = entry.key;
      final tax = hypothesis.taxCentsFor(line.amountCents);
      expectedTax += probability * tax;
      expectedVat += probability * hypothesis.vatCentsFor(line.amountCents);
      expectedConsumptionTax +=
          probability * hypothesis.consumptionTaxCentsFor(line.amountCents);
      expectedNet += probability * hypothesis.netCentsFor(line.amountCents);
      byTaxValue[tax] = (byTaxValue[tax] ?? 0) + probability;
    }

    final taxValues = byTaxValue.keys.toList()..sort();
    final taxProbabilities = [
      for (final value in taxValues) byTaxValue[value]!
    ];
    final interval = _shortestInterval(taxValues, taxProbabilities);
    final mode = entries.reduce((a, b) => b.value > a.value ? b : a).key;
    var mostLikelyTax = taxValues.first;
    var mostLikelyProbability = -1.0;
    for (final value in taxValues) {
      final probability = byTaxValue[value]!;
      if (probability > mostLikelyProbability + 1e-12) {
        mostLikelyProbability = probability;
        mostLikelyTax = value;
      }
    }

    return LineEstimate(
      line: line,
      posterior: posterior,
      expectedTaxCents: expectedTax.round(),
      mostLikelyTaxCents: mostLikelyTax,
      intervalLowCents: interval.low,
      intervalHighCents: interval.high,
      confidence: _normalizedConfidence(taxValues, taxProbabilities),
      basis: basis,
      mode: mode,
      expectedVatCents: expectedVat.round(),
      expectedConsumptionTaxCents: expectedConsumptionTax.round(),
      expectedNetCents: expectedNet.round(),
      partial: partial,
    );
  }

  ReceiptEstimate _assemble({
    required ReceiptInput input,
    required List<LineEstimate> lineEstimates,
    required List<String> notes,
    required EstimateEvidence strongestEvidence,
    required bool reconciled,
    int? exactTotalTaxCents,
    int? totalAmountOverride,
  }) {
    final totalAmountCents = totalAmountOverride ??
        input.lines.fold<int>(0, (sum, line) => sum + line.amountCents);

    int totalTaxCents;
    int mostLikelyTotalTaxCents;
    int intervalLowCents;
    int intervalHighCents;
    double confidence;

    if (exactTotalTaxCents != null) {
      // 票面印了税额且票面自洽：整票以票面为准。
      totalTaxCents = exactTotalTaxCents;
      mostLikelyTotalTaxCents = exactTotalTaxCents;
      intervalLowCents = totalTaxCents;
      intervalHighCents = totalTaxCents;
      confidence = 1;
    } else if (lineEstimates.length == 1) {
      final only = lineEstimates.single;
      totalTaxCents = only.expectedTaxCents;
      mostLikelyTotalTaxCents = only.mostLikelyTaxCents;
      intervalLowCents = only.intervalLowCents;
      intervalHighCents = only.intervalHighCents;
      confidence = only.confidence;
    } else {
      totalTaxCents = lineEstimates.fold<int>(
          0, (sum, line) => sum + line.expectedTaxCents);
      mostLikelyTotalTaxCents = lineEstimates.fold<int>(
        0,
        (sum, line) => sum + line.mostLikelyTaxCents,
      );
      final distribution = _convolveTotal(lineEstimates);
      if (distribution == null) {
        intervalLowCents = lineEstimates.fold<int>(
          0,
          (sum, line) => sum + line.intervalLowCents,
        );
        intervalHighCents = lineEstimates.fold<int>(
          0,
          (sum, line) => sum + line.intervalHighCents,
        );
        confidence = lineEstimates
            .map((line) => line.confidence)
            .reduce((a, b) => math.min(a, b));
        notes.add('行项较多，整票区间按逐行 95% 区间求和（保守外扩），'
            '置信度取逐行最小值。');
      } else {
        final values = distribution.keys.toList()..sort();
        final probabilities = [
          for (final value in values) distribution[value]!,
        ];
        final interval = _shortestInterval(values, probabilities);
        intervalLowCents = interval.low;
        intervalHighCents = interval.high;
        confidence = _normalizedConfidence(values, probabilities);
        // 整票「最可能」取卷积分布的众数，而不是逐行众数之和。
        var bestProbability = -1.0;
        for (var index = 0; index < values.length; index++) {
          if (probabilities[index] > bestProbability + 1e-12) {
            bestProbability = probabilities[index];
            mostLikelyTotalTaxCents = values[index];
          }
        }
      }
    }

    final insufficient = confidence < insufficientConfidenceThreshold;
    if (insufficient && exactTotalTaxCents == null) {
      notes.add('后验过于分散：confidence='
          '${confidence.toStringAsFixed(3)} < '
          '${insufficientConfidenceThreshold.toStringAsFixed(1)}，'
          '按仓库铁律不输出数字。');
    }

    return ReceiptEstimate(
      lines: List.unmodifiable(lineEstimates),
      totalTaxCents: totalTaxCents,
      mostLikelyTotalTaxCents: mostLikelyTotalTaxCents,
      intervalLowCents: intervalLowCents,
      intervalHighCents: intervalHighCents,
      strongestEvidence: strongestEvidence,
      notes: List.unmodifiable(notes),
      insufficient: insufficient,
      confidence: confidence,
      reconciled: reconciled,
      partial: lineEstimates.any((line) => line.partial),
      totalAmountCents: totalAmountCents,
      merchantName: input.merchantName,
    );
  }

  /// 逐行税额分布卷积，得到整票税额分布。行数过多时返回 null（改用保守外扩）。
  Map<int, double>? _convolveTotal(List<LineEstimate> lines) {
    if (lines.length > maxConvolutionLines) return null;
    var distribution = <int, double>{0: 1.0};
    for (final line in lines) {
      final perLine = <int, double>{};
      for (final entry in line.posterior.entries) {
        final tax = entry.key.taxCentsFor(line.line.amountCents);
        perLine[tax] = (perLine[tax] ?? 0) + entry.value;
      }
      final next = <int, double>{};
      for (final left in distribution.entries) {
        for (final right in perLine.entries) {
          final key = left.key + right.key;
          next[key] = (next[key] ?? 0) + left.value * right.value;
        }
      }
      distribution = next;
      if (distribution.length > 20000) return null;
    }
    return distribution;
  }

  /// 覆盖 [targetIntervalMass] 概率的**最短**连续区间（最高后验密度，可非对称）。
  ({int low, int high}) _shortestInterval(
    List<int> values,
    List<double> probabilities,
  ) {
    assert(values.length == probabilities.length && values.isNotEmpty);
    var bestLow = values.first;
    var bestHigh = values.last;
    var bestWidth = bestHigh - bestLow;
    var bestMass = 0.0;
    final count = values.length;
    for (var start = 0; start < count; start++) {
      var mass = 0.0;
      for (var end = start; end < count; end++) {
        mass += probabilities[end];
        if (mass + 1e-12 >= targetIntervalMass) {
          final width = values[end] - values[start];
          final better = width < bestWidth ||
              (width == bestWidth && mass > bestMass + 1e-12);
          if (better) {
            bestWidth = width;
            bestMass = mass;
            bestLow = values[start];
            bestHigh = values[end];
          }
          break;
        }
      }
    }
    return (low: bestLow, high: bestHigh);
  }

  /// 1 − 归一化后验熵；单点分布时为 1.0。
  double _normalizedConfidence(
    List<int> values,
    List<double> probabilities,
  ) {
    if (values.length <= 1) return 1;
    var entropy = 0.0;
    for (final probability in probabilities) {
      if (probability > 0) {
        entropy -= probability * math.log(probability);
      }
    }
    final maxEntropy = math.log(values.length);
    if (maxEntropy <= 0) return 1;
    return (1 - entropy / maxEntropy).clamp(0.0, 1.0);
  }

  // -------------------------------------------------------------------------
  // 杂项
  // -------------------------------------------------------------------------

  List<RateHypothesis> _buildUniverse(
    ReceiptInput input,
    List<_LineMatch> matches,
  ) {
    final universe = <RateHypothesis>[];
    void add(RateHypothesis hypothesis) {
      if (!universe.contains(hypothesis)) universe.add(hypothesis);
    }

    for (final hypothesis in LegalRateHypotheses.standard) {
      add(hypothesis);
    }
    for (final match in matches) {
      for (final hypothesis in match.targets) {
        add(hypothesis);
        add(hypothesis.withoutConsumptionTax());
      }
    }
    final printedRate = input.printedVatRate;
    if (printedRate != null) {
      add(LegalRateHypotheses.fromPrintedRate(printedRate));
    }
    return universe;
  }

  /// 丢弃量级可忽略的假说后再归一化，避免上溢/下溢噪声。
  Map<RateHypothesis, double> _normalize(
    Map<RateHypothesis, double> weights,
  ) {
    if (weights.isEmpty) return const {};
    var maxWeight = 0.0;
    for (final weight in weights.values) {
      maxWeight = math.max(maxWeight, weight);
    }
    if (maxWeight <= 0) return const {};
    final floor = maxWeight * 1e-9;
    final cleaned = <RateHypothesis, double>{};
    for (final entry in weights.entries) {
      if (entry.value > floor) cleaned[entry.key] = entry.value;
    }
    var total = 0.0;
    for (final weight in cleaned.values) {
      total += weight;
    }
    if (total <= 0) return cleaned;
    return {
      for (final entry in cleaned.entries) entry.key: entry.value / total,
    };
  }

  int _distinctTargetCount(List<_LineMatch> matches) {
    final targets = <RateHypothesis>[];
    for (final match in matches) {
      for (final hypothesis in match.targets) {
        if (!targets.contains(hypothesis)) targets.add(hypothesis);
      }
    }
    return targets.length;
  }

  void _addMerchantNotes(
    List<String> notes,
    MerchantRateEvidence? merchant,
    bool weak,
    bool mixedLineCategories,
  ) {
    if (merchant == null || merchant.invoiceCount == 0) return;
    final label = merchant.isMeasured
        ? '实测（≥${MerchantRateEvidence.measuredThreshold} 张）'
        : '已观测 ${merchant.invoiceCount} 张';
    notes.add('商户「${merchant.merchantName}」$label：'
        '有效税率 ${_formatPercent(merchant.weightedRate)}，作为税率似然。');
    if (merchant.hasRateDispersion) {
      notes.add('该商户历史发票有效税率不一致'
          '（离散度 ${_formatPercent(merchant.rateDispersion)}），'
          '属多品类商户，实测率降级为弱先验。');
    }
    if (mixedLineCategories) {
      notes.add('本张小票行项指向多个税率档，商户实测率不能逐行套用，'
          '降级为弱先验。');
    }
    if (weak) {
      notes.add('商户证据带宽已放宽，避免对多品类商户过度自信。');
    }
  }

  String _lineBasis({
    required _LineMatch match,
    required bool usedMerchant,
    required bool usedPriceTail,
  }) {
    final parts = <String>[];
    if (match.matched) {
      final name = match.categoryNames.join('/');
      final law = match.legalBasis ?? '法定税率';
      final via = match.fromMerchant ? '商户名推断' : '品名匹配';
      parts.add('$via「$name」（$law）');
    } else {
      parts.add('未匹配品类，按纳税人类型先验');
    }
    if (usedMerchant) parts.add('商户实测率似然');
    if (usedPriceTail) parts.add('价格尾数弱支持');
    return parts.join('；');
  }

  EstimateEvidence _strongestEvidence({
    required MerchantRateEvidence? merchant,
    required bool usedCategory,
    required bool usedPriceTail,
  }) {
    if (merchant != null && merchant.invoiceCount > 0) {
      return merchant.isMeasured
          ? EstimateEvidence.merchantMeasured
          : EstimateEvidence.merchantObserved;
    }
    if (usedCategory) return EstimateEvidence.categoryPrior;
    if (usedPriceTail) return EstimateEvidence.priceTailPrior;
    return EstimateEvidence.taxpayerTypePrior;
  }
}
