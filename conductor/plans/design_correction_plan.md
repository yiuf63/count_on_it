# 修正计划：间接税推断系统

基于详细设计修订版，本计划列出将现有实现修正为"宁缺勿错"方案所需的全部变更。

---

## 阶段一：数据模型修正

### 1.1 修改 `indirect_tax_models.dart`

**变更**：
- `IndirectTaxResult` 中 `vat`、`surcharges`、`totalIndirectTax`、`taxRatio` 改为可空类型
- 新增 `ResultGrade` 枚举（confirmed / estimated / insufficient）
- `IndirectTaxResult` 新增 `grade` 字段
- `ResultSource` 新增 `insufficient` 和 `knowledgeBase` 值，`llmAgent` 改名为 `llmClassifier`
- `TaxDetail` 新增 `isTransferEstimate`（消费税转嫁标记）和 `isPartial`（部分计算标记）
- 新增 `IndirectTaxResult.insufficient()` 工厂方法
- 新增 `SuggestedAction` 类和 `ActionType` 枚举
- `IndirectTaxResult` 新增 `insufficientReason`、`suggestedActions` 字段

**验收**：
- 编译通过
- 现有 `IndirectTaxResult.pending()` 工厂方法保持兼容
- 序列化测试通过

### 1.2 新建 `llm_classification_result.dart`

**内容**：
- `LLMClassificationResult` 类（不含数值，只含分类判断）
- `ItemClassification` 类
- `ClassificationConfidence` 枚举（high / medium / low）
- `TaxpayerType` 枚举（general / smallScale / unknown）

**验收**：
- 编译通过
- 序列化测试通过

### 1.3 修改 `policy_model.dart`

**变更**：
- `SurchargeDetail` 新增 `urbanLevel` 字段
- 新增 `UrbanLevel` 枚举（urban / county / rural / unknown）

---

## 阶段二：计算引擎重构

### 2.1 新建 `tax_calculation_engine.dart`

**内容**：
- `TaxCalculationEngine` 类，集中所有数值计算
- `calculateFromCategory()` — 根据知识库类别 + 纳税人类型计算
- `calculateFromClassification()` — 根据 LLM 分类结果计算
- `calculateFromInvoice()` — 从发票数据计算（迁移自 InvoiceParser）
- `_resolveVATRate()` — 根据纳税人类型确定增值税率
- `_estimateConsumptionTax()` — 消费税处理（从价估算、从量不算）
- `_calculateSurcharges()` — 统一附加税计算（基数 = 增值税 + 消费税）
- `ConfidenceEvaluator` 类 — 基于规则的置信度评估

**关键约束**：
- 从量消费税（无数量信息时）返回 null 而非瞎估
- 附加税基数 = 增值税 + 消费税
- 城建税率通过 UrbanLevel 参数传入

**验收**：
- 单元测试覆盖：一般纳税人各税率、小规模纳税人、附加税基数正确性
- 消费税从量场景返回 null

### 2.2 删除重复的附加税计算

**变更**：
- 移除 `invoice_parser.dart` 中的 `_calculateSurcharges()`
- 移除 `local_rule_engine.dart` 中的 `_calculateSurcharges()`
- 移除 `tax_inference_coordinator.dart` 中的 `_calculateSurcharges()`
- 以上全部改为调用 `TaxCalculationEngine` 的方法

---

## 阶段三：LocalRuleEngine 修正

### 3.1 修改 `local_rule_engine.dart`

**变更**：
- 删除 `_defaultEstimate()` 方法 — 这是核心修正，不再提供无依据的默认值
- 修正 `_isSimpleCase()` 正则表达式 — 移除 `|` 两侧空格
- `infer()` 返回类型改为 `IndirectTaxResult?`（可能返回 null 表示无法推断）
- 无法匹配知识库时返回 null 而非默认 13%
- 消费税计算委托给 `TaxCalculationEngine`
- 移除 `_calculateConsumptionTax()` 中 `paidAmount / 10` 的硬编码估算

**验收**：
- 商户名 "海底捞" → 匹配 service_catering → 6%
- 商户名 "某某不知名小店" → 返回 null
- 正则匹配测试（"餐厅"能匹配、"餐厅 "不需要匹配）

---

## 阶段四：LLM Agent 修正

### 4.1 修改 `tax_inference_agent.dart`

**变更**：
- 类名改为 `TaxClassifier`（语义更准确）或保留原名但修正职责
- `infer()` 方法改名为 `classify()`，返回 `LLMClassificationResult` 而非 `IndirectTaxResult`
- 修正 System Prompt：禁止 LLM 做数值计算，只做分类
- 修正输出 JSON 格式：移除所有 amount/rate 数值字段
- 新增 `_parseClassification()` 替代 `_parseResult()`
- 接入知识库：LLM 输出的 `category_id` 必须引用知识库中已有的 ID
- `_knowledgeBase` 字段实际使用（当前标记为 unused）

**验收**：
- LLM 返回的结果中不含金额
- 分类结果能正确映射到知识库 category_id
- Mock 测试通过

### 4.2 修改 System Prompt

**关键变更**：
- 明确禁止计算数值
- 要求输出知识库 category_id
- 纳税人类型判断指南
- 信息不足时必须标注 low confidence

---

## 阶段五：协调器修正

### 5.1 修改 `tax_inference_coordinator.dart`

**变更**：
- 移除 `_fromCache()` 中的直接计算，改为调用 `TaxCalculationEngine`
- 移除 `_calculateSurcharges()` 方法
- 新增优先级 3：知识库直接匹配（在 LLM 之前）
- LLM 返回分类后，由 `TaxCalculationEngine` 做计算
- 最终兜底改为返回 `IndirectTaxResult.insufficient()` 而非调用 `_localEngine.infer()` 的默认估算
- `_shouldUseLLM()` 逻辑调整：移除金额 > 500 的硬性阈值

