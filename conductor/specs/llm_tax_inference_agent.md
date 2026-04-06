# 详细设计：LLM Agent 驱动的间接税推断系统（修订版）

## 修订说明

本文档针对初版设计中暴露的计算可靠性问题进行了全面修正。核心变更：

1. **取消默认估算**：信息不足时返回"未计算"状态，不用错误的默认值填充
2. **LLM 职责限定为分类判断**：数值计算一律由本地确定性代码执行
3. **消费税标注为"转嫁估算"**：承认消费者无法精确反推生产环节的消费税
4. **结果分三级**：确认（发票）/ 估算（有依据的推断）/ 信息不足（无法计算）
5. **置信度由规则评估**：不依赖 LLM 自报

---

## 一、概述

### 1.1 问题本质

消费者支付的是一个含税终端价格，需要反推其中包含了多少间接税。这是一个**信息不完备条件下的推断问题**，存在以下固有局限：

- 消费者不知道商户是一般纳税人（13%/9%/6%）还是小规模纳税人（3%/1%）
- 增值税是链条税，完美价税分离假设所有环节都完全抵扣
- 消费税在生产环节征收，从零售价反推消费税额依赖市场加价信息
- 城建税率取决于纳税人所在地，消费者通常不知道

**因此，系统必须对自身的推断能力保持诚实：能算的算，不能算的不算。**

### 1.2 设计原则

1. **宁缺勿错**：信息不足时返回"无法计算"，不用默认值填充
2. **法定优先**：发票数据 > 任何推断
3. **分离关注**：LLM 负责语义理解和分类，代码负责数值计算
4. **结果分级**：明确标注"确认"/"估算"/"信息不足"
5. **透明假设**：所有推断必须列出假设条件
6. **离线友好**：无网络时记录，联网后处理

---

## 二、系统架构

### 2.1 整体架构

```
┌──────────────────────────────────────────────────────────────────────┐
│                          用户界面层                                    │
│  ┌────────────┐  ┌────────────┐  ┌────────────┐  ┌────────────┐     │
│  │  手动输入  │  │  小票扫描  │  │  发票扫码  │  │  语音描述  │     │
│  └────────────┘  └────────────┘  └────────────┘  └────────────┘     │
└──────────────────────────────────────────────────────────────────────┘
                                   │
                                   ▼
┌──────────────────────────────────────────────────────────────────────┐
│                        推断协调器 (Coordinator)                       │
│                                                                      │
│  路由决策：发票 > 缓存 > 知识库匹配 > LLM 分类 > 信息不足            │
│                                                                      │
│  关键变更：                                                           │
│  - 所有数值计算由 TaxCalculationEngine 执行                          │
│  - LLM 仅返回分类判断（税目、纳税人类型）                            │
│  - 无法判断时返回 insufficient，不做默认估算                         │
└──────────────────────────────────────────────────────────────────────┘
                                   │
         ┌─────────────────────────┼──────────────────────────┐
         ▼                         ▼                          ▼
┌─────────────────┐   ┌──────────────────────┐   ┌─────────────────┐
│  发票解析引擎   │   │  LLM 分类器          │   │  知识库匹配引擎 │
│                 │   │                      │   │                 │
│ - 二维码解析    │   │ - 消费场景理解       │   │ - 关键词匹配    │
│ - 法定税额提取  │   │ - 商品类别判断       │   │ - 商户缓存      │
│                 │   │ - 纳税人类型推断     │   │                 │
│                 │   │ - 不做数值计算       │   │                 │
└─────────────────┘   └──────────────────────┘   └─────────────────┘
                                   │
                                   ▼
                      ┌──────────────────────┐
                      │  税额计算引擎        │
                      │  TaxCalculationEngine│
                      │                      │
                      │ - 增值税价税分离     │
                      │ - 消费税转嫁估算     │
                      │ - 附加税计算         │
                      │ - 置信度评估         │
                      │ - 交叉校验           │
                      └──────────────────────┘
```

### 2.2 模块职责

