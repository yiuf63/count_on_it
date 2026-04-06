# 实施计划：LLM Agent 驱动的间接税推断系统

## 概述

本计划将现有的简单 VAT 税率推断系统升级为完整的 LLM Agent 驱动的间接税推断系统，支持增值税、消费税、附加税的完整计算，并具备离线队列处理能力。

---

## 阶段一：新数据模型

**目标**：创建新的数据结构，与旧系统并存，不破坏现有功能

### 步骤

#### 1. 创建 `lib/src/api/indirect_tax_models.dart`

定义以下核心模型：

- `ConsumptionInput` - 消费输入数据（金额、描述、OCR 文本、发票二维码等）
- `IndirectTaxResult` - 间接税计算结果
- `TaxDetail` - 税种明细（增值税、消费税）
- `SurchargeDetail` - 附加税明细
- `LegalReference` - 法规依据
- `ClarificationQuestion` - 待澄清问题
- `PendingCalculation` - 离线待计算项
- 枚举类型：`InputSource`, `ResultSource`, `ConsumptionType`, `PendingStatus`

**验收标准**：
- [ ] 所有模型类编译通过
- [ ] 实现 `toJson()` / `fromMap()` 序列化方法
- [ ] 编写单元测试验证序列化正确性

---

#### 2. 扩展 `lib/src/api/policy_model.dart`

在现有 `PolicyConfig` 中增加税率知识库支持：

- 新增 `TaxCategory` 类（商品类别、增值税率、消费税配置、关键词、法规依据）
- 新增 `ConsumptionTaxConfig` 类（从价/从量/复合计税）
- `PolicyConfig` 增加 `categories` 字段
- 更新 `PolicyConfig.fromJson()` 解析逻辑

**验收标准**：
- [ ] `TaxCategory` 和 `ConsumptionTaxConfig` 编译通过
- [ ] 现有 `VATRate` 和 `TaxMatcher` 保持不变（向后兼容）
- [ ] 单元测试验证新旧字段共存

---

#### 3. 创建 `lib/src/api/tax_knowledge_base.dart`

实现本地税率知识库查询服务：

- `TaxKnowledgeBase` 类
- `search(String query)` - 关键词搜索
- `getById(String id)` - 按 ID 查询
- `_loadDefault()` - 加载默认知识库（从 assets 或硬编码）

**验收标准**：
- [ ] 能根据关键词返回匹配的税目类别
- [ ] 支持模糊匹配
- [ ] 单元测试覆盖主要查询场景

---

### 依赖关系

```
1. indirect_tax_models.dart（无依赖）
        ↓
2. policy_model.dart（依赖 models）
        ↓
3. tax_knowledge_base.dart（依赖 policy_model）
```

---

## 阶段二：数据库迁移

**目标**：新增离线队列等表，不影响现有数据和功能

### 步骤

#### 1. 升级 `lib/src/api/database_service.dart`

**数据库版本升级**：从 version 2 升级到 version 3

**新增表结构**：

```sql
-- 离线计算队列表
CREATE TABLE pending_calculations(
  id TEXT PRIMARY KEY,
  input_json TEXT NOT NULL,
  created_at TEXT NOT NULL,
  status TEXT NOT NULL,
  retry_count INTEGER DEFAULT 0,
  last_error TEXT,
  last_attempt_at TEXT
);

-- Agent 对话历史表
CREATE TABLE agent_conversations(
  id TEXT PRIMARY KEY,
  calculation_id TEXT,
  messages_json TEXT NOT NULL,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
```

**新增操作方法**：

- `addPendingCalculation(PendingCalculation item)` - 添加待计算项
- `getPendingCalculations()` - 获取所有待处理项
- `updatePendingStatus(String id, String status, {String? error})` - 更新状态
- `incrementRetry(String id)` - 增加重试次数
- `saveConversation(Messages messages)` - 保存对话历史
- `getConversation(String calculationId)` - 获取对话历史

**验收标准**：
- [ ] 数据库版本从 2 升级到 3
- [ ] 现有 `tax_records` 和 `merchant_preferences` 表不受影响
- [ ] 旧数据正常读取
- [ ] 新增 CRUD 方法单元测试通过

---

#### 2. 创建 `lib/src/api/network_checker.dart`

实现网络状态检测工具：

- `NetworkChecker` 类
- `Future<bool> isOnline()` - 检查是否在线
- `Stream<bool> get onStatusChange` - 监听网络状态变化

**验收标准**：
- [ ] 能正确检测网络连接状态
- [ ] 网络变化时触发流事件
- [ ] 模拟测试（mock）可用

