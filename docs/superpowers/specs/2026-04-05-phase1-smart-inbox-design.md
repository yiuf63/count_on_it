# Phase 1 设计：智能记账 + 税务分析

## 目标

将现有"增值税计算器"改造为**智能记账 + 税务分析**应用。用户通过语音、文字、图片输入收支信息，系统自动解析、分类、算税、生成流水记录。LLM 无法确定时支持多轮对话追问，离线时降级到本地规则引擎并标记为"可升级"。

**产品定位：** 用户为了记账而来，为了税务洞察而留。

## 架构概览

```
┌─────────────────────────────────────────┐
│           单页融合界面                    │
│  ┌───────────────────────────────────┐  │
│  │  时间线收件箱 (ListView)           │  │
│  │  - 流水记录卡片 (支出/收入/转账)    │  │
│  │  - 税务明细（支出时自动关联）       │  │
│  │  - 追问卡片 (快捷选项/自由对话)     │  │
│  │  - 处理中卡片                      │  │
│  └───────────────────────────────────┘  │
│  ┌───────────────────────────────────┐  │
│  │  底部输入栏                        │  │
│  │  [语音] [文字输入框] [图片] [发送] │  │
│  └───────────────────────────────────┘  │
└─────────────────────────────────────────┘
         │                    │
         ▼                    ▼
┌─────────────┐      ┌──────────────┐
│ 本地规则引擎 │      │ LLM API 调用 │
│ (兜底)       │◄─────│ (主处理)      │
└─────────────┘      └──────────────┘
         │                    │
         ▼                    ▼
┌─────────────────────────────────────────┐
│  数据库 (sqflite)                        │
│  - Account 表 (账户)                     │
│  - Transaction 表 (流水)                 │
│  - TaxRecord 表 (税务，关联流水)          │
└─────────────────────────────────────────┘
```

## 数据模型

### 枚举

```dart
enum RecordSource {
  manual,          // 手动输入（旧版兼容）
  conversation,    // 对话输入
  image,           // 图片识别
  invoicePdf,      // 电子发票 PDF
  voice,           // 语音输入
}

enum RecordStatus {
  processing,          // LLM 处理中
  confirmed,           // 已确认
  estimated,           // 估算
  needsClarification,  // 需要用户确认
  failed,              // 处理失败
  pendingUpgrade,      // 本地规则处理，待 LLM 升级
}

enum AccountType { bank, wechat, alipay, cash, credit }
enum TransactionType { expense, income, transfer }
```

### 账户模型

```dart
class Account {
  final int? id;
  final String name;           // "招商银行储蓄卡"
  final AccountType type;
  double initialBalance;       // 初始余额
  double currentBalance;       // = initialBalance + 所有流水净额
  final String? icon;
  final bool isDefault;
}
```

### 流水模型

```dart
class Transaction {
  final int? id;
  final double amount;
  final TransactionType type;
  final int? fromAccountId;    // 转出（支出/转账）
  final int? toAccountId;      // 转入（收入/转账）
  final DateTime dateTime;
  final String? category;      // "餐饮", "工资", "转账"
  final String? note;          // 用户原始输入
  final String? merchantName;
  final RecordSource source;
  final RecordStatus status;
  final int? taxRecordId;      // 关联的税务记录（支出时）
}
```

### 税务记录模型

```dart
class TaxRecord {
  final int? id;
  final int? transactionId;    // 关联的流水
  final double totalAmount;
  final double? netAmount;
  final double? taxAmount;
  final double? rate;
  final DateTime dateTime;
  final String? merchantName;
  final String? userNote;
  final RecordSource source;
  final RecordStatus status;
  final double confidence;
  final List<String>? clarificationQuestions;
  final List<List<String>>? clarificationOptions;
  final String? imagePath;
  final String? invoicePath;
}
```

### LLM 交互模型