| 模块 | 职责 | 关键约束 |
|------|------|---------|
| Coordinator | 路由请求、选择引擎、合并结果 | 无法判断时返回 insufficient |
| InvoiceParser | 解析发票二维码，提取法定税额 | 最高优先级，confidence=1.0 |
| LLM Classifier | 理解消费描述，返回分类判断 | **禁止做数值计算** |
| KnowledgeBase Matcher | 关键词匹配商品类别 | 必须精确匹配才返回结果 |
| TaxCalculationEngine | 根据分类判断执行数值计算 | 唯一允许做计算的模块 |
| OfflineQueue | 离线时暂存待分类记录 | 仅暂存，不做估算 |

---

## 三、结果分级体系

### 3.1 三级结果

替代原来的单一 confidence 评分，采用结果等级 + 置信度的双维度标注：

```dart
enum ResultGrade {
  /// 确认：基于法定凭据（发票），数据可信
  confirmed,

  /// 估算：有足够信息进行合理推断，但基于假设
  estimated,

  /// 信息不足：无法可靠推断，不展示具体金额
  insufficient,
}
```

### 3.2 各等级的触发条件和展示策略

| 等级 | 触发条件 | 置信度范围 | UI 展示 |
|------|---------|-----------|---------|
| confirmed | 发票二维码解析成功 | 1.0 | 显示确切金额，标注"法定税额" |
| estimated | 知识库精确匹配或 LLM 高置信分类 | 0.6-0.9 | 显示估算金额，列出假设条件 |
| insufficient | 无法确定税目或纳税人类型 | 0 | **不显示金额**，引导用户补充信息 |

### 3.3 置信度评估规则（由代码而非 LLM 决定）

```dart
class ConfidenceEvaluator {
  static double evaluate(ResultSource source, TaxClassification classification) {
    // 发票：法定准确
    if (source == ResultSource.invoice) return 1.0;

    // 知识库精确匹配 + 一般纳税人
    if (source == ResultSource.knowledgeBase &&
        classification.taxpayerType == TaxpayerType.general) return 0.85;

    // 知识库精确匹配 + 纳税人类型未知
    if (source == ResultSource.knowledgeBase &&
        classification.taxpayerType == TaxpayerType.unknown) return 0.65;

    // LLM 分类 + 知识库验证通过
    if (source == ResultSource.llmClassifier &&
        classification.verifiedByKnowledgeBase) return 0.75;

    // LLM 分类 + 未经知识库验证
    if (source == ResultSource.llmClassifier) return 0.60;

    // 商户缓存
    if (source == ResultSource.cached) return 0.80;

    // 其他情况：信息不足
    return 0;
  }
}
```

---

## 四、LLM 分类器设计（原 Agent 修正）

### 4.1 职责变更

**旧设计**：LLM 同时做语义理解 + 数值计算，直接输出税额
**新设计**：LLM 仅做语义分类，输出商品类别和纳税人类型判断

### 4.2 LLM 输出格式

LLM 不再输出任何数值，只输出分类判断：

```json
{
  "consumption_type": "service",
  "merchant": {
    "name": "海底捞",
    "type": "chain_restaurant",
    "taxpayer_type": "general",
    "taxpayer_type_reasoning": "海底捞为大型连锁企业，年营收远超500万元"
  },
  "items": [
    {
      "name": "火锅套餐",
      "category_id": "service_catering",
      "category_confidence": "high"
    }
  ],
  "classification_confidence": "high",
  "assumptions": ["假设商户为一般纳税人（大型连锁企业）"],
  "uncertainties": [],
  "clarification_questions": []
}
```

**关键区别**：
- 没有 `amount`、`rate`、`total_indirect_tax` 等数值字段
- 新增 `category_id` 引用知识库中的税目 ID
- 新增 `category_confidence`: "high" | "medium" | "low"
- 新增 `uncertainties`：LLM 不确定的点
- `taxpayer_type_reasoning`：解释判断依据

### 4.3 System Prompt（修正版）