---

### 依赖关系

```
database_service.dart（新增方法）
        ↓
network_checker.dart（独立工具）
```

---

## 阶段三：LLM Agent 核心

**目标**：实现智能推断引擎，与旧引擎并存

### 步骤

#### 1. 创建 `lib/src/api/local_rule_engine.dart`

实现简单场景的快速推断（不调用 LLM）：

- `LocalRuleEngine` 类
- `infer(ConsumptionInput input)` - 主推断方法
- `_isSimpleCase(ConsumptionInput input)` - 判断是否为简单场景
- `_quickInfer(ConsumptionInput input)` - 快速推断逻辑
- `_defaultEstimate(ConsumptionInput input)` - 默认估算

**简单场景定义**：
- 商户名包含明确关键词（餐厅、加油站等）
- 单一服务类型（餐饮、理发、打车）
- 有高置信度的历史缓存

**验收标准**：
- [ ] 简单场景能在 50ms 内返回结果
- [ ] 结果包含置信度评分
- [ ] 单元测试覆盖主要场景

---

#### 2. 创建 `lib/src/api/tax_inference_agent.dart`

实现 LLM 驱动的智能推断 Agent：

- `TaxInferenceAgent` 类
- 构造函数接收 `apiKey`, `baseUrl`, `TaxKnowledgeBase`
- `infer(ConsumptionInput input)` - 主推断方法
- `_buildPrompt(ConsumptionInput input)` - 构建用户 Prompt
- `_systemPrompt` - System Prompt 常量
- `_parseResult(String jsonContent, ConsumptionInput input)` - 解析 LLM 响应

**LLM 调用配置**：
- Model: `gpt-4o-mini`
- Temperature: `0.1`（低温度，确定性输出）
- Response Format: `json_object`
- Timeout: `30s`

**验收标准**：
- [ ] 能成功调用 LLM API
- [ ] 返回结构化 JSON 结果
- [ ] 解析后的 `IndirectTaxResult` 字段完整
- [ ] 错误处理完善（超时、格式错误、API 失败）
- [ ] Mock 测试（不实际调用 API）

---

#### 3. 创建 `lib/src/api/invoice_parser.dart`

实现发票二维码解析工具：

- `InvoiceParser` 类
- `parse(String qrContent)` - 解析二维码内容
- `InvoiceData` 内部类（发票代码、号码、金额、税额、日期、校验码）

**二维码格式**：
```
01,发票代码，发票号码，金额 (不含税),税额，开票日期，校验码后 6 位
```

**验收标准**：
- [ ] 能正确解析标准增值税发票二维码
- [ ] 提取法定税额（无需计算）
- [ ] 异常格式容错处理
- [ ] 单元测试覆盖各种发票格式

---

#### 4. 创建 `lib/src/config/llm_config.dart`

实现 LLM 配置管理：

- `LLMConfig` 类
- 从环境变量或配置文件读取：
  - API Key
  - Base URL
  - Model 名称
  - 成本限制（每日最大请求数、Token 限制）
- `CostController` 类
  - `canMakeRequest()` - 检查是否超出限额
  - `recordRequest(int tokenCount)` - 记录使用量

**验收标准**：
- [ ] 配置可从 `.env` 文件读取
- [ ] 敏感信息不硬编码
- [ ] 成本控制器正常工作

---

### 依赖关系

```
1. local_rule_engine.dart
   依赖：database_service, tax_knowledge_base, indirect_tax_models
   
2. invoice_parser.dart（独立工具）

3. llm_config.dart（独立配置）
        ↓
4. tax_inference_agent.dart
   依赖：local_rule_engine, invoice_parser, llm_config, 
        tax_knowledge_base, network_checker
```

---

## 阶段四：协调器与集成

**目标**：统一调度各引擎，完成 UI 集成

### 步骤

#### 1. 创建 `lib/src/api/tax_inference_coordinator.dart`

实现推断协调器（核心调度逻辑）：

- `TaxInferenceCoordinator` 类
- 依赖注入：`InvoiceParser`, `TaxInferenceAgent`, `LocalRuleEngine`, `DatabaseService`, `NetworkChecker`
- `calculate(ConsumptionInput input)` - 主计算方法

**路由决策流程**：

```
1. 发票二维码存在？
   └── 是 → InvoiceParser.parse() → 返回法定税额（最高优先级）

2. 商户有高置信度缓存？
   └── 是 → 直接返回缓存结果

3. 是否需要调用 LLM？（复杂场景判断）
   ├── 是 → 网络可用？
   │       ├── 是 → TaxInferenceAgent.infer()
   │       └── 否 → 加入离线队列，返回 pending 状态
   └── 否 → LocalRuleEngine.infer()（快速路径）
```

