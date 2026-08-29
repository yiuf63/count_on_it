# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Count On It 是一个"个人纳税足迹"工具（Flutter，App + Web 双构建），帮用户看见隐形税负。叙事框架为"纳税光荣/贡献可见"。`AGENTS.md` 的旧架构描述已过时（描述的是记账时代），以本文件为准。

## Commands

```bash
flutter pub get
flutter run                        # App（需设备/模拟器）
flutter run -d chrome              # Web 版
flutter build web                  # Web 产物 build/web/
flutter test                       # 全部测试
flutter test test/foo_test.dart --name "regex"   # 单个测试
flutter analyze                    # lint + 类型检查
dart format --set-exit-if-changed .
flutter gen-l10n                   # 修改 lib/src/localization/*.arb 后
```

提交前必须全绿：`flutter analyze` + `dart format --set-exit-if-changed .` + `flutter test`。

## Architecture

### V1 主路径

- 单一 `AppViewModel`（`lib/src/app_view_model.dart`）经 `provider` 提供给 `BottomNavScaffold`，四个 tab：
  - **看见真税** `InvoiceHomeView`：App 端 `mobile_scanner` 扫二维码 → `InvoiceParser`；Web 端粘贴发票文本 → `InvoicePdfParser.parseText`。税额为票面真值，落库 `TaxRecord`。
  - **工资透视** `SalaryXRayView`：`SalaryTaxCalculator`（`api/salary_tax_calculator.dart`，纯 Dart 确定性计算）输出三层税负光谱；画像存 `shared_preferences`（纯本地）。
  - **纳税足迹** `TaxFootprintView`：工资侧 + 发票侧汇总。
  - **设置**：深色模式、导出、隐私说明。
- 分享卡片：`widgets/share_card.dart`（RepaintBoundary 截图 + 剪贴板文案）。
- 计数器：`api/tax_counter_data.dart`（官方年度增值税按时间推导，**改数字必须核实官方来源并同步 tax_counter_data_test.dart**）+ `widgets/tax_counter_view.dart`；入口在纳税足迹页。
- 商户标注：扫码落库后 `annotateInvoiceMerchant` 补录商户/品类（二维码无商户信息）；`DatabaseService.updateRecord` 同步商户偏好。
- 账单估算轨：`api/bill_importer.dart`（支付宝/微信 CSV 解析）+ `api/bill_tax_estimator.dart`（知识库品类→税率，区间呈现；实测商户税率优先）。**估算结果只存内存 `billSummary`，永不写入 TaxRecord 真值表**；`BillImportView` 为入口（看见真税页内）。
- 商户实测税率库：`api/merchant_rate_library.dart` 聚合已标注发票为"商户→有效税率"档案，≥10 张标"实测"（`measuredThreshold`），账单估算优先使用；看见真税页展示档案。

### 信任铁律（修改代码时不得违反）

1. **工资数据纯本地**：`SalaryTaxCalculator` 不发网络请求，`shared_preferences` 之外不落地任何工资数据。
2. **发票只取税的事实**：`addInvoiceFromQR/addInvoiceFromText` 只在本地解析；若未来加上传，只能传税额/金额/商户名 + 哈希去重键，发票原文与购方信息永不上传。
3. **无来源的数字不显示**：税额必须来自票面；估算（V2 账单导入）必须标注依据和区间。

### 平台注意

- `google_mlkit_text_recognition`、`mobile_scanner`、`speech_to_text` 仅原生可用。Web 路径（`kIsWeb` 分流）走文本粘贴，不要给 Web 加原生插件调用。
- `NetworkChecker`/`LLMConfig` 已用 `universal_io` + `kIsWeb` 守卫，保持这个模式。

### Legacy（保留，勿删）

- 旧记账流：`TimelineInboxView`、`MessageProcessor`、澄清/待升级队列、账户管理——仍被测试引用。
- 旧 VAT 流：`VATViewModel`、`VATCalculatorView`、入口 `LegacyVATFlow`。
- 推断链：`TaxInferenceCoordinator`、`LocalRuleEngine`、`TaxKnowledgeBase`、`TaxCalculationEngine`（V2 众包税率库底座）。

### Persistence

`DatabaseService`（`api/database_service.dart`）：按库名单例缓存，schema v4，改 schema 须 bump version + 扩 `onUpgrade`；`hide Transaction`（models.dart 有自己的）。**测试**必须：

```dart
setUpAll(() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  DatabaseService.useTestDatabase('xxx_test.db');
});
```

`SharedPreferences.setMockInitialValues({})` 用于工资画像相关测试。

## Conventions

- Effective Dart / `flutter_lints`；代码双语，中文注释与 UI 文案正常。
- `lib/src/` 内用相对导入；分组 dart: → package: → 相对。
- 工资计算相关：费率为公开口径近似值，改数字须同步更新 `salary_tax_calculator_test.dart` 的期望值并注明口径年份。
