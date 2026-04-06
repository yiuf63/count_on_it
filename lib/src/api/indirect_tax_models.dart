/// 消费输入数据来源
enum InputSource {
  manual, // 手动输入
  ocrScan, // 小票扫描
  invoiceQR, // 发票扫码
  voice, // 语音输入
}

/// 消费类型
enum ConsumptionType {
  goods, // 商品
  service, // 服务
  mixed, // 混合
  unknown, // 未知
}

/// 结果可信度等级
enum ResultGrade {
  /// 确认：基于法定凭据（发票），数据可信
  confirmed,

  /// 估算：有足够信息进行合理推断，但基于假设
  estimated,

  /// 信息不足：无法可靠推断，不展示具体金额
  insufficient,
}

/// 计算结果来源
enum ResultSource {
  invoice, // 发票解析（法定准确）
  llmClassifier, // LLM 分类 + 本地计算
  knowledgeBase, // 知识库直接匹配 + 本地计算
  localRule, // 本地规则
  cached, // 历史缓存
  pending, // 离线队列中，待计算
  insufficient, // 信息不足，无法计算
}

/// 离线待计算项状态
enum PendingStatus {
  pending, // 等待处理
  processing, // 处理中
  failed, // 失败（重试次数超限）
  completed, // 已完成
}

/// 消费输入数据
class ConsumptionInput {
  /// 支付总额（必须）
  final double paidAmount;

  /// 用户描述（可选）
  /// 例："在星巴克买了两杯咖啡"
  final String? userDescription;

  /// OCR 识别文本（可选）
  final String? ocrText;

  /// 发票二维码内容（可选）
  final String? invoiceQR;

  /// 商户名（可选，可从 OCR 或用户输入获取）
  final String? merchantName;

  /// 消费时间
  final DateTime timestamp;

  /// 图片路径（小票照片）
  final String? imagePath;

  /// 输入来源
  final InputSource source;

  ConsumptionInput({
    required this.paidAmount,
    this.userDescription,
    this.ocrText,
    this.invoiceQR,
    this.merchantName,
    DateTime? timestamp,
    this.imagePath,
    this.source = InputSource.manual,
  }) : timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'paid_amount': paidAmount,
        'user_description': userDescription,
        'ocr_text': ocrText,
        'invoice_qr': invoiceQR,
        'merchant_name': merchantName,
        'timestamp': timestamp.toIso8601String(),
        'image_path': imagePath,
        'source': source.name,
      };

  factory ConsumptionInput.fromJson(Map<String, dynamic> json) =>
      ConsumptionInput(
        paidAmount: (json['paid_amount'] as num).toDouble(),
        userDescription: json['user_description'] as String?,
        ocrText: json['ocr_text'] as String?,
        invoiceQR: json['invoice_qr'] as String?,
        merchantName: json['merchant_name'] as String?,
        timestamp: DateTime.parse(json['timestamp'] as String),
        imagePath: json['image_path'] as String?,
        source: InputSource.values.firstWhere(
          (e) => e.name == json['source'],
          orElse: () => InputSource.manual,
        ),
      );

  Map<String, dynamic> toMap() => toJson();

  factory ConsumptionInput.fromMap(Map<String, dynamic> map) =>
      ConsumptionInput.fromJson(map);
}

/// 税种明细
class TaxDetail {
  final double amount;
  final double rate;
  final String rateDescription;
  final String? calculationMethod;

  /// 是否为转嫁估算（如消费税从零售价反推）
  final bool isTransferEstimate;

  /// 是否为部分计算（如仅计算了从价部分，缺少从量部分）
  final bool isPartial;

  const TaxDetail({
    required this.amount,
    required this.rate,
    required this.rateDescription,
    this.calculationMethod,
    this.isTransferEstimate = false,
    this.isPartial = false,
  });

  Map<String, dynamic> toJson() => {
        'amount': amount,
        'rate': rate,
        'rate_description': rateDescription,
        'calculation_method': calculationMethod,
        'is_transfer_estimate': isTransferEstimate,
        'is_partial': isPartial,
      };

  factory TaxDetail.fromJson(Map<String, dynamic> json) => TaxDetail(
        amount: (json['amount'] as num).toDouble(),
        rate: (json['rate'] as num).toDouble(),
        rateDescription: json['rate_description'] as String,
        calculationMethod: json['calculation_method'] as String?,
        isTransferEstimate: json['is_transfer_estimate'] as bool? ?? false,
        isPartial: json['is_partial'] as bool? ?? false,
      );
}

