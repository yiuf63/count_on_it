class VATRate {
  final String id;
  final double value;
  final String description;
  final String legalUri;

  VATRate({
    required this.id,
    required this.value,
    required this.description,
    required this.legalUri,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'value': value,
        'description': description,
        'legal_uri': legalUri,
      };

  factory VATRate.fromJson(Map<String, dynamic> json) => VATRate(
        id: json['id'] as String,
        value: (json['value'] as num).toDouble(),
        description: json['description'] as String,
        legalUri: json['legal_uri'] as String,
      );
}

class EduArticle {
  final String id;
  final String title;
  final String contentUri;

  EduArticle({
    required this.id,
    required this.title,
    required this.contentUri,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'content_uri': contentUri,
      };

  factory EduArticle.fromJson(Map<String, dynamic> json) => EduArticle(
        id: json['id'] as String,
        title: json['title'] as String,
        contentUri: json['content_uri'] as String,
      );
}

class PolicyConfig {
  final String version;
  final List<VATRate> rates;
  final List<EduArticle> articles;
  final List<TaxMatcher> matchers;

  /// 税率知识库（新增）
  final List<TaxCategory> categories;

  /// 附加税规则（新增）
  final SurchargeRules? surchargeRules;

  PolicyConfig({
    required this.version,
    required this.rates,
    required this.articles,
    required this.matchers,
    this.categories = const [],
    this.surchargeRules,
  });

  Map<String, dynamic> toJson() => {
        'version': version,
        'rates': rates.map((e) => e.toJson()).toList(),
        'articles': articles.map((e) => e.toJson()).toList(),
        'matchers': matchers.map((e) => e.toJson()).toList(),
        'categories': categories.map((e) => e.toJson()).toList(),
        'surcharge_rules': surchargeRules?.toJson(),
      };

  factory PolicyConfig.fromJson(Map<String, dynamic> json) => PolicyConfig(
        version: json['version'] as String,
        rates: (json['rates'] as List)
            .map((e) => VATRate.fromJson(e as Map<String, dynamic>))
            .toList(),
        articles: (json['articles'] as List)
            .map((e) => EduArticle.fromJson(e as Map<String, dynamic>))
            .toList(),
        matchers: (json['matchers'] != null)
            ? (json['matchers'] as List)
                .map((e) => TaxMatcher.fromJson(e as Map<String, dynamic>))
                .toList()
            : [],
        categories: (json['categories'] != null)
            ? (json['categories'] as List)
                .map((e) => TaxCategory.fromJson(e as Map<String, dynamic>))
                .toList()
            : [],
        surchargeRules: json['surcharge_rules'] != null
            ? SurchargeRules.fromJson(json['surcharge_rules'])
            : null,
      );
}

class TaxMatcher {
  final List<String> keywords;
  final String? targetType; // e.g., 'small_scale'
  final String? targetRateId; // e.g., 'r6'

  TaxMatcher({
    required this.keywords,
    this.targetType,
    this.targetRateId,
  });

  Map<String, dynamic> toJson() => {
        'keywords': keywords,
        if (targetType != null) 'target_type': targetType,
        if (targetRateId != null) 'target_rate_id': targetRateId,
      };

  factory TaxMatcher.fromJson(Map<String, dynamic> json) => TaxMatcher(
        keywords: List<String>.from(json['keywords'] as List),
        targetType: json['target_type'] as String?,
        targetRateId: json['target_rate_id'] as String?,
      );
}

/// 消费税计税方式
enum ConsumptionTaxType {
  adValorem, // 从价计征
  specific, // 从量计征
  composite, // 复合计征
}

/// 消费税配置
class ConsumptionTaxConfig {
  final ConsumptionTaxType type;

  /// 从价税率
  final double? rate;

  /// 从量税额
  final double? amountPerUnit;

  /// 单位
  final String? unit;

  /// 复合计税时的从价部分税率
  final double? compositeRate;

  /// 复合计税时的从量部分
  final double? compositeAmountPerUnit;

  ConsumptionTaxConfig({
    required this.type,
    this.rate,
    this.amountPerUnit,
    this.unit,
    this.compositeRate,
    this.compositeAmountPerUnit,
  });

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'rate': rate,
        'amount_per_unit': amountPerUnit,
        'unit': unit,
        'composite_rate': compositeRate,
        'composite_amount_per_unit': compositeAmountPerUnit,
      };

  factory ConsumptionTaxConfig.fromJson(Map<String, dynamic> json) =>
      ConsumptionTaxConfig(
        type: ConsumptionTaxType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => ConsumptionTaxType.adValorem,
        ),
        rate: (json['rate'] as num?)?.toDouble(),
        amountPerUnit: (json['amount_per_unit'] as num?)?.toDouble(),
        unit: json['unit'] as String?,
        compositeRate: (json['composite_rate'] as num?)?.toDouble(),
        compositeAmountPerUnit:
            (json['composite_amount_per_unit'] as num?)?.toDouble(),
      );
}

/// 价格阈值（用于区分高档商品）
class PriceThreshold {
  final double pricePerUnit;
  final String unit;
  final String? description;

  PriceThreshold({
    required this.pricePerUnit,
    required this.unit,
    this.description,
  });

