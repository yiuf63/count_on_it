import 'indirect_tax_models.dart';
import 'database_service.dart';
import 'tax_knowledge_base.dart';
import 'tax_calculation_engine.dart';
import 'llm_classification_result.dart';

/// 简单场景的快速推断引擎（不调用 LLM）
class LocalRuleEngine {
  final TaxKnowledgeBase _knowledgeBase;
  final DatabaseService _db;
  final TaxCalculationEngine _calcEngine;

  LocalRuleEngine({
    TaxKnowledgeBase? knowledgeBase,
    DatabaseService? db,
    TaxCalculationEngine? calcEngine,
  })  : _knowledgeBase = knowledgeBase ?? TaxKnowledgeBase.current,
        _db = db ?? DatabaseService(),
        _calcEngine =
            calcEngine ?? TaxCalculationEngine(knowledgeBase: knowledgeBase);

  /// 主推断方法
  Future<IndirectTaxResult> infer(ConsumptionInput input) async {
    // 1. 检查商户缓存
    if (input.merchantName != null) {
      final cached = await _db.getMerchantPreference(input.merchantName!);
      if (cached != null && cached['last_rate'] != null) {
        return _fromCache(input, cached);
      }
    }

    // 2. 判断是否为简单场景
    if (_isSimpleCase(input)) {
      return _quickInfer(input);
    }

    // 3. 信息不足，无法推断
    return IndirectTaxResult.insufficient(
      input: input,
      reason: '缺少足够信息进行税负推断',
      suggestedActions: ['扫描发票获取精确数据', '提供商户名称或消费描述'],
    );
  }

  /// 判断是否为简单场景（可以使用本地规则快速处理）
  bool _isSimpleCase(ConsumptionInput input) {
    if (input.merchantName != null) {
      final merchant = input.merchantName!.toLowerCase();

      final simplePatterns = [
        RegExp(r'餐厅|饭店|美食|快餐|餐饮'),
        RegExp(r'理发|美发|造型|剪发'),
        RegExp(r'出租车|滴滴|网约车|打车'),
        RegExp(r'加油站|石化|石油'),
        RegExp(r'酒店|宾馆|旅馆|民宿'),
        RegExp(r'超市|便利店'),
      ];

      for (final pattern in simplePatterns) {
        if (pattern.hasMatch(merchant)) {
          return true;
        }
      }
    }

    if (input.userDescription != null && input.userDescription!.length < 10) {
      return true;
    }

    return false;
  }

  /// 从缓存创建结果
  IndirectTaxResult _fromCache(
      ConsumptionInput input, Map<String, dynamic> cached) {
    final rate = cached['last_rate'] as double;
    final netAmount = input.paidAmount / (1 + rate);
    final vat = input.paidAmount - netAmount;
    final surcharges = _calcEngine.calculateSurcharges(vat);

    return IndirectTaxResult(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      input: input,
      grade: ResultGrade.estimated,
      source: ResultSource.cached,
      confidence: 0.9,
      consumptionType: ConsumptionType.service,
      vat: TaxDetail(
        amount: vat,
        rate: rate,
        rateDescription: '基于历史缓存',
      ),
      surcharges: surcharges,
      totalIndirectTax: vat + surcharges.total,
      taxRatio: (vat + surcharges.total) / input.paidAmount,
      assumptions: ['使用商户历史偏好税率'],
    );
  }

  /// 快速推断逻辑 - 委托给 TaxCalculationEngine
  Future<IndirectTaxResult> _quickInfer(ConsumptionInput input) async {
    final merchantName = input.merchantName ?? '';
    final categories = await _knowledgeBase.inferFromMerchant(merchantName);

    if (categories.isNotEmpty) {
      final category = categories.first;

      // 本地规则对大型连锁品牌默认假设为一般纳税人
      final taxpayerType = _inferTaxpayerType(merchantName);

      return _calcEngine.calculateFromCategory(
        input: input,
        category: category,
        source: ResultSource.localRule,
        taxpayerType: taxpayerType,
        assumptions: ['根据商户名称推断商品类别'],
      );
    }

    return IndirectTaxResult.insufficient(
      input: input,
      reason: '无法根据商户名称匹配到已知税目',
      suggestedActions: ['扫描发票获取精确数据', '手动选择消费类别'],
    );
  }

  /// 根据商户名推断纳税人类型
  TaxpayerType _inferTaxpayerType(String merchantName) {
    // 已知大型连锁品牌 → 一般纳税人
    final knownChains = RegExp(
      r'海底捞|星巴克|麦当劳|肯德基|瑞幸|喜茶|中石化|中石油|永辉|沃尔玛|'
      r'华润|大润发|盒马|全家|罗森|711|7-eleven|必胜客|汉堡王|'
      r'滴滴|美团|饿了么|京东|天猫|淘宝|拼多多',
      caseSensitive: false,
    );

    if (knownChains.hasMatch(merchantName)) {
      return TaxpayerType.general;
    }

    return TaxpayerType.unknown;
  }
}