/// 附加税明细
class SurchargeDetail {
  final double urbanMaintenance; // 城建税
  final double education; // 教育费附加
  final double localEducation; // 地方教育附加

  /// 城建税税率（因地区不同：7%/5%/1%）
  final double urbanRate;

  const SurchargeDetail({
    required this.urbanMaintenance,
    required this.education,
    required this.localEducation,
    this.urbanRate = 0.07,
  });

  /// 附加税总额
  double get total => urbanMaintenance + education + localEducation;

  /// 创建空的附加税详情
  static const empty = SurchargeDetail(
    urbanMaintenance: 0,
    education: 0,
    localEducation: 0,
  );

  Map<String, dynamic> toJson() => {
        'urban_maintenance': urbanMaintenance,
        'education': education,
        'local_education': localEducation,
        'urban_rate': urbanRate,
        'total': total,
      };

  factory SurchargeDetail.fromJson(Map<String, dynamic> json) =>
      SurchargeDetail(
        urbanMaintenance: (json['urban_maintenance'] as num).toDouble(),
        education: (json['education'] as num).toDouble(),
        localEducation: (json['local_education'] as num).toDouble(),
        urbanRate: (json['urban_rate'] as num).toDouble(),
      );
}

/// 法规依据
class LegalReference {
  final String documentName; // 公告名称
  final String documentId; // 文号
  final String? url; // 原文链接
  final DateTime effectiveDate; // 生效日期

  LegalReference({
    required this.documentName,
    required this.documentId,
    this.url,
    required this.effectiveDate,
  });

  Map<String, dynamic> toJson() => {
        'document_name': documentName,
        'document_id': documentId,
        'url': url,
        'effective_date': effectiveDate.toIso8601String(),
      };

  factory LegalReference.fromJson(Map<String, dynamic> json) => LegalReference(
        documentName: json['document_name'] as String,
        documentId: json['document_id'] as String,
        url: json['url'] as String?,
        effectiveDate: DateTime.parse(json['effective_date'] as String),
      );
}

/// 待澄清问题选项
class ClarificationOption {
  final String id;
  final String label;
  final String? impact; // 选择此项的影响说明

  ClarificationOption({
    required this.id,
    required this.label,
    this.impact,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'impact': impact,
      };

  factory ClarificationOption.fromJson(Map<String, dynamic> json) =>
      ClarificationOption(
        id: json['id'] as String,
        label: json['label'] as String,
        impact: json['impact'] as String?,
      );
}

/// 待澄清问题
class ClarificationQuestion {
  final String id;
  final String question;
  final List<ClarificationOption> options;
  final bool required;

  ClarificationQuestion({
    required this.id,
    required this.question,
    required this.options,
    this.required = true,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'question': question,
        'options': options.map((o) => o.toJson()).toList(),
        'required': required,
      };

  factory ClarificationQuestion.fromJson(Map<String, dynamic> json) =>
      ClarificationQuestion(
        id: json['id'] as String,
        question: json['question'] as String,
        options: (json['options'] as List)
            .map((o) => ClarificationOption.fromJson(o as Map<String, dynamic>))
            .toList(),
        required: json['required'] as bool? ?? true,
      );
}

/// 商户信息
class MerchantInfo {
  final String name;
  final String? type;
  final String? taxpayerType; // 'general' | 'small_scale' | 'unknown'

  MerchantInfo({
    required this.name,
    this.type,
    this.taxpayerType,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'type': type,
        'taxpayer_type': taxpayerType,
      };

  factory MerchantInfo.fromJson(Map<String, dynamic> json) => MerchantInfo(
        name: json['name'] as String,
        type: json['type'] as String?,
        taxpayerType: json['taxpayer_type'] as String?,
      );
}

/// 商品明细
class ItemTaxBreakdown {
  final String name;
  final String? category;
  final double amount;
  final double? quantity;
  final String? unit;
  final TaxDetail? vat;
  final TaxDetail? consumptionTax;