**验收标准**：
- [ ] 路由逻辑正确执行
- [ ] 各优先级顺序符合设计
- [ ] 离线时正确加入队列
- [ ] 集成测试覆盖所有分支

---

#### 2. 创建 `lib/src/api/offline_queue_processor.dart`

实现离线队列自动处理器：

- `OfflineQueueProcessor` 类
- `start()` - 启动处理器
- `_processQueue()` - 处理队列中的待计算项
- `_showNotification(PendingCalculation, IndirectTaxResult)` - 发送通知

**处理策略**：
- 监听网络状态变化，联网时自动触发
- 定时检查（每 5 分钟）
- 失败重试机制（最多 3 次）
- 完成后推送本地通知

**验收标准**：
- [ ] 网络恢复时自动处理队列
- [ ] 失败项正确重试
- [ ] 超过重试次数标记为 failed
- [ ] 本地通知正常发送

---

#### 3. 更新 `lib/src/vat_view_model.dart`

适配新的推断流程：

**新增字段**：
- `TaxInferenceCoordinator _coordinator`
- `IndirectTaxResult? _indirectTaxResult`
- `List<PendingCalculation> _pendingQueue`

**新增方法**：
- `calculateIndirectTax(ConsumptionInput input)` - 新计算方法
- `_refreshPendingQueue()` - 刷新待处理队列
- `_saveToHistory(IndirectTaxResult result)` - 保存结果

**保留方法**（向后兼容）：
- `setTotalAmount(double value)`
- `setTaxRate(double value)`
- `saveCurrentRecord(...)`

**初始化调整**：
- `initialize()` 方法中创建 Coordinator 和启动 QueueProcessor

**验收标准**：
- [ ] 新旧方法共存，互不影响
- [ ] 新计算流程正常工作
- [ ] 离线队列状态正确显示
- [ ] Widget 测试通过

---

#### 4. 创建 `lib/src/widgets/indirect_tax_breakdown_card.dart`

重构税额展示组件：

- `IndirectTaxBreakdownCard` 替换原有的 `VATResultCard`
- 支持展示：
  - 总间接税金额
  - 置信度指示器
  - 税额明细（可展开）
    - 增值税
    - 消费税（如有）
    - 城建税
    - 教育费附加
    - 地方教育附加
  - 法规依据列表
  - 待澄清问题（如有）
  - 离线 pending 状态提示

**验收标准**：
- [ ] 税额明细展示正确
- [ ] 置信度视觉反馈
- [ ] 可展开/收起详情
- [ ] Pending 状态友好提示
- [ ] Widget 测试通过

---

#### 5. 更新 `lib/src/vat_calculator_view.dart`

主界面适配新组件：

**修改点**：
- 导入 `IndirectTaxBreakdownCard`
- 替换 `VATResultCard` 为 `IndirectTaxBreakdownCard`
- 更新按钮回调，调用 `calculateIndirectTax()`
- 增加离线状态提示条

**可选增强**：
- 输入方式选择器（手动输入 / 小票扫描 / 发票扫码）
- 澄清问题弹窗
- 税额明细分享功能

**验收标准**：
- [ ] 界面正常渲染
- [ ] 新旧功能切换流畅
- [ ] 离线状态有明确提示
- [ ] 集成测试通过

---

#### 6. 创建 `lib/src/widgets/pending_queue_view.dart`

离线队列管理界面：

- `PendingQueueView` 页面
- 显示所有待处理项列表
- 每项显示：金额、商户、创建时间、状态
- 支持操作：
  - 手动重试
  - 删除待处理项
  - 查看处理进度

**验收标准**：
- [ ] 列表正确显示队列项
- [ ] 状态实时更新
- [ ] 手动操作生效
- [ ] Widget 测试通过

---

### 依赖关系

```
1. offline_queue_processor.dart
   依赖：database_service, tax_inference_agent, network_checker
   
2. indirect_tax_breakdown_card.dart
   依赖：indirect_tax_models
   
3. pending_queue_view.dart
   依赖：indirect_tax_models, database_service
        ↓
4. tax_inference_coordinator.dart
   依赖：invoice_parser, tax_inference_agent, 
        local_rule_engine, database_service, network_checker
        ↓
5. vat_view_model.dart
   依赖：coordinator, all above
        ↓
6. vat_calculator_view.dart
   依赖：vat_view_model, widgets
```

---