```dart
class LLMRequest {
  final String userInput;
  final String? imageBase64;
  final List<Transaction> recentHistory;
  final List<Account> accounts;
}

class LLMResponse {
  final TransactionType? transactionType;
  final double? amount;
  final int? fromAccountId;
  final int? toAccountId;
  final String? category;
  final String? merchantName;
  // 税务相关（仅支出）
  final double? taxRate;
  final String? taxReasoning;
  final bool needsClarification;
  final List<String> questions;
  final List<List<String>> options;
  final double confidence;
}
```

### 数据库设计

**新增表：**
- `accounts`：id, name, type, initial_balance, current_balance, icon, is_default
- `transactions`：id, amount, type, from_account_id, to_account_id, date_time, category, note, merchant_name, source, status, tax_record_id

**扩展表：**
- `tax_records` 增加：transaction_id, user_note, source, status, confidence, clarification_questions (JSON), clarification_options (JSON), image_path, invoice_path

**迁移：** 已有记录 `source = 'manual'`, `status = 'confirmed'`, `confidence = 1.0`。

## UI 组件

### TimelineInboxView（主界面）

```
┌─────────────────────────┐
│  我的账本     [综合税率] │ ← 顶部摘要
├─────────────────────────┤
│  支出综合税率: 8.2%      │ ← 可点击展开
│  本月支出 ¥3,200 税额 ¥262│
├─────────────────────────┤
│  今天                    │
│  ┌─────────────────────┐│
│  │ 💬 "海底捞吃了300"   ││ ← 用户原始输入（可折叠）
│  └─────────────────────┘│
│  ┌─────────────────────┐│
│  │ 📤 支出  ¥300        ││ ← 流水卡片
│  │    餐饮 · 微信       ││
│  │    └─ 税额 ¥16.98    ││ ← 关联税额（可展开）
│  └─────────────────────┘│
│                         │
│  昨天                    │
│  ┌─────────────────────┐│
│  │ 📥 收入  ¥20,000     ││
│  │    工资 · 银行卡     ││
│  └─────────────────────┘│
│  ┌─────────────────────┐│
│  │ ❓ 需要确认          ││ ← 追问卡片
│  │ "买了些东西花了100"  ││
│  │ 请问是什么类型？     ││
│  │ [餐饮] [购物] [其他] ││
│  └─────────────────────┘│
│                         │
│  [🎤] [说点什么...] [📷] ││ ← 底部输入栏
└─────────────────────────┘
```

### 卡片类型

| 卡片 | 用途 | 状态 |
|------|------|------|
| `TransactionCard` | 流水记录（支出/收入/转账） | `confirmed`, `estimated` |
| `ClarificationCard` | 追问（快捷选项 or 自由对话） | `needsClarification` |
| `ProcessingCard` | 处理中 | `processing` |
| `ErrorCard` | 处理失败 + 重试 | `failed` |
| `PendingUpgradeCard` | 本地规则推断，可升级 | `pendingUpgrade` |

### ChatInputBar（底部输入栏）

- 默认：文字输入框 + 发送按钮
- 长按麦克风：录音中动画，松开发送
- 图片图标：打开 `ImagePicker` 选择相册
- 录音质量差 + 有网络 → fallback 到 LLM 语音 API
- 离线时提示："当前离线，使用本地规则推断（联网后可升级）"

### 账户管理页

- 入口：侧边栏或设置页
- 显示所有账户及余额
- 添加/编辑/删除账户
- 对账功能：输入实际余额 → 自动计算差额 → 记为"未分类调整"

## 交互流程

### 记账流程

1. 用户输入（文字/语音/图片） → 显示 `ProcessingCard`
2. LLM 解析 → 生成 `Transaction` + 支出时关联 `TaxRecord`
3. 结果替换为 `TransactionCard` 或 `ClarificationCard`
4. 用户确认/补充 → 更新状态为 `confirmed`
5. 账户余额自动更新

### 金额歧义处理

| 用户输入模式 | 默认行为 | 追问条件 |
|-------------|---------|---------|
| "发工资/收入/赚了" | 税后收入 | LLM 不确定时问"税前还是税后？" |
| "买/花/消费/付了" | 含税价 | 直接拆分税额 |
| "转账/转给" | 账户间转账 | 不确定账户时问"从哪个账户？" |
| 模糊描述 | 本地规则推断 | 标记 `pendingUpgrade` |

