# Implementation Plan: 核心增值税计算引擎及基础价税分离界面

## Phase 1: 核心计算逻辑实现 [checkpoint: 13c8714]
- [x] Task: 实现 VAT 计算引擎逻辑 3e13462
    - [x] 编写核心计算函数单元测试（覆盖不同税率及极端金额）
    - [x] 实现基础计算模型，处理财务精度 ac0a0d4
- [x] Task: Conductor - User Manual Verification 'Phase 1' (Protocol in workflow.md)

## Phase 2: 基础 UI 搭建 [checkpoint: fb612b8]
- [x] Task: 设计并实现输入与税率选择界面 9117aa2
    - [x] 编写 Widget 测试验证税率切换逻辑
    - [x] 实现符合现代简约风格的输入控件
- [x] Task: 实现结果展示组件（含占比显示） 235edd3
    - [x] 编写 Widget 测试验证结果显示准确性
- [x] Task: Conductor - User Manual Verification 'Phase 2' (Protocol in workflow.md)

## Phase 3: 深度溯源与逻辑展示 [checkpoint: ee1f769]
- [x] Task: 实现计算逻辑详情页 d537630
    - [x] 提供公式说明的弹出层或二级页面
- [x] Task: Conductor - User Manual Verification 'Phase 3' (Protocol in workflow.md)