**验收**：
- 仅金额无描述 → insufficient
- 有商户名且匹配知识库 → estimated（不调 LLM）
- 有描述需要 LLM → LLM 分类 + 本地计算
- LLM 失败 → insufficient（不降级到 13%）

### 5.2 修改 `invoice_parser.dart`

**变更**：
- `createResultFromInvoice()` 中的附加税计算委托给 `TaxCalculationEngine`
- 附加税计税基数注明"仅基于发票上的增值税额，未含消费税"

---

## 阶段六：UI 修正

### 6.1 修改 `indirect_tax_breakdown_card.dart`

**变更**：
- 新增 insufficient 状态的 UI：不显示金额，显示"信息不足"说明和补充信息引导按钮
- estimated 状态显示假设条件和"扫描发票获取精确数据"提示
- 消费税标注"转嫁估算"时显示说明文案
- 修复 `Chip.onDeleted` → 改为 `ActionChip.onPressed` 或 `ChoiceChip`
- 修复 deprecated `withOpacity` → `withValues`

### 6.2 修改 `vat_calculator_view.dart`

**变更**：
- 智能推断模式添加"计算"提交按钮（当前无法触发计算）
- 修复 AppBar leading 溢出（两个 IconButton 超出 56px）
- insufficient 结果展示补充信息引导 UI
- 添加消费类型快速选择（餐饮/购物/交通/服务）作为补充信息入口

### 6.3 修改 `pending_queue_view.dart`

**变更**：
- 修复 deprecated `withOpacity`

---

## 阶段七：数据层修正

### 7.1 修改 `database_service.dart`

**变更**：
- 修复 `_parseJson()` — 使用 `jsonDecode()` 替代空 map 返回
- 修复 `addPendingCalculation()` — 使用 `jsonEncode()` 替代 `.toString()` 序列化
- 新增 `saveIndirectTaxResult()` 方法（当前 `_saveResult` 是空方法）

### 7.2 修改 `offline_queue_processor.dart`

**变更**：
- 实现 `_saveResult()` 方法（当前空方法体）
- LLM 分类结果由 `TaxCalculationEngine` 计算后再保存
- `_showNotification()` 实现实际通知或移除

### 7.3 修改 `vat_view_model.dart`

**变更**：
- `calculateIndirectTax()` 适配新的协调器接口
- 新增 `setIndirectTaxResult()` 已实现，检查兼容性
- 实现 `dispose()` — 停止 OfflineQueueProcessor 定时器，取消 NetworkChecker 订阅

---

## 阶段八：测试修正

### 8.1 修复现有失败测试

**变更**：
- 修复 3 个 `LocalRuleEngine` 测试 — mock DatabaseService 或使用 sqflite_common_ffi
- 修复 3 个 `VATCalculatorView` Widget 测试 — 适配新的双模式 UI（两个 TextField、智能推断开关）

### 8.2 新增测试

**TaxCalculationEngine 单元测试**：
- 一般纳税人各税率（13%/9%/6%）计算正确
- 小规模纳税人 3% 计算正确
- 附加税基数 = 增值税 + 消费税
- 从价消费税估算正确
- 从量消费税无数量时返回 null
- 城建税各档位（7%/5%/1%）

**Coordinator 路由测试**：
- 仅金额 → insufficient
- 商户匹配知识库 → estimated（不调 LLM）
- LLM 失败 → insufficient（不降级）

**ConfidenceEvaluator 测试**：
- 各来源的置信度评分符合预期

---

## 实施顺序

```
阶段一：数据模型修正
├── 1.1 indirect_tax_models.dart（扩展）
├── 1.2 llm_classification_result.dart（新建）
└── 1.3 policy_model.dart（扩展）

阶段二：计算引擎重构
├── 2.1 tax_calculation_engine.dart（新建，核心）
└── 2.2 删除三处重复的 _calculateSurcharges

阶段三：LocalRuleEngine 修正
└── 3.1 local_rule_engine.dart（删除默认估算，修正正则）

阶段四：LLM Agent 修正
├── 4.1 tax_inference_agent.dart（分类器，不做计算）
└── 4.2 System Prompt 修正

阶段五：协调器修正
├── 5.1 tax_inference_coordinator.dart（insufficient 兜底）
└── 5.2 invoice_parser.dart（委托计算）

阶段六：UI 修正
├── 6.1 indirect_tax_breakdown_card.dart（insufficient 展示）
├── 6.2 vat_calculator_view.dart（计算按钮、溢出修复）
└── 6.3 pending_queue_view.dart（deprecated 修复）

阶段七：数据层修正
├── 7.1 database_service.dart（序列化修复）
├── 7.2 offline_queue_processor.dart（saveResult 实现）
└── 7.3 vat_view_model.dart（dispose、适配）

阶段八：测试修正
├── 8.1 修复 6 个失败测试
└── 8.2 新增 TaxCalculationEngine / Coordinator / ConfidenceEvaluator 测试
```

---

## 关键里程碑

| 里程碑 | 达成标志 |
|--------|---------|
| **计算引擎可用** | TaxCalculationEngine 单元测试全通过 |
| **默认估算消除** | LocalRuleEngine 不再有 _defaultEstimate，Coordinator 兜底为 insufficient |
| **LLM 职责限定** | Agent 仅返回分类，不含数值；计算由 Engine 执行 |
| **UI 适配完成** | insufficient 状态有引导 UI，estimated 状态有假设标注 |
| **数据层修复** | 序列化正确，队列可往返，结果可持久化 |
| **测试全通过** | 0 个失败测试，新增测试覆盖核心修正 |
