# Implementation Plan: 发票/小票 OCR 识别

## Phase 1: 技术栈扩展与环境准备 [checkpoint: f987bc9]
- [x] Task: 更新 `tech-stack.md` 并集成 OCR 相关依赖 2f9bb21
    - [x] 添加 `google_mlkit_text_recognition` 和 `camera` 到 `pubspec.yaml`
    - [x] 配置 iOS (Info.plist) 和 Android (AndroidManifest.xml) 的权限
- [x] Task: Conductor - User Manual Verification 'Phase 1' (Protocol in workflow.md)

## Phase 2: 相机与文本识别逻辑实现 [checkpoint: 4a09f17]
- [x] Task: 实现相机取景器 Widget db853f9
    - [x] 编写基础相机预览界面
- [x] Task: 实现 OCR 文本解析器逻辑 1bf89ea
    - [x] 编写针对“合计/金额”等关键字的匹配算法
    - [x] 编写测试用例验证不同格式小票的解析准确性
- [x] Task: Conductor - User Manual Verification 'Phase 2' (Protocol in workflow.md)

## Phase 3: UI 联通与结果反馈 [checkpoint: 8022729]
- [x] Task: 实现扫描结果确认浮层 f18f4f9
    - [x] 展示识别出的金额，并提供“重新扫描”和“确认”按钮
- [x] Task: 与首页计算器模型联通 169144e
    - [x] 确认后自动将数值同步到 `VATViewModel`
- [x] Task: Conductor - User Manual Verification 'Phase 3' (Protocol in workflow.md)
