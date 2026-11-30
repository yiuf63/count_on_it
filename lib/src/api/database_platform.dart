import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

/// 平台数据库工厂初始化。
///
/// ## 为什么必须有这一层
///
/// `sqflite` 的原生实现（Android/iOS/macOS）会自己注册 factory，
/// 但 **Web 端没有原生插件**：直接用 `openDatabase()` 会抛
/// `Bad state: databaseFactory not initialized`，整个应用在首帧就崩，
/// 表现为白屏。2026-11-30 上线时就踩了这个坑。
///
/// Web 端需要 `sqflite_common_ffi_web`：它把 sqlite3 的 wasm 版跑在浏览器里，
/// 数据存 IndexedDB。所需产物放在 `web/`：
/// - `sqlite3.wasm`：sqlite3 的 WebAssembly 二进制
///
/// 本实现刻意**不使用 shared worker**，见 [ensureInitialized] 里的说明。
///
/// ## 为什么不在这里做降级
///
/// 如果 Web 端数据库起不来，**不应该静默降级成内存数据库**：
/// 用户记的账会看起来保存成功、刷新后全没，比直接报错严重得多。
/// 所以初始化失败就让错误冒出来，由 UI 明确告知「网页版无法保存数据」。
class DatabasePlatform {
  const DatabasePlatform._();

  static bool _initialized = false;
  static Object? _initError;

  /// 初始化是否成功。
  static bool get isReady => _initialized;

  /// 初始化失败的原因（null 表示成功或尚未初始化）。
  static Object? get initError => _initError;

  /// 在 Web 端安装 ffi web factory；其它平台是空操作。
  ///
  /// 必须在任何数据库访问之前调用（`main()` 里最先做）。
  static Future<void> ensureInitialized() async {
    if (!kIsWeb) {
      // 原生平台由 sqflite 插件自行注册 factory，无需处理
      _initialized = true;
      return;
    }
    if (_initialized) return;

    try {
      // 用「不用 shared worker」的实现。
      //
      // 默认的 databaseFactoryFfiWeb 依赖 SharedWorker 承载 sqlite3：
      // 在 GitHub Pages 这类环境下，浏览器请求 sqflite_sw.js 后会一直
      // 挂着不完成（2026-11-30 线上实测：该请求 30 秒后仍未 finished），
      // 连带 openDatabase 永不返回，记账主页永远转圈。
      //
      // NoWebWorker 版在主线程直接跑 wasm，代价是长查询会阻塞 UI，
      // 但本项目的查询都是单表小数据量，换来的是可靠启动。
      databaseFactory = databaseFactoryFfiWebNoWebWorker;
      _initialized = true;
      _initError = null;
    } catch (e, st) {
      _initError = e;
      _initialized = false;
      debugPrint('Web 端数据库初始化失败: $e\n$st');
    }
  }

  /// Web 端的数据库路径。
  ///
  /// Web 端返回纯文件名（ffi 实现按名字存进 IndexedDB）；
  /// 原生端返回 `getDatabasesPath()` 拼出的完整路径（依赖 path_provider）。
  static Future<String> databasePath(String name) async {
    if (kIsWeb) return name;
    return join(await getDatabasesPath(), name);
  }
}
