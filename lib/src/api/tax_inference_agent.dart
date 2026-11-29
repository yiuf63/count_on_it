import 'dart:convert';
import 'package:dio/dio.dart';
import 'indirect_tax_models.dart';
import 'llm_classification_result.dart';
import 'tax_knowledge_base.dart';
import 'llm_config.dart';

/// LLM 驱动的消费分类器
///
/// 仅负责语义理解和分类判断，不进行任何数值计算。
/// 输出 LLMClassificationResult，由 TaxCalculationEngine 执行计算。
class TaxInferenceAgent {
  final Dio _httpClient;
  final TaxKnowledgeBase _knowledgeBase;
  final LLMConfig _config;
  final CostController? _costController;

  TaxInferenceAgent({
    required String apiKey,
    String baseUrl = 'https://api.openai.com/v1',
    String model = 'gpt-4o-mini',
    TaxKnowledgeBase? knowledgeBase,
    CostController? costController,
  })  : _config = LLMConfig(
          apiKey: apiKey,
          baseUrl: baseUrl,
          model: model,
        ),
        _knowledgeBase = knowledgeBase ?? TaxKnowledgeBase.current,
        _costController = costController,
        _httpClient = Dio(BaseOptions(
          baseUrl: baseUrl,
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ));

  /// 分类方法（原 infer，现仅返回分类结果）
  Future<LLMClassificationResult> classify(ConsumptionInput input) async {
    if (_costController != null && !_costController.canMakeRequest()) {
      throw Exception('已达到每日 LLM 调用限额');
    }

    try {
      final prompt = _buildPrompt(input);

      final response = await _httpClient.post(
        '/chat/completions',
        data: {
          'model': _config.model,
          'messages': [
            {'role': 'system', 'content': _systemPrompt},
            {'role': 'user', 'content': prompt},
          ],
          'response_format': {'type': 'json_object'},
          'temperature': _config.temperature,
          'max_tokens': _config.maxTokens,
        },
      );

      _costController?.recordRequest();

      final content =
          response.data['choices'][0]['message']['content'] as String;
      return _parseClassification(content);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        throw Exception('LLM API 超时，请稍后重试');
      }
      throw Exception('LLM API 调用失败：${e.message}');
    }
  }

  /// 构建用户 Prompt（仅要求分类，禁止数值计算）
  String _buildPrompt(ConsumptionInput input) {
    final parts = <String>[];

    parts.add('请分析以下消费，判断商品/服务类别和纳税人类型。\n');
    parts.add('**支付金额**: ¥${input.paidAmount.toStringAsFixed(2)}');

    if (input.userDescription != null) {
      parts.add('\n**消费描述**: ${input.userDescription}');
    }

    if (input.merchantName != null) {
      parts.add('\n**商户**: ${input.merchantName}');
    }

    if (input.ocrText != null) {
      parts.add('\n**小票内容**:\n```${input.ocrText}```');
    }

    // 提供可选的知识库税目 ID 列表
    final categoryIds =
        _knowledgeBase.getAll().map((c) => '${c.id}: ${c.name}').join('\n  ');
    parts.add('''

**可选税目 ID（必须从以下列表中选择 category_id）**:
  $categoryIds

请输出 JSON 格式的分类结果。注意：
- 只做分类判断，**不要计算任何金额、税额、税率数值**
- category_id 必须是上方列表中的有效 ID，如果无法匹配则填 null
- taxpayer_type 根据商户规模判断，不确定时填 "unknown"

{
  "consumption_type": "goods|service|mixed|unknown",
  "merchant": {
    "name": "商户名",
    "type": "商户类型描述",
    "taxpayer_type": "general|smallScale|unknown"
  },
  "taxpayer_type_reasoning": "判断纳税人类型的理由",
  "items": [
    {
      "name": "商品/服务名",
      "category_id": "知识库税目ID或null",
      "confidence": "high|medium|low"
    }
  ],
  "confidence": "high|medium|low",
  "assumptions": ["假设1", "假设2"],
  "uncertainties": ["不确定因素1"],
  "clarification_questions": []
}
''');

    return parts.join('\n');
  }

  /// System Prompt（禁止数值计算）
  String get _systemPrompt => '''你是一个中国消费分类助手。你的任务是理解用户的消费描述，判断商品/服务类别和纳税人类型。

## 核心职责（仅限分类）
1. 理解用户的消费描述，识别商户类型
2. 将商品/服务匹配到已知税目（category_id）
3. 判断商户的纳税人类型（一般纳税人/小规模纳税人/未知）
4. 列出假设和不确定因素

## 严格禁止
- **不要计算任何金额**（不要输出 amount、rate、tax 等数值字段）
- **不要做数值运算**（不要做价税分离、税额计算等）
- 数值计算由专门的计算引擎负责，你只需分类

## 纳税人类型判断指引
- 大型连锁品牌、上市公司 → general（一般纳税人）
- 小型个体户、路边摊 → smallScale（小规模纳税人）
- 无法判断规模 → unknown

## 分类置信度
- high：商户/商品信息明确，可以确定匹配到知识库税目
- medium：有合理推断依据，但存在一定不确定性
- low：信息模糊，匹配不可靠

## 注意事项
1. category_id 必须是用户提供的知识库 ID 列表中的值，不能自己编造
2. 如果无法匹配到任何已知税目，category_id 填 null
3. 假设必须在 assumptions 中说明
4. 输出必须是纯 JSON，不要包含 Markdown 格式
''';

  /// 解析 LLM 返回的分类结果
  LLMClassificationResult _parseClassification(String jsonContent) {
    try {
      String cleanJson = jsonContent.trim();
      if (cleanJson.startsWith('```json')) {
        cleanJson = cleanJson.substring(7);
      }
      if (cleanJson.startsWith('```')) {
        cleanJson = cleanJson.substring(3);
      }
      if (cleanJson.endsWith('```')) {
        cleanJson = cleanJson.substring(0, cleanJson.length - 3);
      }
      cleanJson = cleanJson.trim();

      final data = jsonDecode(cleanJson) as Map<String, dynamic>;

      final consumptionType = _parseConsumptionType(data['consumption_type']);
      final merchantData = data['merchant'] as Map<String, dynamic>?;

      // 解析纳税人类型
      final taxpayerTypeStr =
          merchantData?['taxpayer_type']?.toString() ?? 'unknown';
      final taxpayerType = TaxpayerType.values.firstWhere(
        (e) => e.name == taxpayerTypeStr,
        orElse: () => TaxpayerType.unknown,
      );

      // 解析商品分类
      final itemsData = data['items'] as List? ?? [];
      final items = itemsData.map((i) {
        final itemMap = i as Map<String, dynamic>;
        return ItemClassification(
          name: itemMap['name'] as String? ?? '',
          categoryId: _validateCategoryId(itemMap['category_id'] as String?),
          confidence: ClassificationConfidence.values.firstWhere(
            (e) => e.name == (itemMap['confidence'] as String? ?? 'low'),
            orElse: () => ClassificationConfidence.low,
          ),
        );
      }).toList();

      // 解析整体置信度
      final confidence = ClassificationConfidence.values.firstWhere(
        (e) => e.name == (data['confidence'] as String? ?? 'low'),
        orElse: () => ClassificationConfidence.low,
      );

      // 解析澄清问题
      final clarificationQuestions = (data['clarification_questions'] as List?)
              ?.map((c) =>
                  ClarificationQuestion.fromJson(c as Map<String, dynamic>))
              .toList() ??
          [];

      return LLMClassificationResult(
        consumptionType: consumptionType,
        merchant:
            merchantData != null ? MerchantInfo.fromJson(merchantData) : null,
        taxpayerType: taxpayerType,
        taxpayerTypeReasoning: data['taxpayer_type_reasoning'] as String?,
        items: items,
        confidence: confidence,
        assumptions: List<String>.from(data['assumptions'] ?? []),
        uncertainties: List<String>.from(data['uncertainties'] ?? []),
        clarificationQuestions: clarificationQuestions,
      );
    } catch (e) {
      throw Exception('解析 LLM 分类响应失败：$e\n原始内容：$jsonContent');
    }
  }

  /// 验证 category_id 是否存在于知识库
  String? _validateCategoryId(String? id) {
    if (id == null) return null;
    final category = _knowledgeBase.getById(id);
    return category != null ? id : null;
  }

  ConsumptionType _parseConsumptionType(dynamic type) {
    if (type == null) return ConsumptionType.unknown;
    final typeStr = type.toString().toLowerCase();

    switch (typeStr) {
      case 'goods':
        return ConsumptionType.goods;
      case 'service':
        return ConsumptionType.service;
      case 'mixed':
        return ConsumptionType.mixed;
      default:
        return ConsumptionType.unknown;
    }
  }
}