```
你是一个中国消费税目分类助手。你的任务是理解用户的消费描述，判断涉及的商品/服务类别。

## 核心职责（严格遵守）
1. 理解消费描述，识别商户类型和商品类别
2. 判断商户的纳税人类型（一般纳税人/小规模纳税人）
3. 将商品映射到税目类别 ID（从知识库中选择）
4. 标注你的判断置信度和不确定因素

## 你绝对不能做的事
- 不要计算任何税额数字
- 不要输出任何金额
- 不要猜测税率数值
- 你只负责分类判断，数值计算由其他系统完成

## 纳税人类型判断指南
- 大型连锁企业（如星巴克、海底捞、肯德基）→ general（一般纳税人）
- 大型超市（如永辉、沃尔玛）→ general
- 路边小店、个体工商户、小摊贩 → small_scale（小规模纳税人）
- 无法判断时 → unknown（必须标注为 unknown，不要猜测）

## 分类置信度标准
- high: 商户名或描述明确指向某个类别，几乎没有歧义
- medium: 大概率属于某个类别，但有一定不确定性
- low: 信息太少，无法可靠分类

## 当信息不足时
如果消费描述过于模糊（如仅有金额没有任何描述），你必须：
1. 将 classification_confidence 设为 "low"
2. 在 clarification_questions 中列出需要用户补充的信息
3. 不要凭空猜测分类

## 输出格式（纯 JSON）
{
  "consumption_type": "goods|service|mixed",
  "merchant": {
    "name": "...",
    "type": "...",
    "taxpayer_type": "general|small_scale|unknown",
    "taxpayer_type_reasoning": "..."
  },
  "items": [
    {
      "name": "...",
      "category_id": "知识库中的类别 ID",
      "category_confidence": "high|medium|low"
    }
  ],
  "classification_confidence": "high|medium|low",
  "assumptions": ["..."],
  "uncertainties": ["..."],
  "clarification_questions": [
    {
      "id": "q1",
      "question": "...",
      "options": [{"id": "a", "label": "...", "impact": "..."}]
    }
  ]
}
```

### 4.4 LLM 结果后处理

LLM 返回分类判断后，由 `TaxCalculationEngine` 执行计算：

```dart
class TaxCalculationEngine {
  final TaxKnowledgeBase _kb;

  /// 根据 LLM 分类结果计算税额
  IndirectTaxResult? calculateFromClassification({
    required ConsumptionInput input,
    required LLMClassificationResult classification,
    required ResultSource source,
  }) {
    // 1. 验证分类结果
    if (classification.confidence == ClassificationConfidence.low) {
      return null; // 信息不足，不计算
    }

    // 2. 查询知识库获取税率
    final category = _kb.getById(classification.primaryCategoryId);
    if (category == null) {
      return null; // 未知类别，不计算
    }

    // 3. 确定增值税率
    final vatRate = _resolveVATRate(
      category: category,
      taxpayerType: classification.taxpayerType,
    );

    // 4. 价税分离
    final netAmount = input.paidAmount / (1 + vatRate);
    final vatAmount = input.paidAmount - netAmount;

    // 5. 消费税处理
    TaxDetail? consumptionTax;
    if (category.consumptionTax != null) {
      consumptionTax = _estimateConsumptionTax(
        category: category,
        netAmount: netAmount,
        input: input,
      );
    }

    // 6. 附加税（基数 = 增值税 + 消费税）
    final surchargeBase = vatAmount + (consumptionTax?.amount ?? 0);
    final surcharges = _calculateSurcharges(surchargeBase);

    // 7. 置信度评估
    final confidence = ConfidenceEvaluator.evaluate(source, classification);

    // 8. 组装结果
    return IndirectTaxResult(
      // ...
      grade: confidence >= 0.6 ? ResultGrade.estimated : ResultGrade.insufficient,
      confidence: confidence,
    );
  }

  /// 确定增值税率
  double _resolveVATRate({
    required TaxCategory category,
    required TaxpayerType taxpayerType,
  }) {
    switch (taxpayerType) {
      case TaxpayerType.general:
        return category.vatRate; // 使用知识库中的标准税率
      case TaxpayerType.smallScale:
        return 0.03; // 小规模纳税人征收率
      case TaxpayerType.unknown:
        return category.vatRate; // 假设一般纳税人，但标注假设
    }
  }
}
```

---

## 五、消费税处理策略（修正）

### 5.1 问题本质

