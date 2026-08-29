import 'package:universal_io/io.dart';

/// LLM 配置管理
class LLMConfig {
  final String provider; // openai | anthropic | custom
  final String model; // 模型名称
  final String apiKey; // API 密钥
  final String baseUrl; // API 基础 URL
  final double temperature; // 温度参数
  final int maxTokens; // 最大 Token 数
  final Duration timeout; // 超时时间

  LLMConfig({
    this.provider = 'openai',
    this.model = 'gpt-4o-mini',
    required this.apiKey,
    this.baseUrl = 'https://api.openai.com/v1',
    this.temperature = 0.1,
    this.maxTokens = 2000,
    this.timeout = const Duration(seconds: 30),
  });

  /// 从环境变量加载配置
  static LLMConfig? fromEnv() {
    final apiKey = Platform.environment['LLM_API_KEY'];
    if (apiKey == null || apiKey.isEmpty) {
      return null;
    }

    return LLMConfig(
      apiKey: apiKey,
      provider: Platform.environment['LLM_PROVIDER'] ?? 'openai',
      model: Platform.environment['LLM_MODEL'] ?? 'gpt-4o-mini',
      baseUrl:
          Platform.environment['LLM_BASE_URL'] ?? 'https://api.openai.com/v1',
      temperature:
          double.tryParse(Platform.environment['LLM_TEMPERATURE'] ?? '0.1') ??
              0.1,
      maxTokens:
          int.tryParse(Platform.environment['LLM_MAX_TOKENS'] ?? '2000') ??
              2000,
    );
  }
}

/// 成本控制器
class CostController {
  /// 每日最大请求次数
  final int maxRequestsPerDay;

  /// 每次请求最大 Token 数
  final int maxTokensPerRequest;

  /// 当前已使用请求次数
  int _currentRequests = 0;

  /// 今日日期
  DateTime? _today;

  CostController({
    this.maxRequestsPerDay = 100,
    this.maxTokensPerRequest = 2000,
  });

  /// 检查是否可以发起请求
  bool canMakeRequest({int tokenCount = 0}) {
    _resetIfNewDay();

    if (_currentRequests >= maxRequestsPerDay) {
      return false;
    }

    if (tokenCount > 0 && tokenCount > maxTokensPerRequest) {
      return false;
    }

    return true;
  }

  /// 记录请求
  void recordRequest({int tokenCount = 0}) {
    _resetIfNewDay();
    _currentRequests++;
  }

  /// 获取今日剩余请求次数
  int getRemainingRequests() {
    _resetIfNewDay();
    return maxRequestsPerDay - _currentRequests;
  }

  /// 重置计数器（如果是新的一天）
  void _resetIfNewDay() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (_today != today) {
      _today = today;
      _currentRequests = 0;
    }
  }

  /// 获取今日已使用请求次数
  int getUsedRequests() {
    _resetIfNewDay();
    return _currentRequests;
  }
}