### 追问机制

- **快捷选项卡片**：简单歧义（税前/税后、消费类型、账户选择）
- **自由对话追问**：复杂情况（"有社保扣除吗？" → 用户打字回复）
- 多轮对话上下文保留 3 轮，追问卡片属于对应记录的子节点
- 用户可随时在输入栏回复追问

### 对账流程

1. 用户进入账户详情 → 点击"对账"
2. 输入当前实际余额
3. 系统计算差额 = 实际 - 账面
4. 差额自动记为"未分类调整"流水
5. 对账历史可追溯

## 错误处理

### LLM API 失败
- 网络错误/超时 → `ErrorCard` + "重试"
- 连续 3 次失败 → 降级到 `LocalRuleEngine`，标记 `pendingUpgrade`

### LLM 返回格式异常
- JSON 解析失败 → 降级到规则引擎，标记 `pendingUpgrade`

### 用户忽略追问
- 追问卡片保留，标记"待确认"
- 下次打开 app 提示："您有 N 条待确认记录"
- 超过 7 天 → 标记 `estimated`，仍保留 `pendingUpgrade`

### 离线行为
- 全部走 `LocalRuleEngine`，标记 `pendingUpgrade`
- 网络恢复后 `OfflineQueueProcessor` 批量用 LLM 重新处理

### 语音失败
- 权限被拒 → 引导系统设置
- 录音太短 → "未检测到语音"
- 质量差 + 无网络 → fallback 文字输入

## 延迟智能升级

- 本地规则处理的记录标记 `pendingUpgrade`
- 时间线显示角标："🔄 规则推断，可升级"
- 网络恢复后，后台自动用 LLM 重新处理
- 用户可手动点击记录 → "用智能重新分析"
- LLM 处理完 → 更新记录，显示"已升级为智能分析"

## 综合税率（Phase 1 简化版）

Phase 1 只计算**支出端间接税**：

```
支出综合税率 = Σ(所有支出税额) ÷ Σ(所有支出总额)
```

- 时间线顶部显示摘要卡片（税率 + 本月支出/税额）
- 点击展开详情（按分类/账户的税额分布）
- 收入端个税 + 完整综合税率 = Phase 2

## LLM 配置

- 开发者内置 API Key（MVP 阶段）
- 支持 OpenAI / 通义千问（通过 `PolicyConfig` 远程切换）
- Key 轮换和限流由后端控制（Phase 2）

## 现有代码复用

| 现有组件 | 用途 | 改动 |
|---------|------|------|
| `VATCalculator` | 纯计算逻辑 | 保留，被 `MessageProcessor` 调用 |
| `DatabaseService` | 持久化 | 扩展：新增 accounts/transactions 表，迁移 tax_records |
| `LocalRuleEngine` | 规则推断兜底 | 保留 |
| `TaxCalculationEngine` | 税额计算 | 保留 |
| `PolicyService` | 远程配置 | 保留，用于 LLM 配置 |
| `VATViewModel` | 状态管理 | 扩展为 `AppViewModel`，管理流水/账户/税务 |
| `OCRParser` | 小票解析 | 保留，用于图片输入 |
| `InvoiceParser` | 发票二维码 | 保留，Phase 2 扩展 PDF |
| `OfflineQueueProcessor` | 离线队列 | 扩展：支持 LLM 升级队列 |
| `NetworkChecker` | 网络检测 | 保留 |

## 测试策略

- `LLMService` — mock HTTP，测试 JSON 解析和错误处理
- `MessageProcessor` — 测试 LLM → 规则引擎 → 追问的完整流水线
- `AccountService` — 测试余额计算、转账、对账逻辑
- `ChatInputBar` — widget 测试：文字、语音、图片
- `TimelineInboxView` — widget 测试：卡片渲染、日期分组、追问交互
- 数据库迁移测试 — 旧数据迁移，新表读写
- 对账逻辑测试 — 差额计算、调整记录生成
