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
          VATRate(
              id: 'r1', value: 0.06, description: 'Service', legalUri: 'uri')
        ],
        articles: [EduArticle(id: 'a1', title: 'Title', contentUri: 'uri')],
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

    test('TaxCategory 版本元数据可选且 toJson/fromJson 对称', () {
      final category = TaxCategory(
        id: 'service_utility_water',
        name: '自来水',
        parent: 'service_utility',
        keywords: ['水费', '自来水'],
        examples: ['水费'],
        vatRate: 0.09,
        legalBasis: '财政部 税务总局 海关总署公告 2019 年第 39 号',
        effectiveFrom: DateTime(2019, 4, 1),
        sourceUrl: 'https://www.gov.cn/zhengce/zhengceku/2019-10/17/'
            'content_5441139.htm',
        supersededBy: '2026-01-01 起由《中华人民共和国增值税法》第十条承接',
      );

      final json = category.toJson();
      expect(json['effective_from'], DateTime(2019, 4, 1).toIso8601String());
      expect(json['source_url'], contains('content_5441139'));
      expect(json['superseded_by'], contains('增值税法'));

      final restored = TaxCategory.fromJson(json);
      expect(restored.effectiveFrom, DateTime(2019, 4, 1));
      expect(restored.sourceUrl, category.sourceUrl);
      expect(restored.supersededBy, category.supersededBy);
      expect(restored.vatRate, 0.09);
      expect(restored.parent, 'service_utility');
    });

    test('TaxCategory 版本元数据缺省为 null（不破坏旧构造与旧 JSON）', () {
      final category = TaxCategory(
        id: 'legacy',
        name: '旧类目',
        keywords: ['旧'],
        examples: ['旧'],
        vatRate: 0.13,
        legalBasis: '财税 [2019]39 号',
      );
      expect(category.effectiveFrom, isNull);
      expect(category.sourceUrl, isNull);
      expect(category.supersededBy, isNull);

      // 旧版 JSON（不含新字段）仍能反序列化
      final restored = TaxCategory.fromJson({
        'id': 'legacy',
        'name': '旧类目',
        'keywords': ['旧'],
        'examples': ['旧'],
        'vat_rate': 0.13,
        'legal_basis': '财税 [2019]39 号',
      });
      expect(restored.effectiveFrom, isNull);
      expect(restored.sourceUrl, isNull);
      expect(restored.supersededBy, isNull);

      // 新字段不写入 JSON 时不产生多余的 null 键
      expect(category.toJson().containsKey('effective_from'), isFalse);
      expect(category.toJson().containsKey('source_url'), isFalse);
      expect(category.toJson().containsKey('superseded_by'), isFalse);
    });

    test('TaxCategory.fromJson 容忍非法日期字符串', () {
      final restored = TaxCategory.fromJson({
        'id': 'bad',
        'name': '坏日期',
        'keywords': <String>[],
        'examples': <String>[],
        'vat_rate': 0.13,
        'legal_basis': 'x',
        'effective_from': 'not-a-date',
      });
      expect(restored.effectiveFrom, isNull);
    });
  });
}
