import 'indirect_tax_models.dart';
import 'llm_classification_result.dart';
import 'policy_model.dart';
import 'tax_knowledge_base.dart';

/// 集中式税额计算引擎
///
/// 所有数值计算的唯一权威来源。
/// LLM、本地规则等模块仅负责分类判断，计算一律由此引擎执行。
class TaxCalculationEngine {
  final TaxKnowledgeBase _knowledgeBase;

  TaxCalculationEngine({TaxKnowledgeBase? knowledgeBase})
      : _knowledgeBase = knowledgeBase ?? TaxKnowledgeBase.current;

  /// 根据知识库税目 ID 计算税额
  ///
  /// 用于知识库直接匹配或 LLM 分类后的计算。
  IndirectTaxResult? calculateFromCategoryId({
    required ConsumptionInput input,
    required String categoryId,
    required ResultSource source,
    TaxpayerType taxpayerType = TaxpayerType.unknown,
    List<String> assumptions = const [],
    UrbanLevel urbanLevel = UrbanLevel.urban,
  }) {
    final category = _knowledgeBase.getById(categoryId);
    if (category == null) return null;

    return calculateFromCategory(
      input: input,
      category: category,
      source: source,
      taxpayerType: taxpayerType,
      assumptions: assumptions,
      urbanLevel: urbanLevel,
    );
  }

