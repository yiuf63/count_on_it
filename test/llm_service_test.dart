import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/llm_service.dart';

void main() {
  group('LLMService', () {
    test('builds correct chat prompt for expense', () {
      final service = LLMService(apiKey: 'test-key');
      final prompt = service.buildParsePrompt(
        userInput: '今天海底捞吃了300块',
        accounts: [],
        recentHistory: [],
      );
      expect(prompt, contains('海底捞'));
      expect(prompt, contains('300'));
    });

    test('builds correct chat prompt for income', () {
      final service = LLMService(apiKey: 'test-key');
      final prompt = service.buildParsePrompt(
        userInput: '发工资两万',
        accounts: [],
        recentHistory: [],
      );
      expect(prompt, contains('工资'));
    });

    test('parses valid LLM JSON response', () {
      final service = LLMService(apiKey: 'test-key');
      final response = service.parseResponse('''
{
  "transaction_type": "expense",
  "amount": 300,
  "category": "餐饮",
  "merchant_name": "海底捞",
  "needs_clarification": false,
  "questions": [],
  "options": [],
  "confidence": 0.9
}
''');
      expect(response.amount, 300);
      expect(response.category, '餐饮');
      expect(response.needsClarification, false);
    });

    test('handles markdown-wrapped JSON', () {
      final service = LLMService(apiKey: 'test-key');
      final response = service.parseResponse('''
```json
{
  "transaction_type": "income",
  "amount": 20000,
  "category": "工资",
  "needs_clarification": true,
  "questions": ["税前还是税后？"],
  "options": [["税前", "税后"]],
  "confidence": 0.7
}
```
''');
      expect(response.amount, 20000);
      expect(response.needsClarification, true);
      expect(response.questions.first, '税前还是税后？');
    });

    test('throws on invalid JSON', () {
      final service = LLMService(apiKey: 'test-key');
      expect(
        () => service.parseResponse('not json'),
        throwsException,
      );
    });
  });
}
