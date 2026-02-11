import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/policy_model.dart';

void main() {
  group('PolicyModel Tests', () {
    test('JSON deserialization works correctly', () {
      final json = {
        'version': '20260210',
        'rates': [
          {
            'id': 'standard',
            'value': 0.13,
            'description': '标准货物',
            'legal_uri': 'http://sta.gov.cn/39'
          },
          {
            'id': 'essential',
            'value': 0.09,
            'description': '生活物资',
            'legal_uri': 'http://sta.gov.cn/39'
          }
        ],
        'articles': [
          {
            'id': 'intro',
            'title': '什么是增值税？',
            'content_uri': 'http://cdn.com/intro.md'
          }
        ]
      };

      final config = PolicyConfig.fromJson(json);

      expect(config.version, '20260210');
      expect(config.rates.length, 2);
      expect(config.rates[0].value, 0.13);
      expect(config.rates[1].description, '生活物资');
      expect(config.articles.length, 1);
      expect(config.articles[0].title, '什么是增值税？');
    });

    test('JSON serialization works correctly', () {
      final config = PolicyConfig(
        version: '1.0',
        rates: [
          VATRate(id: 'r1', value: 0.06, description: 'Service', legalUri: 'uri')
        ],
        articles: [
          EduArticle(id: 'a1', title: 'Title', contentUri: 'uri')
        ],
        matchers: [
          TaxMatcher(keywords: ['test'], targetRateId: 'r1')
        ],
      );

      final json = config.toJson();

      expect(json['version'], '1.0');
      expect(json['rates'][0]['value'], 0.06);
      expect(json['articles'][0]['title'], 'Title');
      expect(json['matchers'][0]['keywords'][0], 'test');
    });
  });
}
