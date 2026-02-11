# Implementation Plan: 纳税足迹与 UI 深度润色

## Phase 1: 数据持久化层实现 [checkpoint: 15f4354]
- [x] Task: 更新 `tech-stack.md` 并集成持久化与图表库 b3d655f
    - [x] 添加 `sqflite` 和 `path` 到 `pubspec.yaml`
    - [x] 添加 `fl_chart` 到 `pubspec.yaml`
- [x] Task: 实现本地数据库服务类 6c1ac97
    - [x] 编写数据库初始化、增删改查逻辑
    - [x] 编写单元测试验证数据存储准确性
- [x] Task: Conductor - User Manual Verification 'Phase 1' (Protocol in workflow.md)

## Phase 2: 纳税看板与统计功能 [checkpoint: 15a1caa]
- [x] Task: 扩展 `VATViewModel` 支持历史记录 15a1caa
    - [x] 自动保存每次成功的计算结果
- [x] Task: 实现“纳税足迹”历史记录页面 15a1caa
    - [x] 展示历史计算列表
    - [x] 集成 `fl_chart` 展示月度纳税汇总
- [x] Task: Conductor - User Manual Verification 'Phase 2' (Protocol in workflow.md)

## Phase 3: 视觉润色与动效优化 [checkpoint: 1dd549f]
- [x] Task: 首页结果卡片视觉升级 1dd549f
    - [x] 加入动态占比环形图
- [x] Task: 引入 Hero 动画与页面转场 1dd549f
    - [x] 优化计算器到详情页的展开动效
- [x] Task: Conductor - User Manual Verification 'Phase 3' (Protocol in workflow.md)
