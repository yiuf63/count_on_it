import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/invoice_llm_parser.dart';

void main() {
  group('InvoiceLLMParser', () {
    test('parses invoice image via LLM', () {
      final parser = InvoiceLLMParser(apiKey: 'test-key');
      final jsonResponse = '''
      {
        "amount": 113.0,
        "tax": 13.0,
        "rate": 0.13,
        "merchant_name": "海底捞"
      }
      ''';
      final result = parser.parseLlmResponse(jsonResponse);
      expect(result?.amount, 113.0);
      expect(result?.tax, 13.0);
    });
  });
}