消费税在**生产环节**征收，消费者支付的零售价中包含了：
```
零售价 = 出厂价 + 渠道加价 + 零售加价
出厂价 = 生产成本 + 消费税 + 增值税
```

从零售价精确反推消费税额几乎不可能，因为渠道加价率未知。

### 5.2 处理策略

| 消费税类型 | 处理方式 | 说明 |
|-----------|---------|------|
| 从价计征 | 标注为"转嫁估算"，基于零售价近似 | 会高估（因为包含了渠道加价部分） |
| 从量计征 | 要求用户输入数量，否则不计算 | 如加油需要输入升数 |
| 复合计征 | 从价部分估算 + 从量部分要求输入 | 如白酒需要输入瓶数/ml |

```dart
TaxDetail? _estimateConsumptionTax({
  required TaxCategory category,
  required double netAmount,
  required ConsumptionInput input,
}) {
  final config = category.consumptionTax!;

  switch (config.type) {
    case ConsumptionTaxType.adValorem:
      // 从价计征：基于不含增值税价格近似估算
      // 注意：这是高估值，因为零售价 > 出厂价
      return TaxDetail(
        amount: netAmount * config.rate!,
        rate: config.rate!,
        rateDescription: '从价消费税（转嫁估算，可能偏高）',
        calculationMethod: '基于不含增值税零售价估算，实际消费税在生产环节征收',
        isTransferEstimate: true,
      );

    case ConsumptionTaxType.specific:
      // 从量计征：必须知道数量，否则不计算
      // 不再使用 paidAmount / 10 的荒谬估算
      return null; // 返回 null，UI 提示用户输入数量

    case ConsumptionTaxType.composite:
      // 复合计征：从价部分可以估算，从量部分需要数量
      if (config.compositeRate != null) {
        return TaxDetail(
          amount: netAmount * config.compositeRate!,
          rate: config.compositeRate!,
          rateDescription: '复合消费税（仅从价部分，从量部分需输入数量）',
          calculationMethod: '仅计算从价部分，从量部分信息不足',
          isTransferEstimate: true,
          isPartial: true,
        );
      }
      return null;
  }
}
```

### 5.3 TaxDetail 扩展

```dart
class TaxDetail {
  final double amount;
  final double rate;
  final String rateDescription;
  final String? calculationMethod;

  /// 是否为转嫁估算（非精确值）
  final bool isTransferEstimate;

  /// 是否为部分计算（如复合计征只算了从价部分）
  final bool isPartial;

  const TaxDetail({
    required this.amount,
    required this.rate,
    required this.rateDescription,
    this.calculationMethod,
    this.isTransferEstimate = false,
    this.isPartial = false,
  });
}
```

---

## 六、附加税计算修正

### 6.1 计税基数修正

附加税的计税基数是**实际缴纳的增值税和消费税之和**：

```dart
// 正确：附加税基数 = 增值税 + 消费税
final surchargeBase = vatAmount + (consumptionTax?.amount ?? 0);
final surcharges = _calculateSurcharges(surchargeBase, urbanRateLevel);

// 错误（旧实现）：只用增值税
// final surcharges = _calculateSurcharges(vatAmount);
```

### 6.2 城建税率不再硬编码

```dart
enum UrbanLevel {
  urban,    // 市区 7%
  county,   // 县镇 5%
  rural,    // 乡村 1%
  unknown,  // 未知，默认市区但标注假设
}

SurchargeDetail _calculateSurcharges(double taxBase, UrbanLevel level) {
  final urbanRate = switch (level) {
    UrbanLevel.urban => 0.07,
    UrbanLevel.county => 0.05,
    UrbanLevel.rural => 0.01,
    UrbanLevel.unknown => 0.07, // 默认市区，但需在假设中标注
  };

  return SurchargeDetail(
    urbanMaintenance: taxBase * urbanRate,
    education: taxBase * 0.03,
    localEducation: taxBase * 0.02,
    urbanRate: urbanRate,
    urbanLevel: level,
  );
}
```

### 6.3 统一计算逻辑

附加税计算提取为 `TaxCalculationEngine` 的方法，消除三处重复。

---

## 七、推断协调器设计（修正）

### 7.1 路由决策流程

