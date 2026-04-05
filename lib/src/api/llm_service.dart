import 'dart:convert';
import 'package:dio/dio.dart';
import 'models.dart';
import 'llm_config.dart';

class LLMService {
  final Dio _httpClient;
  final LLMConfig _config;

  LLMService({
    required String apiKey,
    String baseUrl = 'https://api.openai.com/v1',
    String model = 'gpt-4o-mini',
  })  : _config = LLMConfig(apiKey: apiKey, baseUrl: baseUrl, model: model),
        _httpClient = Dio(BaseOptions(
          baseUrl: baseUrl,
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ));

  String buildParsePrompt({
    required String userInput,
    required List<Account> accounts,
    required List<Transaction> recentHistory,
  }) {
    final parts = <String>[];

    parts.add('''
你是一个智能记账助手。请分析用户的输入，将其解析为一条记账记录。

## 输出要求
输出 JSON 格式，包含以下字段：
- transaction_type: "expense"（支出）/ "income"（收入）/ "transfer"（转账）
- amount: 金额（数字）
- category: 消费/收入类别（如"餐饮"、"工资"、"转账"）
- merchant_name: 商户名称（如有）
- from_account_id: 转出账户ID（支出/转账时，如果用户指定了账户）
- to_account_id: 转入账户ID（收入/转账时，如果用户指定了账户）
- tax_rate: 推断的增值税率（仅支出，如 0.06 表示 6%）
- tax_reasoning: 推断理由（仅支出）
- needs_clarification: 是否需要追问用户（布尔值）
- questions: 追问问题列表（如 ["这是税前还是税后？"]）
- options: 每个问题的选项列表（如 [["税前", "税后"]]）
- confidence: 置信度 0-1

## 默认规则
- "发工资/收入/赚了" → 默认税后收入，不确定时 needs_clarification=true 问"税前还是税后"
- "买/花/消费/付了" → 默认含税价，直接拆分税额
- "转账/转给" → 识别为转账
- 不确定时标记 needs_clarification=true，不要瞎猜
''');

    if (accounts.isNotEmpty) {
      parts.add('\n## 可用账户');
      for (final a in accounts) {
        parts.add('- ${a.name} (${a.type.name}, ID: ${a.id})');
      }
    }

    parts.add('\n## 用户输入');
    parts.add(userInput);

    parts.add('\n请输出纯 JSON，不要包含 Markdown 格式。');

    return parts.join('\n');
  }

  LLMResponse parseResponse(String text) {
    try {
      String cleanJson = text.trim();
      if (cleanJson.startsWith('```json')) {
        cleanJson = cleanJson.substring(7);
      }
      if (cleanJson.startsWith('```')) {
        cleanJson = cleanJson.substring(3);
      }
      if (cleanJson.endsWith('```')) {
        cleanJson = cleanJson.substring(0, cleanJson.length - 3);
      }
      cleanJson = cleanJson.trim();

      final data = jsonDecode(cleanJson) as Map<String, dynamic>;
      return LLMResponse.fromJson(data);
    } catch (e) {
      throw Exception('解析 LLM 响应失败：$e\n原始内容：$text');
    }
  }

  Future<LLMResponse> parseUserInput({
    required String userInput,
    List<Account> accounts = const [],
    List<Transaction> recentHistory = const [],
  }) async {
    final prompt = buildParsePrompt(
      userInput: userInput,
      accounts: accounts,
      recentHistory: recentHistory,
    );

    final response = await _httpClient.post(
      '/chat/completions',
      data: {
        'model': _config.model,
        'messages': [
          {
            'role': 'system',
            'content': '你是一个中国智能记账助手。请严格输出 JSON 格式。',
          },
          {'role': 'user', 'content': prompt},
        ],
        'response_format': {'type': 'json_object'},
        'temperature': _config.temperature,
        'max_tokens': _config.maxTokens,
      },
    );

    final content = response.data['choices'][0]['message']['content'] as String;
    return parseResponse(content);
  }

  Future<LLMResponse> handleClarificationResponse({
    required String originalInput,
    required String userReply,
    required List<String> previousQuestions,
  }) async {
    final prompt = '''
用户之前被追问以下问题：
${previousQuestions.map((q) => '- $q').join('\n')}

用户回复：$userReply
原始输入：$originalInput

请根据用户的回复更新记账信息，输出 JSON 格式（同 parse 接口）。
''';

    final response = await _httpClient.post(
      '/chat/completions',
      data: {
        'model': _config.model,
        'messages': [
          {
            'role': 'system',
            'content': '你是一个中国智能记账助手。请严格输出 JSON 格式。',
          },
          {'role': 'user', 'content': prompt},
        ],
        'response_format': {'type': 'json_object'},
        'temperature': _config.temperature,
        'max_tokens': _config.maxTokens,
      },
    );

    final content = response.data['choices'][0]['message']['content'] as String;
    return parseResponse(content);
  }
}
