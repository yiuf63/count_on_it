# Phase 1 设计：智能收件箱

## 目标

将现有"增值税计算器"改造为**时间线 + 收件箱**形态的智能税务助理。用户通过语音、文字、图片输入消费信息，系统自动解析、算税、生成记录。LLM 无法确定时追问用户，离线时降级到本地规则引擎并标记为"可升级"。

## 架构概览

```
┌─────────────────────────────────────────┐
│           单页融合界面                    │
│  ┌───────────────────────────────────┐  │
│  │      时间线收件箱 (ListView)       │  │
│  │  - 税务记录卡片                    │  │
│  │  - 追问卡片 (需要确认时)           │  │
│  │  - 处理中卡片 (LLM 计算中)         │  │
│  └───────────────────────────────────┘  │
│  ┌───────────────────────────────────┐  │
│  │      底部输入栏                    │  │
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
│         TaxRecord 数据库                 │
│  (已有: sqflite, 需扩展语音/图片字段)     │
└─────────────────────────────────────────┘
```

**核心改动：**
- 现有 `VATCalculatorView` → 替换为 `TimelineInboxView`（时间线收件箱）
- 新增 `ChatInputBar`（底部输入栏）
- 新增 `LLMService`（封装 API 调用）
- 新增 `MessageProcessor`（协调 LLM → 规则引擎 → 追问的流水线）
- 扩展 `TaxRecord` 模型（增加 `source`、`status`、`confidence`、`clarificationNeeded` 等字段）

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
  confirmed,           // 已确认（精确数据）
  estimated,           // 估算（LLM 推断）
  needsClarification,  // 需要用户确认
  failed,              // 处理失败
  pendingUpgrade,      // 本地规则处理，待 LLM 升级
}
```

### 扩展 TaxRecord

```dart
class TaxRecord {
  final int? id;
  final double totalAmount;
  final double? netAmount;
  final double? taxAmount;
  final double? rate;
  final DateTime dateTime;
  final String? merchantName;
  final String? userNote;           // 用户原始输入
  final RecordSource source;
  final RecordStatus status;
  final double confidence;          // 0-1
  final List<String>? clarificationQuestions;
  final List<List<String>>? clarificationOptions; // 每个问题的选项
  final String? imagePath;          // 关联图片本地路径
  final String? invoicePath;        // 关联发票文件路径
}
```

### LLM 交互模型

```dart
class LLMRequest {
  final String userInput;
  final String? imageBase64;
  final List<TaxRecord> recentHistory; // 辅助推断
}