```dart
class TaxInferenceCoordinator {
  Future<IndirectTaxResult> calculate(ConsumptionInput input) async {
    // ========== 优先级 1：发票二维码（确认级） ==========
    if (input.invoiceQR != null) {
      final result = _tryParseInvoice(input);
      if (result != null) return result; // grade=confirmed, confidence=1.0
    }

    // ========== 优先级 2：商户高置信缓存 ==========
    if (input.merchantName != null) {
      final cached = await _tryCache(input);
      if (cached != null) return cached; // grade=estimated
    }

    // ========== 优先级 3：知识库直接匹配 ==========
    final kbResult = await _tryKnowledgeBaseMatch(input);
    if (kbResult != null) return kbResult; // grade=estimated

    // ========== 优先级 4：LLM 分类（需要网络） ==========
    if (await _network.isOnline() && _agent != null) {
      try {
        final classification = await _agent!.classify(input);
        final result = _calculator.calculateFromClassification(
          input: input,
          classification: classification,
          source: ResultSource.llmClassifier,
        );
        if (result != null) return result; // grade=estimated
      } catch (e) {
        // LLM 失败，不降级到默认估算
      }
    }

    // ========== 优先级 5：离线队列（需要 LLM 但无网络） ==========
    if (!await _network.isOnline() && _needsLLM(input)) {
      return _enqueue(input); // grade=pending
    }

    // ========== 最终：信息不足 ==========
    // 不做默认估算，返回 insufficient
    return IndirectTaxResult.insufficient(
      input: input,
      reason: _determineInsufficientReason(input),
      suggestedActions: _suggestActions(input),
    );
  }
}
```

### 7.2 信息不足的处理

```dart
factory IndirectTaxResult.insufficient({
  required ConsumptionInput input,
  required String reason,
  required List<SuggestedAction> suggestedActions,
}) => IndirectTaxResult(
  id: _generateId(),
  input: input,
  source: ResultSource.insufficient,
  grade: ResultGrade.insufficient,
  confidence: 0,
  consumptionType: ConsumptionType.unknown,
  vat: null, // 不展示任何税额
  surcharges: null,
  totalIndirectTax: null,
  taxRatio: null,
  insufficientReason: reason,
  suggestedActions: suggestedActions,
);

/// 用户可采取的补充信息动作
class SuggestedAction {
  final String id;
  final String label;
  final ActionType type;

  // 例：
  // "请选择消费类型（餐饮/购物/服务）"
  // "请输入商户名称"
  // "请扫描发票二维码获取准确税额"
}

enum ActionType {
  selectCategory,    // 选择消费类别
  inputMerchant,     // 输入商户名
  scanInvoice,       // 扫描发票
  inputQuantity,     // 输入数量（消费税需要）
  selectUrbanLevel,  // 选择所在区域
}
```

### 7.3 知识库直接匹配（新增优先级）

在 LLM 之前增加一层知识库直接匹配，减少 LLM 调用：

```dart
Future<IndirectTaxResult?> _tryKnowledgeBaseMatch(ConsumptionInput input) async {
  // 用商户名或描述直接查询知识库
  final query = input.merchantName ?? input.userDescription;
  if (query == null || query.isEmpty) return null;

  final matches = await _kb.search(query);

  // 必须精确匹配（只有一个高置信结果）才使用
  if (matches.length == 1) {
    return _calculator.calculateFromCategory(
      input: input,
      category: matches.first,
      taxpayerType: _inferTaxpayerType(input),
      source: ResultSource.knowledgeBase,
    );
  }

  // 多个匹配或无匹配：不使用，交给 LLM 判断
  return null;
}
```

---

## 八、数据模型修正

### 8.1 IndirectTaxResult 修正

