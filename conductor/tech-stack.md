# 技术栈：Count On It

## 核心框架
- **编程语言**: [Dart](https://dart.dev/) (SDK ^3.6.0)
- **UI 框架**: [Flutter](https://flutter.dev/) - 选型理由：跨平台性能优异，支持 Android, iOS, Web 以及桌面端。

## 开发库与依赖
- **状态管理**: `provider` - 选型理由：官方推荐的简单状态管理方案，符合项目目前的快速开发需求。
- **OCR 识别**: `google_mlkit_text_recognition` - 选型理由：提供高效的设备端文本识别能力。
- **相机控制**: `camera` - 选型理由：Flutter 官方提供的相机插件，支持深度自定义取景器。
- **数据持久化**: `sqflite` & `path` - 选型理由：标准的本地 SQLite 存储方案，适合结构化历史记录。
- **图表展示**: `fl_chart` - 选型理由：高度可定制，支持响应式数据看板。
- **网络请求**: `dio` - 选型理由：功能强大的网络库，支持拦截器和请求取消。
- **本地存储**: `path_provider` - 选型理由：跨平台获取文件系统路径。
- **内容渲染**: `flutter_markdown_plus` - 选型理由：支持丰富语法的 Markdown 渲染组件，用于图文科普。
- **UI 组件库**:
    - `fluent_ui`: 提供 Windows 风格的交互体验。
    - `flutter_platform_widgets`: 确保在 iOS 和 Android 上呈现原生外观。
- **系统适配**:
    - `dual_screen`: 适配双屏/折叠屏设备。
    - `window_size`: 桌面端窗口尺寸控制。
- **跨平台支持**:
    - `universal_io`: 抹平不同平台间 `dart:io` 的差异。
    - `flutter_localizations`: 支持多语言环境。

## 基础设施
- **包管理**: Pub (Dart/Flutter 官方包管理器)
- **代码规范**: `flutter_lints` (推荐的 Flutter 代码质量规则)
- **版本控制**: Git