  /// 根据 TaxCategory 计算税额
  IndirectTaxResult calculateFromCategory({
    required ConsumptionInput input,
    required TaxCategory category,
    required ResultSource source,
    TaxpayerType taxpayerType = TaxpayerType.unknown,
    List<String> assumptions = const [],
    UrbanLevel urbanLevel = UrbanLevel.urban,
  }) {
    final resolvedRate = _resolveVATRate(category, taxpayerType);
    if (resolvedRate == null) {
      // 无法确定税率（纳税人类型未知且税率因类型而异）
      return IndirectTaxResult.insufficient(
        input: input,
        reason:
            '无法确定纳税人类型，增值税率可能为 ${(category.vatRate * 100).toInt()}%（一般纳税人）或 3%（小规模纳税人）',
        suggestedActions: ['扫描发票获取精确数据', '确认商户纳税人类型'],
        consumptionType: _inferConsumptionType(category),
        merchant: input.merchantName != null
            ? MerchantInfo(name: input.merchantName!, type: category.name)
            : null,
      );
    }

    final netAmount = input.paidAmount / (1 + resolvedRate);
    final vatAmount = input.paidAmount - netAmount;
    final allAssumptions = [...assumptions];

    // 增值税
    final vat = TaxDetail(
      amount: vatAmount,
      rate: resolvedRate,
      rateDescription:
          '${(resolvedRate * 100).toStringAsFixed(resolvedRate == 0.03 ? 0 : 0)}%',
      calculationMethod:
          '价税分离：${input.paidAmount.toStringAsFixed(2)} / (1 + ${(resolvedRate * 100).toInt()}%)',
    );

    // 消费税
    TaxDetail? consumptionTax;
    if (category.consumptionTax != null) {
      consumptionTax = _estimateConsumptionTax(
        netAmount: netAmount,
        config: category.consumptionTax!,
        allAssumptions: allAssumptions,
      );
    }

    // 附加税（税基 = 增值税 + 消费税）
    final surchargeBase = vatAmount + (consumptionTax?.amount ?? 0);
    final surcharges = calculateSurcharges(surchargeBase, urbanLevel);

    final totalTax =
        vatAmount + (consumptionTax?.amount ?? 0) + surcharges.total;

    return IndirectTaxResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      input: input,
      grade: ResultGrade.estimated,
      source: source,
      confidence: _evaluateConfidence(source, taxpayerType, consumptionTax),
      consumptionType: _inferConsumptionType(category),
      merchant: input.merchantName != null
          ? MerchantInfo(name: input.merchantName!, type: category.name)
          : null,
      vat: vat,
      consumptionTax: consumptionTax,
      surcharges: surcharges,
      totalIndirectTax: totalTax,
      taxRatio: totalTax / input.paidAmount,
      assumptions: allAssumptions,
      legalReferences: [
        LegalReference(
          documentName: category.legalBasis,
          documentId: '',
          effectiveDate: DateTime.now(),
        ),
      ],
    );
  }

  /// 根据 LLM 分类结果计算税额
  IndirectTaxResult calculateFromClassification({
    required ConsumptionInput input,
    required LLMClassificationResult classification,
    UrbanLevel urbanLevel = UrbanLevel.urban,
  }) {
    final categoryId = classification.primaryCategoryId;
    if (categoryId == null) {
      return IndirectTaxResult.insufficient(
        input: input,
        reason: 'LLM 未能将消费匹配到已知税目',
        suggestedActions: ['扫描发票获取精确数据', '手动选择消费类别'],
        consumptionType: classification.consumptionType,
        merchant: classification.merchant,
        clarificationQuestions: classification.clarificationQuestions.isNotEmpty
            ? classification.clarificationQuestions
            : null,
      );
    }

    final result = calculateFromCategoryId(
      input: input,
      categoryId: categoryId,
      source: ResultSource.llmClassifier,
      taxpayerType: classification.taxpayerType,
      assumptions: classification.assumptions,
      urbanLevel: urbanLevel,
    );

    return result ??
        IndirectTaxResult.insufficient(
          input: input,
          reason: 'LLM 返回的税目 ID "$categoryId" 在知识库中不存在',
          suggestedActions: ['扫描发票获取精确数据'],
          consumptionType: classification.consumptionType,
          merchant: classification.merchant,
        );
  }

  /// 根据发票数据计算（发票已提供 VAT 金额，仅需计算附加税）
  IndirectTaxResult calculateFromInvoice({
    required ConsumptionInput input,
    required double taxAmount,
    required double amountExcludingTax,
    UrbanLevel urbanLevel = UrbanLevel.urban,
  }) {
    final surcharges = calculateSurcharges(taxAmount, urbanLevel);
    final totalTax = taxAmount + surcharges.total;
    final totalAmount = amountExcludingTax + taxAmount;

    return IndirectTaxResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      input: input,
      grade: ResultGrade.confirmed,
      source: ResultSource.invoice,
      confidence: 1.0,
      consumptionType: ConsumptionType.goods,
      vat: TaxDetail(
        amount: taxAmount,
        rate: totalAmount > 0 ? taxAmount / amountExcludingTax : 0,
        rateDescription: '法定税额',
        calculationMethod: '发票直接提取',
      ),
      surcharges: surcharges,
      totalIndirectTax: totalTax,
      taxRatio: totalAmount > 0 ? totalTax / totalAmount : 0,
      legalReferences: [
        LegalReference(
          documentName: '中华人民共和国发票管理办法',
          documentId: '',
          effectiveDate: DateTime.now(),
        ),
      ],
    );
  }

  /// 计算附加税（公共方法，消除重复）
  SurchargeDetail calculateSurcharges(double taxBase,
      [UrbanLevel urbanLevel = UrbanLevel.urban]) {
    final urbanRate = _getUrbanRate(urbanLevel);
    const educationRate = 0.03;
    const localEducationRate = 0.02;

    return SurchargeDetail(
      urbanMaintenance: taxBase * urbanRate,
      education: taxBase * educationRate,
      localEducation: taxBase * localEducationRate,
      urbanRate: urbanRate,
    );
  }

  /// 确定增值税率
  ///
  /// 一般纳税人使用知识库中的税率（13%/9%/6%），
  /// 小规模纳税人统一使用 3%，
  /// 未知类型返回 null（无法可靠计算）。
  double? _resolveVATRate(TaxCategory category, TaxpayerType taxpayerType) {
    switch (taxpayerType) {
      case TaxpayerType.general:
        return category.vatRate;
      case TaxpayerType.smallScale:
        return 0.03;
      case TaxpayerType.unknown:
        // 如果是服务业（6%），与小规模（3%）差异大，无法确定
        // 如果是标准商品（13%），与小规模（3%）差异更大
        // 保守策略：一律返回 null，要求进一步信息
        return null;
    }
  }

  /// 估算消费税（诚实处理）
  TaxDetail? _estimateConsumptionTax({
    required double netAmount,
    required ConsumptionTaxConfig config,
    required List<String> allAssumptions,
  }) {
    switch (config.type) {
      case ConsumptionTaxType.adValorem:
        // 从价计征：可以从零售价估算，但需标注为转嫁估算
        if (config.rate == null) return null;
        final amount = netAmount * config.rate!;
        allAssumptions.add(
          '消费税为转嫁估算：实际在生产环节征收，零售价中的消费税占比取决于渠道加价',
        );
        return TaxDetail(
          amount: amount,
          rate: config.rate!,
          rateDescription:
              '从价 ${(config.rate! * 100).toStringAsFixed(0)}%（转嫁估算）',
          calculationMethod:
              '不含税价 × ${(config.rate! * 100).toStringAsFixed(0)}%',
          isTransferEstimate: true,
        );

      case ConsumptionTaxType.specific:
        // 从量计征：需要实际数量，无法从金额估算
        allAssumptions.add('从量计征消费税需要数量信息，当前无法估算');
        return TaxDetail(
          amount: 0,
          rate: 0,
          rateDescription: '从量计征（需数量信息）',
          calculationMethod:
              '${config.amountPerUnit ?? 0} 元/${config.unit ?? '单位'} × 数量',
          isPartial: true,
        );

      case ConsumptionTaxType.composite:
        // 复合计征：从价部分可估算，从量部分无法估算
        double amount = 0;
        final parts = <String>[];

        if (config.compositeRate != null) {
          amount = netAmount * config.compositeRate!;
          parts.add('从价 ${(config.compositeRate! * 100).toStringAsFixed(0)}%');
        }

        // 从量部分无法估算
        if (config.compositeAmountPerUnit != null) {
          parts.add('从量部分需数量信息');
          allAssumptions.add('复合计征消费税仅计算了从价部分，从量部分需要数量信息');
        }

        return TaxDetail(
          amount: amount,
          rate: config.compositeRate ?? 0,
          rateDescription: parts.join(' + '),
          calculationMethod:
              '仅从价部分：不含税价 × ${(config.compositeRate ?? 0) * 100}%',
          isTransferEstimate: true,
          isPartial: config.compositeAmountPerUnit != null,
        );
    }
  }

  /// 获取城建税率
  double _getUrbanRate(UrbanLevel level) {
    switch (level) {
      case UrbanLevel.urban:
        return 0.07;
      case UrbanLevel.county:
        return 0.05;
      case UrbanLevel.rural:
        return 0.01;
    }
  }

  /// 规则化置信度评估
  double _evaluateConfidence(
    ResultSource source,
    TaxpayerType taxpayerType,
    TaxDetail? consumptionTax,
  ) {
    double base;
    switch (source) {
      case ResultSource.invoice:
        base = 1.0;
      case ResultSource.knowledgeBase:
        base = 0.85;
      case ResultSource.llmClassifier:
        base = 0.75;
      case ResultSource.localRule:
        base = 0.7;
      case ResultSource.cached:
        base = 0.8;
      default:
        base = 0.5;
    }

    // 纳税人类型不确定时扣分
    if (taxpayerType == TaxpayerType.unknown) {
      base -= 0.15;
    }

    // 消费税为转嫁估算或部分计算时扣分
    if (consumptionTax != null) {
      if (consumptionTax.isTransferEstimate) base -= 0.05;
      if (consumptionTax.isPartial) base -= 0.1;
    }

    return base.clamp(0.0, 1.0);
  }

  /// 推断消费类型
  ConsumptionType _inferConsumptionType(TaxCategory category) {
    if (category.id.startsWith('service_')) {
      return ConsumptionType.service;
    }
    return ConsumptionType.goods;
  }
}