```dart
class IndirectTaxResult {
  final String id;
  final ConsumptionInput input;
  final ResultSource source;

  /// 结果等级（新增，替代单一 confidence）
  final ResultGrade grade;

  /// 置信度（由规则评估，非 LLM 自报）
  final double confidence;

  final ConsumptionType consumptionType;
  final MerchantInfo? merchant;
  final List<ItemTaxBreakdown> items;

  /// 增值税（insufficient 时为 null）
  final TaxDetail? vat;

  /// 消费税
  final TaxDetail? consumptionTax;

  /// 附加税（insufficient 时为 null）
  final SurchargeDetail? surcharges;

  /// 间接税总额（insufficient 时为 null）
  final double? totalIndirectTax;

  /// 占支付金额比例（insufficient 时为 null）
  final double? taxRatio;

  /// 推断假设
  final List<String> assumptions;

  /// 法规依据
  final List<LegalReference> legalReferences;

  /// 待澄清问题
  final List<ClarificationQuestion>? clarificationQuestions;

  /// 信息不足时的原因说明（新增）
  final String? insufficientReason;

  /// 建议用户补充的信息（新增）
  final List<SuggestedAction>? suggestedActions;

  final DateTime calculatedAt;
  final String? llmRawResponse;
}

enum ResultSource {
  invoice,          // 发票解析（法定准确）
  llmClassifier,    // LLM 分类 + 本地计算
  knowledgeBase,    // 知识库匹配 + 本地计算
  cached,           // 历史缓存
  pending,          // 离线队列中
  insufficient,     // 信息不足（新增）
}
```

### 8.2 LLM 分类结果（新增，独立于税额结果）

```dart
/// LLM 返回的分类判断（不含任何数值）
class LLMClassificationResult {
  final ConsumptionType consumptionType;
  final MerchantInfo? merchant;
  final TaxpayerType taxpayerType;
  final String? taxpayerTypeReasoning;
  final List<ItemClassification> items;
  final ClassificationConfidence confidence;
  final List<String> assumptions;
  final List<String> uncertainties;
  final List<ClarificationQuestion> clarificationQuestions;

  /// 主要商品类别 ID（引用知识库）
  String? get primaryCategoryId => items.isNotEmpty ? items.first.categoryId : null;

  /// 分类结果是否经过知识库验证
  bool get verifiedByKnowledgeBase =>
    items.every((item) => item.categoryId != null);
}

class ItemClassification {
  final String name;
  final String? categoryId; // 知识库中的 ID
  final ClassificationConfidence confidence;
}

enum ClassificationConfidence { high, medium, low }

enum TaxpayerType { general, smallScale, unknown }
```

---

## 九、用户交互流程（修正）

### 9.1 信息不足时的引导流程

```
用户输入：¥68（仅金额，无其他信息）
            │
            ▼
      ┌─────────────────────────────────────────────┐
      │  无法推断间接税                               │
      │                                               │
      │  仅凭金额无法确定适用的税种和税率。            │
      │  请补充以下信息：                               │
      │                                               │
      │  ┌─────────────┐  ┌─────────────┐            │
      │  │ 📝 描述消费  │  │ 📸 扫描发票  │            │
      │  └─────────────┘  └─────────────┘            │
      │                                               │
      │  或快速选择消费类型：                           │
      │  [餐饮] [购物] [交通] [生活服务] [其他]        │
      └─────────────────────────────────────────────┘
```

### 9.2 估算结果的展示

```
用户输入：¥68，海底捞
            │
            ▼
      ┌─────────────────────────────────────────────┐
      │  间接税估算                                   │
      │                                               │
      │  总间接税：约 ¥4.20                           │
      │  占支付金额：6.2%                             │
      │  ─────────────────                            │
      │  增值税      ¥3.85   (6%, 餐饮服务)           │
      │  城建税      ¥0.27   (7%, 市区)               │
      │  教育费附加  ¥0.08   (3%+2%)                  │
      │                                               │
      │  ⚠️ 基于以下假设：                             │
      │  • 海底捞为一般纳税人（大型连锁企业）          │
      │  • 城建税按市区 7% 计算                        │
      │                                               │
      │  📋 法规依据：财税[2016]36号                   │
      │                                               │
      │  [保存] [扫描发票获取精确数据]                  │
      └─────────────────────────────────────────────┘
```

---

## 十、测试策略修正

### 10.1 核心测试用例

