# Plan: 实现智能税率决策引擎与商户缓存系统

## 第一阶段：模型与数据层准备
- [ ] 修改 `lib/src/api/policy_model.dart`：添加 `TaxMatcher` 及其子类。
- [ ] 修改 `lib/src/api/database_service.dart`：
    - 增加 `merchant_preferences` 表。
    - 提供根据商户名/税号查询和更新偏好的方法。
- [ ] 修改 `lib/src/api/policy_service.dart`：支持解析新的 JSON 字段。

## 第二阶段：核心引擎开发
- [ ] 创建 `lib/src/api/inference_engine.dart`：
    - 实现 `VatInferenceEngine` 类。
    - 编写匹配逻辑：缓存检查 -> 关键字匹配 -> 默认。
- [ ] 编写单元测试验证推断逻辑。

## 第三阶段：UI 集成与润色
- [ ] 修改 `lib/src/widgets/ocr_result_dialog.dart`：
    - 集成 `VatInferenceEngine`。
    - 在税率选择器旁显示“智能预测”或“基于历史”的标签。
- [ ] 修改 `lib/src/vat_view_model.dart`：在保存记录时同步更新商户偏好。

## 第四阶段：验证与归档
- [ ] 准备初始化远端 `policy.json`。
- [ ] 运行静态分析和项目构建。
- [ ] 更新文档并归档。
