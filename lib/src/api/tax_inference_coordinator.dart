import 'indirect_tax_models.dart';
import 'database_service.dart';
import 'network_checker.dart';
import 'invoice_parser.dart';
import 'local_rule_engine.dart';
import 'tax_inference_agent.dart';
import 'tax_calculation_engine.dart';
import 'tax_knowledge_base.dart';

/// 推断协调器 - 统一调度各引擎
class TaxInferenceCoordinator {
  final InvoiceParser _invoiceParser;
  final TaxInferenceAgent? _agent;
  final LocalRuleEngine _localEngine;
  final DatabaseService _db;
  final NetworkChecker _network;
  final TaxCalculationEngine _calcEngine;
  final TaxKnowledgeBase _knowledgeBase;

  TaxInferenceCoordinator({
    required InvoiceParser invoiceParser,
    TaxInferenceAgent? agent,
    required LocalRuleEngine localEngine,
    required DatabaseService db,
    required NetworkChecker network,
    TaxCalculationEngine? calcEngine,
    TaxKnowledgeBase? knowledgeBase,
  })  : _invoiceParser = invoiceParser,
        _agent = agent,
        _localEngine = localEngine,
        _db = db,
        _network = network,
        _knowledgeBase = knowledgeBase ?? TaxKnowledgeBase.current,
        _calcEngine =
            calcEngine ?? TaxCalculationEngine(knowledgeBase: knowledgeBase);

  /// 主计算方法
  Future<IndirectTaxResult> calculate(ConsumptionInput input) async {
    // ========== 优先级 1：发票二维码 ==========
    if (input.invoiceQR != null) {
      final result = _tryParseInvoice(input);
      if (result != null) {
        return result;
      }
    }

    // ========== 优先级 2：商户高置信度缓存 ==========
    if (input.merchantName != null) {
      final cached = await _db.getMerchantPreference(input.merchantName!);
      if (cached != null && _isHighConfidence(cached)) {
        return _fromCache(input, cached);
      }
    }

    // ========== 优先级 3：知识库直接匹配 ==========
    if (input.merchantName != null) {
      final categories =
          await _knowledgeBase.inferFromMerchant(input.merchantName!);
      if (categories.isNotEmpty) {
        final result = _calcEngine.calculateFromCategory(
          input: input,
          category: categories.first,
          source: ResultSource.knowledgeBase,
          assumptions: ['根据商户名称直接匹配知识库税目'],
        );
        // 如果纳税人类型未知导致 insufficient，继续尝试 LLM
        if (result.grade != ResultGrade.insufficient) {
          return result;
        }
      }
    }

    // ========== 优先级 4：LLM 分类 + 计算引擎 ==========
    if (_shouldUseLLM(input)) {
      if (_agent != null && await _network.isOnline()) {
        try {
          final classification = await _agent.classify(input);
          final result = _calcEngine.calculateFromClassification(
            input: input,
            classification: classification,
          );
          return result;
        } catch (e) {
          // LLM 失败，降级到本地规则
        }
      } else if (!await _network.isOnline()) {
        return await _enqueue(input);
      }
    }

    // ========== 优先级 5：本地规则 ==========
    final localResult = await _localEngine.infer(input);
    if (localResult.grade != ResultGrade.insufficient) {
      return localResult;
    }

    // ========== 兜底：信息不足 ==========
    return IndirectTaxResult.insufficient(
      input: input,
      reason: '当前信息不足以进行可靠的税负推断',
      suggestedActions: [
        '扫描发票获取精确数据',
        '提供更详细的消费描述',
        '手动选择消费类别',
      ],
    );
  }

  /// 尝试解析发票
  IndirectTaxResult? _tryParseInvoice(ConsumptionInput input) {
    if (input.invoiceQR == null) return null;

    final invoice = _invoiceParser.parse(input.invoiceQR!);
    if (invoice == null) return null;

    // 使用计算引擎统一计算
    return _calcEngine.calculateFromInvoice(
      input: input,
      taxAmount: invoice.taxAmount,
      amountExcludingTax: invoice.amountExcludingTax,
    );
  }

  /// 从缓存创建结果（通过计算引擎）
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

  /// 判断缓存是否为高置信度
  bool _isHighConfidence(Map<String, dynamic> cached) {
    return cached['last_rate'] != null;
  }

  /// 判断是否需要调用 LLM
  bool _shouldUseLLM(ConsumptionInput input) {
    // 用户描述较长（自然语言）
    if (input.userDescription != null && input.userDescription!.length > 10) {
      return true;
    }

    // OCR 文本较长（多商品明细）
    if (input.ocrText != null && input.ocrText!.split('\n').length > 5) {
      return true;
    }

    // 大额消费
    if (input.paidAmount > 500) {
      return true;
    }

    return false;
  }

  /// 离线时加入队列
  Future<IndirectTaxResult> _enqueue(ConsumptionInput input) async {
    final pending = PendingCalculation(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      input: input,
      createdAt: DateTime.now(),
      status: PendingStatus.pending,
      retryCount: 0,
    );

    await _db.addPendingCalculation(pending);

    return IndirectTaxResult.pending(input);
  }
}