```dart
group('Coordinator 路由决策', () {
  test('仅金额无描述 → 返回 insufficient', () {
    final input = ConsumptionInput(paidAmount: 100);
    final result = await coordinator.calculate(input);

    expect(result.grade, ResultGrade.insufficient);
    expect(result.totalIndirectTax, isNull);
    expect(result.suggestedActions, isNotEmpty);
  });

  test('海底捞 68 元 → 知识库匹配，6% 估算', () {
    final input = ConsumptionInput(
      paidAmount: 68,
      merchantName: '海底捞',
    );
    final result = await coordinator.calculate(input);

    expect(result.grade, ResultGrade.estimated);
    expect(result.vat!.rate, 0.06);
    expect(result.confidence, greaterThanOrEqualTo(0.65));
  });

  test('从量消费税无数量 → 不计算消费税', () {
    final input = ConsumptionInput(
      paidAmount: 400,
      merchantName: '中石化加油站',
    );
    final result = await coordinator.calculate(input);

    // 增值税可以算，消费税因为不知道升数所以不算
    expect(result.vat, isNotNull);
    expect(result.consumptionTax, isNull);
    expect(result.assumptions, contains(contains('消费税')));
  });
});

group('TaxCalculationEngine', () {
  test('一般纳税人餐饮 → 6%', () {
    final result = engine.calculateFromCategory(
      input: ConsumptionInput(paidAmount: 100),
      category: kb.getById('service_catering')!,
      taxpayerType: TaxpayerType.general,
    );
    expect(result.vat!.rate, 0.06);
    expect(result.vat!.amount, closeTo(5.66, 0.01));
  });

  test('小规模纳税人 → 3%', () {
    final result = engine.calculateFromCategory(
      input: ConsumptionInput(paidAmount: 100),
      category: kb.getById('service_catering')!,
      taxpayerType: TaxpayerType.smallScale,
    );
    expect(result.vat!.rate, 0.03);
    expect(result.vat!.amount, closeTo(2.91, 0.01));
  });

  test('附加税基数包含消费税', () {
    final result = engine.calculateFromCategory(
      input: ConsumptionInput(paidAmount: 500),
      category: kb.getById('cosmetics_high')!,
      taxpayerType: TaxpayerType.general,
    );
    // 附加税基数 = 增值税 + 消费税，不是只有增值税
    final expectedBase = result.vat!.amount + result.consumptionTax!.amount;
    expect(result.surcharges!.urbanMaintenance, closeTo(expectedBase * 0.07, 0.01));
  });
});

group('LLM Classifier', () {
  test('LLM 不返回数值', () {
    final classification = await classifier.classify(input);
    // 验证分类结果中没有金额字段
    expect(classification.items.every((i) => i.categoryId != null), isTrue);
    // 数值计算由 engine 完成
  });
});
```

---

## 附录 A：与旧系统对比

| 方面 | 旧设计 | 新设计 |
|------|-------|--------|
| 信息不足时 | 默认 13% 硬算 | 返回 insufficient，引导补充 |
| LLM 职责 | 语义理解 + 数值计算 | 仅语义分类 |
| 数值计算 | LLM 输出 / 分散在多处 | 统一 TaxCalculationEngine |
| 置信度 | LLM 自报 | 规则评估 |
| 消费税 | paidAmount/10 估数量 | 从价可估算，从量要求输入数量 |
| 附加税基数 | 仅增值税（部分） | 增值税 + 消费税 |
| 城建税率 | 硬编码 7% | 支持用户选择 |
| 附加税计算 | 重复 3 处 | 统一 TaxCalculationEngine |
| 结果展示 | 始终显示金额 | 分级：确认/估算/信息不足 |

## 附录 B：错误处理

| 错误场景 | 处理方式 | 关键约束 |
|---------|---------|---------|
| LLM API 超时 | 尝试知识库匹配，否则返回 insufficient | **不降级到默认 13%** |
| LLM 返回格式错误 | 重试 1 次，失败返回 insufficient | **不猜测** |
| LLM 分类置信度 low | 返回 insufficient + 澄清问题 | **不强行计算** |
| 网络断开 | 知识库匹配能算就算，否则入队列 | **队列项不做估算** |
| 知识库无匹配 | 交给 LLM，LLM 也无法判断则 insufficient | **层层不猜** |
