import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'policy_model.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

class PolicyService {
  static final PolicyService _instance = PolicyService._internal();
  final Dio _dio = Dio();

  // 生产环境建议替换为您的 GitHub Pages 或 Gitee Pages URL
  final String _remoteUrl =
      'https://raw.githubusercontent.com/yiuf/count_on_it/main/policy-data/policy.json';

  PolicyConfig? _currentConfig;
  PolicyConfig? get currentConfig => _currentConfig;

  factory PolicyService() => _instance;

  PolicyService._internal();

  /// 初始化配置：按 缓存 -> 本地 Asset -> 远程更新 的逻辑加载
  Future<void> init() async {
    // 1. 尝试从本地缓存文件加载
    _currentConfig = await _loadFromCache();

    // 2. 如果没有缓存，从 Asset 加载兜底
    _currentConfig ??= await _loadFromAssets();

    // 3. 异步尝试从远程获取更新（非阻塞）
    _updateFromRemote();
  }

  Future<PolicyConfig?> _loadFromCache() async {
    // Web 端没有文件系统（path_provider 不可用），直接跳过缓存层。
    // 配置本身有资产兜底，跳过缓存不影响功能。
    if (kIsWeb) return null;
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/vats_policy.json');
      if (await file.exists()) {
        final content = await file.readAsString();
        return PolicyConfig.fromJson(jsonDecode(content));
      }
    } catch (e) {
      debugPrint('从缓存加载配置失败: $e');
    }
    return null;
  }

  Future<PolicyConfig> _loadFromAssets() async {
    // 注意：assets/data/default_policy.json 当前并不存在（pubspec 里也没声明），
    // 这条路径必然抛错并落到下面的硬编码兜底。保留它是为了将来真的要外置
    // 政策配置时无需改结构；正常启动日志里那条 404 是预期内的，不是故障。
    try {
      final content =
          await rootBundle.loadString('assets/data/default_policy.json');
      return PolicyConfig.fromJson(jsonDecode(content));
    } catch (e) {
      // 最终的硬编码兜底
      return PolicyConfig(
        version: 'default',
        rates: [
          VATRate(id: 'r13', value: 0.13, description: '标准货物', legalUri: ''),
          VATRate(id: 'r9', value: 0.09, description: '生活物资', legalUri: ''),
          VATRate(id: 'r6', value: 0.06, description: '服务业', legalUri: ''),
        ],
        articles: [],
        matchers: [],
      );
    }
  }

  Future<void> _updateFromRemote() async {
    try {
      final response = await _dio.get(_remoteUrl);
      if (response.statusCode == 200) {
        final newConfig = PolicyConfig.fromJson(response.data);

        // 简单版本对比
        if (_currentConfig == null ||
            newConfig.version != _currentConfig!.version) {
          _currentConfig = newConfig;
          await _saveToCache(jsonEncode(newConfig.toJson()));
          debugPrint('配置已从远程更新至版本: ${newConfig.version}');
        }
      }
    } catch (e) {
      debugPrint('远程更新配置失败: $e');
    }
  }

  Future<void> _saveToCache(String content) async {
    // Web 端无文件系统，跳过落盘
    if (kIsWeb) return;
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/vats_policy.json');
      await file.writeAsString(content);
    } catch (e) {
      debugPrint('保存配置到缓存失败: $e');
    }
  }
}
