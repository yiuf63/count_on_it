import 'indirect_tax_models.dart';

/// LLM 分类置信度
enum ClassificationConfidence {
  high, // 高：明确匹配到知识库税目
  medium, // 中：合理推断但有不确定性
  low, // 低：信息不足，猜测成分大
}

/// 纳税人类型
enum TaxpayerType {
  general, // 一般纳税人
  smallScale, // 小规模纳税人
  unknown, // 无法判断
}

/// 单项商品/服务的分类结果
class ItemClassification {
  /// 商品/服务名称
  final String name;

  /// 匹配到的知识库税目 ID（如 "goods_daily_cosmetics"）
  /// 为 null 表示未能匹配到已知税目
  final String? categoryId;

  /// 分类置信度
  final ClassificationConfidence confidence;

  const ItemClassification({
    required this.name,
    this.categoryId,
    this.confidence = ClassificationConfidence.low,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'category_id': categoryId,
        'confidence': confidence.name,
      };

  factory ItemClassification.fromJson(Map<String, dynamic> json) =>
      ItemClassification(
        name: json['name'] as String,
        categoryId: json['category_id'] as String?,
        confidence: ClassificationConfidence.values.firstWhere(
          (e) => e.name == json['confidence'],
          orElse: () => ClassificationConfidence.low,
        ),
      );
}

/// LLM 分类结果
///
/// LLM 仅负责语义理解和分类判断，不输出任何数值计算结果。
/// 数值计算由 TaxCalculationEngine 根据分类结果执行。
class LLMClassificationResult {
  /// 消费类型
  final ConsumptionType consumptionType;

  /// 商户信息
  final MerchantInfo? merchant;

  /// 纳税人类型判断
  final TaxpayerType taxpayerType;

  /// 纳税人类型判断理由
  final String? taxpayerTypeReasoning;

  /// 各商品/服务的分类
  final List<ItemClassification> items;

  /// 整体分类置信度
  final ClassificationConfidence confidence;

  /// LLM 的假设前提
  final List<String> assumptions;

  /// LLM 识别到的不确定因素
  final List<String> uncertainties;

  /// 需要用户澄清的问题
  final List<ClarificationQuestion> clarificationQuestions;

  const LLMClassificationResult({
    required this.consumptionType,
    this.merchant,
    this.taxpayerType = TaxpayerType.unknown,
    this.taxpayerTypeReasoning,
    this.items = const [],
    this.confidence = ClassificationConfidence.low,
    this.assumptions = const [],
    this.uncertainties = const [],
    this.clarificationQuestions = const [],
  });

  /// 主要税目 ID（取第一个有 categoryId 的 item）
  String? get primaryCategoryId {
    for (final item in items) {
      if (item.categoryId != null) return item.categoryId;
    }
    return null;
  }

  /// 所有 item 是否都匹配到了知识库税目
  bool get allItemsVerified =>
      items.isNotEmpty && items.every((item) => item.categoryId != null);

  /// 是否有足够信息进行计算
  bool get hasSufficientInfo =>
      primaryCategoryId != null &&
      taxpayerType != TaxpayerType.unknown &&
      confidence != ClassificationConfidence.low;

  Map<String, dynamic> toJson() => {
        'consumption_type': consumptionType.name,
        'merchant': merchant?.toJson(),
        'taxpayer_type': taxpayerType.name,
        'taxpayer_type_reasoning': taxpayerTypeReasoning,
        'items': items.map((i) => i.toJson()).toList(),
        'confidence': confidence.name,
        'assumptions': assumptions,
        'uncertainties': uncertainties,
        'clarification_questions':
            clarificationQuestions.map((q) => q.toJson()).toList(),
      };

  factory LLMClassificationResult.fromJson(Map<String, dynamic> json) =>
      LLMClassificationResult(
        consumptionType: ConsumptionType.values.firstWhere(
          (e) => e.name == json['consumption_type'],
          orElse: () => ConsumptionType.unknown,
        ),
        merchant: json['merchant'] != null
            ? MerchantInfo.fromJson(json['merchant'] as Map<String, dynamic>)
            : null,
        taxpayerType: TaxpayerType.values.firstWhere(
          (e) => e.name == json['taxpayer_type'],
          orElse: () => TaxpayerType.unknown,
        ),
        taxpayerTypeReasoning: json['taxpayer_type_reasoning'] as String?,
        items: (json['items'] as List?)
                ?.map((i) =>
                    ItemClassification.fromJson(i as Map<String, dynamic>))
                .toList() ??
            [],
        confidence: ClassificationConfidence.values.firstWhere(
          (e) => e.name == json['confidence'],
          orElse: () => ClassificationConfidence.low,
        ),
        assumptions: (json['assumptions'] as List?)?.cast<String>() ?? [],
        uncertainties: (json['uncertainties'] as List?)?.cast<String>() ?? [],
        clarificationQuestions: (json['clarification_questions'] as List?)
                ?.map((q) =>
                    ClarificationQuestion.fromJson(q as Map<String, dynamic>))
                .toList() ??
            [],
      );
}