  ItemTaxBreakdown({
    required this.name,
    this.category,
    required this.amount,
    this.quantity,
    this.unit,
    this.vat,
    this.consumptionTax,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'category': category,
        'amount': amount,
        'quantity': quantity,
        'unit': unit,
        'vat': vat?.toJson(),
        'consumption_tax': consumptionTax?.toJson(),
      };

  factory ItemTaxBreakdown.fromJson(Map<String, dynamic> json) =>
      ItemTaxBreakdown(
        name: json['name'] as String,
        category: json['category'] as String?,
        amount: (json['amount'] as num).toDouble(),
        quantity: (json['quantity'] as num?)?.toDouble(),
        unit: json['unit'] as String?,
        vat: json['vat'] != null ? TaxDetail.fromJson(json['vat']) : null,
        consumptionTax: json['consumption_tax'] != null
            ? TaxDetail.fromJson(json['consumption_tax'])
            : null,
      );
}

/// 间接税计算结果
class IndirectTaxResult {
  /// 结果 ID
  final String id;

  /// 原始输入
  final ConsumptionInput input;

  /// 结果等级
  final ResultGrade grade;

  /// 计算来源
  final ResultSource source;

  /// 置信度 (0.0 - 1.0)
  final double confidence;

  /// 消费类型
  final ConsumptionType consumptionType;

  /// 商户信息
  final MerchantInfo? merchant;

  /// 商品明细
  final List<ItemTaxBreakdown> items;

  /// 增值税（insufficient 时为 null）
  final TaxDetail? vat;

  /// 消费税（可能为空）
  final TaxDetail? consumptionTax;

  /// 附加税（insufficient 时为 null）
  final SurchargeDetail? surcharges;

  /// 间接税总额（insufficient 时为 null）
  final double? totalIndirectTax;

  /// 占支付金额比例（insufficient 时为 null）
  final double? taxRatio;

  /// 推断假设（如果有假设）
  final List<String> assumptions;

  /// 法规依据
  final List<LegalReference> legalReferences;

  /// 待澄清问题（如果需要用户确认）
  final List<ClarificationQuestion>? clarificationQuestions;

  /// 信息不足原因（grade 为 insufficient 时填写）
  final String? insufficientReason;

  /// 建议操作（grade 为 insufficient 时填写）
  final List<String> suggestedActions;

  /// 计算时间
  final DateTime calculatedAt;

  /// LLM 原始响应（调试用）
  final String? llmRawResponse;

  IndirectTaxResult({
    required this.id,
    required this.input,
    required this.grade,
    required this.source,
    required this.confidence,
    required this.consumptionType,
    this.merchant,
    this.items = const [],
    this.vat,
    this.consumptionTax,
    this.surcharges,
    this.totalIndirectTax,
    this.taxRatio,
    this.assumptions = const [],
    this.legalReferences = const [],
    this.clarificationQuestions,
    this.insufficientReason,
    this.suggestedActions = const [],
    DateTime? calculatedAt,
    this.llmRawResponse,
  }) : calculatedAt = calculatedAt ?? DateTime.now();

  /// 创建一个信息不足的结果
  factory IndirectTaxResult.insufficient({
    required ConsumptionInput input,
    required String reason,
    List<String> suggestedActions = const [],
    ConsumptionType consumptionType = ConsumptionType.unknown,
    MerchantInfo? merchant,
    List<ClarificationQuestion>? clarificationQuestions,
  }) =>
      IndirectTaxResult(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        input: input,
        grade: ResultGrade.insufficient,
        source: ResultSource.insufficient,
        confidence: 0,
        consumptionType: consumptionType,
        merchant: merchant,
        insufficientReason: reason,
        suggestedActions: suggestedActions,
        clarificationQuestions: clarificationQuestions,
      );

  /// 创建一个 pending 状态的结果
  factory IndirectTaxResult.pending(ConsumptionInput input) =>
      IndirectTaxResult(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        input: input,
        grade: ResultGrade.insufficient,
        source: ResultSource.pending,
        confidence: 0,
        consumptionType: ConsumptionType.unknown,
        assumptions: ['离线状态，已加入计算队列'],
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'input': input.toJson(),
        'grade': grade.name,
        'source': source.name,
        'confidence': confidence,
        'consumption_type': consumptionType.name,
        'merchant': merchant?.toJson(),
        'items': items.map((i) => i.toJson()).toList(),
        'vat': vat?.toJson(),
        'consumption_tax': consumptionTax?.toJson(),
        'surcharges': surcharges?.toJson(),
        'total_indirect_tax': totalIndirectTax,
        'tax_ratio': taxRatio,
        'assumptions': assumptions,
        'legal_references': legalReferences.map((l) => l.toJson()).toList(),
        'clarification_questions':
            clarificationQuestions?.map((c) => c.toJson()).toList(),
        'insufficient_reason': insufficientReason,
        'suggested_actions': suggestedActions,
        'calculated_at': calculatedAt.toIso8601String(),
        'llm_raw_response': llmRawResponse,
      };

