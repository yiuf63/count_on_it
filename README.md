# Count On It

`Count On It` 是一个"个人纳税足迹"工具——帮助中国消费者看见自己隐形的税负。基于 Flutter，一份代码构建出 App（Android/iOS/桌面）和 Web 两个版本。

核心叙事框架是**纳税光荣 / 贡献可见**："原来我今年已经默默贡献了 ¥X 的税"——看见本身就是纳税人意识的开始。

## V1 功能

- **看见真税**：扫描发票二维码（App）或粘贴电子发票文本（Web），读取票面真实税额——唯一零估算的数据来源
- **工资透视**：输入税前工资，确定性计算完整税负光谱：
  - 第一层 · 确定的税：个人所得税（国家累进公式）
  - 第二层 · 强制缴纳：社保 + 公积金个人部分
  - 第三层 · 隐藏层：单位为你缴纳的社保与公积金（从未到过你手里）
- **纳税足迹**：汇总工资侧 + 发票侧的年度贡献
- **全国税收计数器**：财政部公布的年度国内增值税（2024 年口径 66,672 亿元）按时间比例推导的实时滚动数字 + 本机发票贡献层；来源口径在页面内披露
- **账单估算**：导入支付宝/微信账单 CSV（粘贴或选文件），按知识库税率推断税额区间——金额真实、税额标注"估算"，与发票真值严格分离展示
- **分享卡片**："我的纳税足迹"可转发卡片

## 信任铁律（架构层面，不是口号）

- **工资数据永不离开设备**：所有工资计算在本地完成，服务端零存储
- **发票只取税的事实**：本地解析，仅税额/金额/商户名可进入统计，发票原文不上传
- **无来源的数字不显示**：没有发票就没有税额数字；估算（V2 账单导入）必须标注依据

## Commands

```bash
flutter pub get
flutter run                        # 需要设备/模拟器
flutter run -d chrome              # Web 版
flutter build web                  # Web 产物在 build/web/
flutter test                       # 全部测试
flutter test test/foo_test.dart --name "13% rate"   # 单个测试
flutter analyze                    # lint + 类型检查
dart format --set-exit-if-changed .
flutter gen-l10n                   # 修改 arb 文件后
```

## Architecture

- 状态管理：`provider`，单一 `AppViewModel`（`lib/src/app_view_model.dart`）
- 导航：`BottomNavScaffold` 四页——看见真税（`InvoiceHomeView`）/ 工资透视（`SalaryXRayView`）/ 纳税足迹（`TaxFootprintView`）/ 设置
- 工资计算引擎：`lib/src/api/salary_tax_calculator.dart`（纯 Dart、确定性、无网络），内置城市费率画像
- 发票解析：`invoice_parser.dart`（二维码标准格式）、`invoice_pdf_parser.dart`（文本提取）
- 持久化：`DatabaseService`（sqflite 单例，schema v4）；工资画像存 `shared_preferences`（纯本地）
- Web 平台注意：`google_mlkit_text_recognition`、`mobile_scanner`、`speech_to_text` 仅原生可用；Web 端发票捕获走文本粘贴路径

## Legacy（保留但不在 V1 主路径）

仓库中保留着旧的两套流程及其测试，代码未删除：

- 时间线记账流：`TimelineInboxView`、`MessageProcessor`、`OfflineQueueProcessor`、澄清/待升级队列
- 旧 VAT 计算流：`VATViewModel`、`VATCalculatorView`（入口 `LegacyVATFlow`）
- 税额推断链：`TaxInferenceCoordinator`、`LocalRuleEngine`、`TaxKnowledgeBase`（V2 众包税率库的底座）

## Roadmap

- ~~V2：网页计数器（官方税收推导为主数字 + 用户发票真值贡献层）~~ 已实现（本地贡献层；全国性用户聚合需服务端，待 V3）
- ~~V2+：账单 CSV 导入估算（标注区间）~~ 已实现
- ~~V2+：众包实测税率库~~ 客户端版已实现（`MerchantRateLibrary`：≥10 张已标注发票聚合为"实测"税率，账单估算优先使用）；全国众包需服务端，待 V3
- V3：计数器服务端聚合（用户发票真值汇聚到公共计数器）、全国众包税率库

## LLM Configuration（V2 估算轨使用）

环境变量：`LLM_API_KEY`、`LLM_PROVIDER`、`LLM_MODEL`、`LLM_BASE_URL`、`LLM_TEMPERATURE`、`LLM_MAX_TOKENS`。未配置时应用完全可运行。默认值见 `lib/src/api/llm_config.dart`。
