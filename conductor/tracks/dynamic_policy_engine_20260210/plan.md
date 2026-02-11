# Implementation Plan: 动态政策引擎与远程配置系统

## Phase 1: 基础设施与数据模型 [checkpoint: 36e18fd]
- [x] Task: 更新 `tech-stack.md` 并集成网络与 MD 渲染库 4b976c0
    - [x] 添加 `dio`, `path_provider`, `flutter_markdown` 到 `pubspec.yaml`
- [x] Task: 定义 `PolicyModel` 结构 36e18fd
    - [x] 编写 JSON 序列化逻辑，支持税率列表、公告链接、文章目录
- [x] Task: Conductor - User Manual Verification 'Phase 1' (Protocol in workflow.md)

## Phase 2: 远程加载与缓存逻辑 [checkpoint: d8fb717]
- [x] Task: 实现 `PolicyService` ecaca01
    - [x] 支持本地 Asset 加载与远程 URL 获取
    - [x] 实现简单的版本校验与本地文件缓存机制
- [x] Task: 单元测试验证加载流程
    - [x] 验证在无网络情况下正确回退到本地配置
- [x] Task: Conductor - User Manual Verification 'Phase 2' (Protocol in workflow.md)

## Phase 3: 动态 UI 绑定与科普中心 [checkpoint: 3288ec6]
- [x] Task: 重构 `VATCalculatorView` 的税率选择器 3288ec6
    - [x] 将写死的 13%/9%/6% 改为根据 `PolicyService` 动态生成
- [x] Task: 实现“科普中心”页面 3288ec6
    - [x] 展示 Markdown 文章列表，并支持点击后渲染详情
- [x] Task: Conductor - User Manual Verification 'Phase 3' (Protocol in workflow.md)