class LLMResponse {
  final double? amount;
  final String? merchantName;
  final String? category;
  final double? rate;
  final String? reasoning;
  final bool needsClarification;
  final List<String> questions;
  final List<List<String>> options;
  final double confidence;
}
```

### 数据库迁移

`DatabaseService._createTaxRecordTable` 增加列：
- `user_note TEXT`
- `source TEXT DEFAULT 'manual'`
- `status TEXT DEFAULT 'confirmed'`
- `confidence REAL DEFAULT 1.0`
- `clarification_questions TEXT` (JSON)
- `clarification_options TEXT` (JSON)
- `image_path TEXT`
- `invoice_path TEXT`

已有记录迁移：`source = 'manual'`, `status = 'confirmed'`, `confidence = 1.0`。

## UI 组件

### TimelineInboxView（主界面）

```
┌─────────────────────────┐
│  纳税收件本        [设置]│
├─────────────────────────┤
│  今天                    │
│  ┌─────────────────────┐│
│  │ 💬 "海底捞吃了300"   ││ ← 用户原始输入（可折叠）
│  └─────────────────────┘│
│  ┌─────────────────────┐│
│  │ 🧾 餐饮消费  ¥300    ││ ← 税务记录卡片
│  │    税额 ¥16.98 (6%)  ││
│  │    海底捞 · 14:32    ││
│  └─────────────────────┘│
│                         │
│  昨天                    │
│  ┌─────────────────────┐│
│  │ ❓ 需要确认          ││ ← 追问卡片
│  │ "买了些东西花了100"  ││
│  │ 请问是什么类型？     ││
│  │ [餐饮] [购物] [其他] ││
│  └─────────────────────┘│
│                         │
│  [语音] [输入框...] [📷] ││ ← 底部固定输入栏
└─────────────────────────┘
```

### 卡片类型

| 卡片 | 用途 | 状态 |
|------|------|------|
| `RecordCard` | 已处理的税务记录 | `confirmed`, `estimated` |
| `ClarificationCard` | 追问用户 | `needsClarification` |
| `ProcessingCard` | LLM 处理中 | `processing` |
| `ErrorCard` | 处理失败 | `failed` |
| `PendingUpgradeCard` | 本地规则推断，可升级 | `pendingUpgrade` |

### ChatInputBar（底部输入栏）

- 默认：文字输入框 + 发送按钮
- 长按麦克风：录音中动画，松开发送
- 图片图标：打开 `ImagePicker` 选择相册
- 录音质量差 + 有网络 → fallback 到 LLM 语音 API（Whisper 等）
- 录音质量差 + 无网络 → 提示"未检测到语音"

### 交互流程

1. 用户输入（文字/语音/图片） → 显示 `ProcessingCard`
2. LLM 返回 → 替换为 `RecordCard` 或 `ClarificationCard`
3. 用户点选项确认 → 更新为 `RecordCard`，状态 `confirmed`
4. 卡片按时间倒序，同一天有日期分组头

## 错误处理

### LLM API 失败
- 网络错误/超时 → `ErrorCard` + "重试"按钮
- 连续 3 次失败 → 降级到 `LocalRuleEngine`，标记 `pendingUpgrade`

### LLM 返回格式异常
- JSON 解析失败 → 降级到规则引擎，标记 `pendingUpgrade`
- 记录日志，后续优化 prompt

### 用户忽略追问
- 追问卡片保留，标记"待确认"
- 下次打开 app 时提示："您有 N 条待确认记录"
- 超过 7 天 → 自动标记 `estimated`（默认税率 13%），仍保留 `pendingUpgrade`

### 离线行为
- 输入栏提示："当前离线，使用本地规则推断（联网后可升级为智能分析）"
- 全部走 `LocalRuleEngine`，标记 `pendingUpgrade`
- 网络恢复后 `OfflineQueueProcessor` 批量用 LLM 重新处理

### 语音失败
- 权限被拒 → 引导系统设置
- 录音太短 → "未检测到语音，请重试"
- 质量差 + 无网络 → fallback 文字输入

## 延迟智能升级

- 本地规则处理的记录标记 `pendingUpgrade`
- 时间线显示角标："🔄 规则推断，可升级"
- 网络恢复后，后台自动用 LLM 重新处理
- 用户可手动点击记录 → "用智能重新分析"
- LLM 处理完 → 更新记录，显示"已升级为智能分析"

## LLM 配置

- 开发者内置 API Key（MVP 阶段）
- 支持 OpenAI / 通义千问（通过 `PolicyConfig` 远程切换）
- Key 轮换和限流由后端控制（后续 Phase 2 实现）

## 现有代码复用

| 现有组件 | 用途 | 改动 |
|---------|------|------|
| `VATCalculator` | 纯计算逻辑 | 保留，被 `MessageProcessor` 调用 |
| `DatabaseService` | 持久化 | 扩展表结构，增加迁移逻辑 |
| `LocalRuleEngine` | 规则推断兜底 | 保留，作为降级方案 |
| `TaxCalculationEngine` | 税额计算 | 保留 |
| `PolicyService` | 远程配置 | 保留，用于 LLM 配置 |
| `VATViewModel` | 状态管理 | 扩展，增加消息处理相关 state |
| `OCRParser` | 小票解析 | 保留，用于图片输入 |
| `InvoiceParser` | 发票二维码 | 保留，Phase 2 扩展 PDF 解析 |

## 测试策略

- `LLMService` — mock HTTP 响应，测试 JSON 解析和错误处理
- `MessageProcessor` — 测试 LLM → 规则引擎 → 追问的完整流水线
- `ChatInputBar` — widget 测试：文字输入、语音录制 UI、图片选择
- `TimelineInboxView` — widget 测试：卡片渲染、日期分组、追问交互
- 数据库迁移测试 — 旧数据正确迁移，新字段读写正常
