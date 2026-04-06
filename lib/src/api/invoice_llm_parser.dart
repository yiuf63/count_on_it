import 'dart:convert';
import 'package:dio/dio.dart';
import 'invoice_pdf_parser.dart';

class InvoiceLLMParser {
  final Dio _httpClient;

  InvoiceLLMParser({
    required String apiKey,
    String? baseUrl,
    String model = 'qwen-vl-plus',
  }) : _httpClient = Dio(BaseOptions(
          baseUrl: baseUrl ?? 'https://dashscope.aliyuncs.com/api/v1',
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 60),
        ));

  Future<InvoiceParseResult?> parseImage(String imageBase64) async {
    final prompt = '''
请从这张发票图片中提取以下信息，返回 JSON：
- amount: 金额（数字）
- tax: 税额（数字）
- rate: 税率（数字，如 0.13）
- merchant_name: 销售方名称（字符串）

只返回 JSON，不要其他内容。
''';

    try {
      final response = await _httpClient.post(
        '/services/aigc/multimodal-generation/generation',
        data: {
          'model': 'qwen-vl-plus',
          'input': {
            'messages': [
              {
                'role': 'user',
                'content': [
                  {'image': 'data:image/jpeg;base64,$imageBase64'},
                  {'text': prompt},
                ]
              }
            ]
          },
          'parameters': {
            'temperature': 0.1,
            'max_tokens': 500,
          }
        },
      );

      final content =
          response.data['output']['choices'][0]['message']['content'];
      return parseLlmResponse(content);
    } catch (e) {
      return null;
    }
  }

  InvoiceParseResult? parseLlmResponse(String jsonString) {
    try {
      String clean = jsonString.trim();
      if (clean.startsWith('```json')) clean = clean.substring(7);
      if (clean.startsWith('```')) clean = clean.substring(3);
      if (clean.endsWith('```')) clean = clean.substring(0, clean.length - 3);
      clean = clean.trim();

      final data = jsonDecode(clean) as Map<String, dynamic>;
      return InvoiceParseResult(
        amount: (data['amount'] as num).toDouble(),
        tax: (data['tax'] as num).toDouble(),
        rate: data['rate'] != null ? (data['rate'] as num).toDouble() : null,
        merchantName: data['merchant_name'] as String?,
        rawText: jsonString,
      );
    } catch (e) {
      return null;
    }
  }
}