## 阶段五：测试与优化

**目标**：确保系统稳定可靠，优化性能和成本

### 步骤

#### 1. 单元测试补充

**覆盖范围**：
- [ ] 所有数据模型的序列化/反序列化
- [ ] `TaxKnowledgeBase` 查询逻辑
- [ ] `LocalRuleEngine` 推断逻辑
- [ ] `InvoiceParser` 解析逻辑
- [ ] `TaxInferenceAgent` Prompt 构建和结果解析（Mock LLM）
- [ ] `OfflineQueueProcessor` 队列处理逻辑
- [ ] `TaxInferenceCoordinator` 路由决策

**目标覆盖率**：>80%

---

#### 2. 集成测试

**测试场景**：
- [ ] 发票扫码 → 直接返回法定税额
- [ ] 简单餐饮消费 → 本地规则快速推断
- [ ] 复杂购物描述 → LLM Agent 推断
- [ ] 离线状态 → 加入队列
- [ ] 网络恢复 → 自动处理队列
- [ ] LLM 调用失败 → 降级到本地规则

---

#### 3. Prompt 优化

**优化方向**：
- 减少 Token 消耗（精简 Prompt）
- 提高输出稳定性（few-shot examples）
- 改善边界情况处理（添加示例）
- A/B 测试不同 Prompt 版本

**评估指标**：
- 输出格式正确率
- 推断准确度（与人工标注对比）
- Token 平均消耗量

---

#### 4. 成本调优

**优化策略**：
- 调整 `_shouldUseLLM()` 阈值，减少不必要调用
- 实现 Prompt 缓存（相似输入复用结果）
- 批量处理（多个待计算项合并请求）
- 设置更严格的成本限制

**监控指标**：
- 日均 LLM 调用次数
- 平均每次调用 Token 数
- 月度成本预估

---

#### 5. 性能优化

**优化点**：
- 知识库预加载（应用启动时）
- 数据库查询索引优化
- LLM 请求并发控制
- UI 渲染优化（懒加载）

**性能目标**：
- 本地规则推断 < 50ms
- LLM 推断 < 5s（含网络延迟）
- 离线队列处理不阻塞主线程

---

## 实施顺序总结

```
阶段一：新数据模型
├── 1. indirect_tax_models.dart
├── 2. policy_model.dart（扩展）
└── 3. tax_knowledge_base.dart

阶段二：数据库迁移
├── 1. database_service.dart（升级）
└── 2. network_checker.dart

阶段三：LLM Agent 核心
├── 1. local_rule_engine.dart
├── 2. invoice_parser.dart
├── 3. tax_inference_agent.dart
└── 4. llm_config.dart

阶段四：协调器与集成
├── 1. tax_inference_coordinator.dart
├── 2. offline_queue_processor.dart
├── 3. vat_view_model.dart（更新）
├── 4. indirect_tax_breakdown_card.dart
├── 5. vat_calculator_view.dart（更新）
└── 6. pending_queue_view.dart

阶段五：测试与优化
├── 1. 单元测试补充
├── 2. 集成测试
├── 3. Prompt 优化
├── 4. 成本调优
└── 5. 性能优化
```

---

## 关键里程碑

| 里程碑 | 达成标志 |
|--------|---------|
| **数据模型完成** | 阶段一所有文件编译通过，单元测试通过 |
| **数据库就绪** | 数据库升级成功，旧数据无损 |
| **Agent 可用** | LLM 调用成功，返回正确结构化的税额结果 |
| **协调器运行** | 完整推断流程跑通，路由决策正确 |
| **UI 集成完成** | 用户可正常使用新功能 |
| **测试通过** | 单元测试>80%，集成测试全过 |
| **生产就绪** | 性能达标，成本可控，无明显 Bug |

---

## 风险与缓解

| 风险 | 影响 | 缓解措施 |
|------|------|---------|
| LLM API 不稳定 | 推断失败 | 降级到本地规则，离线队列 |
| 成本超支 | 预算超标 | 严格控制调用条件，设置限额 |
| 推断不准确 | 用户体验差 | 置信度提示，用户校准机制 |
| 数据库迁移失败 | 数据丢失 | 充分测试，备份机制 |
| 性能下降 | 响应变慢 | 性能监控，优化热点路径 |

---

## 后续迭代方向

1. **多模态输入**：支持语音描述消费
2. **社交分享**：生成纳税足迹报告分享
3. **企业版**：对接企业 ERP，批量处理发票
4. **政策提醒**：税率变化主动通知用户
5. **AI 训练**：基于用户反馈微调专用模型