  Map<String, dynamic> toJson() => {
        'price_per_unit': pricePerUnit,
        'unit': unit,
        'description': description,
      };

  factory PriceThreshold.fromJson(Map<String, dynamic> json) => PriceThreshold(
        pricePerUnit: (json['price_per_unit'] as num).toDouble(),
        unit: json['unit'] as String,
        description: json['description'] as String?,
      );
}

/// 税目类别
class TaxCategory {
  final String id;
  final String name;
  final String? parent;
  final List<String> keywords;
  final List<String> examples;

  /// 增值税税率
  final double vatRate;

  /// 消费税（可能为空）
  final ConsumptionTaxConfig? consumptionTax;

  /// 法规依据
  final String legalBasis;
  final String? legalUrl;

  /// 该税率口径的生效日期（与 [legalBasis] 对应的法规施行日）。
  ///
  /// 用于让「税率变化」可被记录与追溯：同一条税率在不同年度的口径
  /// 可以通过 [effectiveFrom] + [supersededBy] 串成时间线。
  final DateTime? effectiveFrom;

  /// [legalBasis] 所指向的法规原文链接。
  ///
  /// 与 [legalUrl] 的区别：[sourceUrl] 是逐条税目可核验的来源链接，
  /// 供 UI 展示「这个数字的依据在哪里」；[legalUrl] 保留旧字段兼容。
  final String? sourceUrl;

  /// 被哪部法规 / 哪个口径取代的说明（为空表示仍然有效）。
  ///
  /// 例：'2026-01-01 起由《中华人民共和国增值税法》第十条承接'。
  final String? supersededBy;

  /// 备注
  final String? notes;

  /// 价格阈值（用于区分高档/普通）
  final PriceThreshold? priceThreshold;

  /// 税收编码（匹配税务系统）
  final String? taxCode;

  TaxCategory({
    required this.id,
    required this.name,
    this.parent,
    required this.keywords,
    required this.examples,
    required this.vatRate,
    this.consumptionTax,
    required this.legalBasis,
    this.legalUrl,
    this.effectiveFrom,
    this.sourceUrl,
    this.supersededBy,
    this.notes,
    this.priceThreshold,
    this.taxCode,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'parent': parent,
        'keywords': keywords,
        'examples': examples,
        'vat_rate': vatRate,
        'consumption_tax': consumptionTax?.toJson(),
        'legal_basis': legalBasis,
        'legal_url': legalUrl,
        if (effectiveFrom != null)
          'effective_from': effectiveFrom!.toIso8601String(),
        if (sourceUrl != null) 'source_url': sourceUrl,
        if (supersededBy != null) 'superseded_by': supersededBy,
        'notes': notes,
        'price_threshold': priceThreshold?.toJson(),
        'tax_code': taxCode,
      };

  factory TaxCategory.fromJson(Map<String, dynamic> json) => TaxCategory(
        id: json['id'] as String,
        name: json['name'] as String,
        parent: json['parent'] as String?,
        keywords: List<String>.from(json['keywords'] as List? ?? []),
        examples: List<String>.from(json['examples'] as List? ?? []),
        vatRate: (json['vat_rate'] as num).toDouble(),
        consumptionTax: json['consumption_tax'] != null
            ? ConsumptionTaxConfig.fromJson(json['consumption_tax'])
            : null,
        legalBasis: json['legal_basis'] as String,
        legalUrl: json['legal_url'] as String?,
        effectiveFrom: _parseDate(json['effective_from']),
        sourceUrl: json['source_url'] as String?,
        supersededBy: json['superseded_by'] as String?,
        notes: json['notes'] as String?,
        priceThreshold: json['price_threshold'] != null
            ? PriceThreshold.fromJson(json['price_threshold'])
            : null,
        taxCode: json['tax_code'] as String?,
      );
}

/// 解析 ISO-8601 日期字符串（`toJson` 用 [DateTime.toIso8601String] 序列化）。
///
/// 兼容 `2026-01-01` 与完整时间戳两种写法；无法解析时返回 null，
/// 保证旧数据 / 脏数据不会让整个知识库反序列化失败。
DateTime? _parseDate(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  return DateTime.tryParse(raw);
}

/// 城建税地区级别
enum UrbanLevel {
  urban, // 市区：7%
  county, // 县城/镇：5%
  rural, // 其他地区：1%
}

/// 附加税规则
class SurchargeRules {
  final Map<String, double> urbanMaintenance; // 城建税：urban/county/rural
  final double education; // 教育费附加
  final double localEducation; // 地方教育附加

  SurchargeRules({
    required this.urbanMaintenance,
    required this.education,
    required this.localEducation,
  });

  Map<String, dynamic> toJson() => {
        'urban_maintenance': urbanMaintenance,
        'education': education,
        'local_education': localEducation,
      };

  factory SurchargeRules.fromJson(Map<String, dynamic>? json) => SurchargeRules(
        urbanMaintenance: json != null
            ? Map<String, double>.from(json['urban_maintenance'] as Map? ?? {})
            : {'urban': 0.07, 'county': 0.05, 'rural': 0.01},
        education: (json?['education'] as num?)?.toDouble() ?? 0.03,
        localEducation: (json?['local_education'] as num?)?.toDouble() ?? 0.02,
      );
}
