import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/receipt_tax_estimator.dart';
import 'package:count_on_it/src/api/tax_knowledge_base.dart';

/// 真实知识库下的匹配回归测试。
///
/// 这些断言的意义：`receipt_tax_estimator` 本身只做"品名 → 税目 → 税率"的
/// 概率推断，真正决定准确度的是知识库能不能认出常见小票品名。
/// 一旦有人改动关键词，这里会立刻失败。
void main() {
  final kb = TaxKnowledgeBase();
  final estimator = ReceiptTaxEstimator(knowledgeBase: kb);

  /// 命中税目的合法税率集合（可能多个，如"一般食品"与"农产品"同时命中）。
  Set<double> ratesFor(String text) =>
      estimator.matchCategories(text).map((c) => c.vatRate).toSet();

  group('超市小票品名 → 税率', () {
    test('深加工食品走 13%', () {
      for (final name in ['原味薯片', '可乐', '饼干', '方便面', '糖果']) {
        expect(ratesFor(name), {0.13}, reason: '$name 应匹配 13% 一般货物');
      }
    });

    test('初级农产品走 9%', () {
      for (final name in ['大米', '面粉', '苹果', '白菜', '鸡蛋']) {
        expect(ratesFor(name), {0.09}, reason: '$name 应匹配 9% 农产品');
      }
    });

    test('巴氏杀菌乳/灭菌乳（纯牛奶）走 9%', () {
      for (final name in ['鲜牛奶', '纯牛奶', '巴氏杀菌乳', '灭菌乳']) {
        expect(ratesFor(name), {0.09}, reason: '$name 属于鲜奶，9%');
      }
    });

    test('酸奶/调制乳等奶制品走 13%，不能与纯牛奶混为一谈', () {
      for (final name in ['酸奶', '奶酪', '调制乳', '舒化奶', '零乳糖牛奶']) {
        expect(ratesFor(name), {0.13}, reason: '$name 是奶制品，13%');
      }
    });

    test('瓶装水是 13%，不是自来水的 9%', () {
      for (final name in ['农夫山泉', '矿泉水', '瓶装水']) {
        expect(ratesFor(name), {0.13}, reason: '$name 是包装饮用水，13%');
      }
    });
  });

  group('餐饮小票品名 → 税率', () {
    test('常见面食/小吃走 6%', () {
      for (final name in ['兰州拉面', '麻辣烫', '饺子', '火锅', '烧烤']) {
        expect(ratesFor(name), {0.06}, reason: '$name 属于餐饮服务，6%');
      }
    });

    test('饮品店走 6%', () {
      for (final name in ['拿铁咖啡', '奶茶']) {
        expect(ratesFor(name), {0.06}, reason: '$name 属于餐饮服务，6%');
      }
    });
  });

  group('知识库版本元数据', () {
    test('顶层版本号存在且非空', () {
      expect(TaxKnowledgeBase.schemaVersion, isNotEmpty);
      expect(TaxKnowledgeBase.version, TaxKnowledgeBase.schemaVersion);
    });

    test('每个税目都有生效日期与来源链接（可追溯）', () {
      for (final category in kb.getAll()) {
        expect(category.effectiveFrom, isNotNull,
            reason: '${category.name} 缺少 effectiveFrom');
        expect(category.sourceUrl, isNotNull,
            reason: '${category.name} 缺少 sourceUrl');
        expect(category.legalBasis, isNotEmpty,
            reason: '${category.name} 缺少 legalBasis');
      }
    });

    test('不存在已被证伪的旧错误：出租车 6% / 自来水 13%', () {
      final taxi = kb.getAll().firstWhere((c) => c.id == 'service_taxi');
      expect(taxi.vatRate, 0.09, reason: '交通运输服务是 9%，不是 6%');

      final water = kb.getAll().firstWhere(
            (c) => c.id == 'service_utility_water',
          );
      expect(water.vatRate, 0.09, reason: '自来水适用 9%，不是 13%');

      final power = kb.getAll().firstWhere(
            (c) => c.id == 'service_utility_power',
          );
      expect(power.vatRate, 0.13, reason: '电力适用 13%');
    });
  });
}