  factory IndirectTaxResult.fromJson(Map<String, dynamic> json) =>
      IndirectTaxResult(
        id: json['id'] as String,
        input: ConsumptionInput.fromJson(json['input']),
        grade: ResultGrade.values.firstWhere(
          (e) => e.name == json['grade'],
          orElse: () => ResultGrade.insufficient,
        ),
        source: ResultSource.values.firstWhere(
          (e) => e.name == json['source'],
          orElse: () => ResultSource.pending,
        ),
        confidence: (json['confidence'] as num).toDouble(),
        consumptionType: ConsumptionType.values.firstWhere(
          (e) => e.name == json['consumption_type'],
          orElse: () => ConsumptionType.unknown,
        ),
        merchant: json['merchant'] != null
            ? MerchantInfo.fromJson(json['merchant'])
            : null,
        items: (json['items'] as List?)
                ?.map(
                    (i) => ItemTaxBreakdown.fromJson(i as Map<String, dynamic>))
                .toList() ??
            [],
        vat: json['vat'] != null ? TaxDetail.fromJson(json['vat']) : null,
        consumptionTax: json['consumption_tax'] != null
            ? TaxDetail.fromJson(json['consumption_tax'])
            : null,
        surcharges: json['surcharges'] != null
            ? SurchargeDetail.fromJson(json['surcharges'])
            : null,
        totalIndirectTax: (json['total_indirect_tax'] as num?)?.toDouble(),
        taxRatio: (json['tax_ratio'] as num?)?.toDouble(),
        assumptions: (json['assumptions'] as List?)?.cast<String>() ?? [],
        legalReferences: (json['legal_references'] as List?)
                ?.map((l) => LegalReference.fromJson(l as Map<String, dynamic>))
                .toList() ??
            [],
        clarificationQuestions: (json['clarification_questions'] as List?)
            ?.map((c) =>
                ClarificationQuestion.fromJson(c as Map<String, dynamic>))
            .toList(),
        insufficientReason: json['insufficient_reason'] as String?,
        suggestedActions:
            (json['suggested_actions'] as List?)?.cast<String>() ?? [],
        calculatedAt: DateTime.parse(json['calculated_at'] as String),
        llmRawResponse: json['llm_raw_response'] as String?,
      );

  Map<String, dynamic> toMap() => toJson();

  factory IndirectTaxResult.fromMap(Map<String, dynamic> map) =>
      IndirectTaxResult.fromJson(map);
}

/// 离线待计算记录
class PendingCalculation {
  final String id;
  final ConsumptionInput input;
  final DateTime createdAt;
  final PendingStatus status;
  final int retryCount;
  final String? lastError;
  final DateTime? lastAttemptAt;

  PendingCalculation({
    required this.id,
    required this.input,
    required this.createdAt,
    required this.status,
    this.retryCount = 0,
    this.lastError,
    this.lastAttemptAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'input': input.toJson(),
        'created_at': createdAt.toIso8601String(),
        'status': status.name,
        'retry_count': retryCount,
        'last_error': lastError,
        'last_attempt_at': lastAttemptAt?.toIso8601String(),
      };

  factory PendingCalculation.fromJson(Map<String, dynamic> json) =>
      PendingCalculation(
        id: json['id'] as String,
        input: ConsumptionInput.fromJson(json['input']),
        createdAt: DateTime.parse(json['created_at'] as String),
        status: PendingStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => PendingStatus.pending,
        ),
        retryCount: json['retry_count'] as int? ?? 0,
        lastError: json['last_error'] as String?,
        lastAttemptAt: json['last_attempt_at'] != null
            ? DateTime.parse(json['last_attempt_at'] as String)
            : null,
      );

  Map<String, dynamic> toMap() => toJson();

  factory PendingCalculation.fromMap(Map<String, dynamic> map) =>
      PendingCalculation.fromJson(map);
}
