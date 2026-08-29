import 'package:flutter/material.dart';
import 'package:count_on_it/src/api/vat_calculator.dart';
import 'package:count_on_it/src/api/database_service.dart';
import 'package:count_on_it/src/api/policy_service.dart';
import 'package:count_on_it/src/api/policy_model.dart';

// 新增导入
import 'package:count_on_it/src/api/indirect_tax_models.dart';
import 'package:count_on_it/src/api/tax_inference_coordinator.dart';
import 'package:count_on_it/src/api/tax_inference_agent.dart';
import 'package:count_on_it/src/api/local_rule_engine.dart';
import 'package:count_on_it/src/api/invoice_parser.dart';
import 'package:count_on_it/src/api/network_checker.dart';
import 'package:count_on_it/src/api/offline_queue_processor.dart';
import 'package:count_on_it/src/api/llm_config.dart';
import 'package:count_on_it/src/api/tax_record_mapper.dart';
import 'dart:io' show Platform;

class _TraditionalVATState {
  double totalAmount = 0;
  double taxRate = 0.13;
  VATResult? result;
}

class _SmartInferenceState {
  IndirectTaxResult? result;
  List<PendingCalculation> pendingQueue = <PendingCalculation>[];
  bool isCalculating = false;
}

class VATViewModel with ChangeNotifier {
  final DatabaseService _dbService = DatabaseService();
  final PolicyService _policyService = PolicyService();

  final _TraditionalVATState _traditionalState = _TraditionalVATState();
  final _SmartInferenceState _smartState = _SmartInferenceState();
  List<TaxRecord> _history = [];

  TaxInferenceCoordinator? _coordinator;
  OfflineQueueProcessor? _queueProcessor;

  PolicyConfig? get policyConfig => _policyService.currentConfig;

  IndirectTaxResult? get indirectTaxResult => _smartState.result;
  List<PendingCalculation> get pendingQueue => _smartState.pendingQueue;
  bool get isCalculating => _smartState.isCalculating;

  double get totalAmount => _traditionalState.totalAmount;
  double get taxRate => _traditionalState.taxRate;
  VATResult? get result => _traditionalState.result;
  List<TaxRecord> get history => _history;

  VATViewModel() {
    _init();
  }

  Future<void> _init() async {
    await _policyService.init();
    // 如果配置加载成功且有税率，默认选中第一个
    if (policyConfig != null && policyConfig!.rates.isNotEmpty) {
      _traditionalState.taxRate = policyConfig!.rates.first.value;
    }

    // 初始化协调器
    _initializeCoordinator();

    _calculate();
    await loadHistory();
    notifyListeners();
  }

  /// 初始化推断协调器
  void _initializeCoordinator() {
    // 尝试从环境变量加载 LLM API Key
    final apiKey = Platform.environment['LLM_API_KEY'];

    _coordinator = TaxInferenceCoordinator(
      invoiceParser: InvoiceParser(),
      agent: apiKey != null && apiKey.isNotEmpty
          ? TaxInferenceAgent(
              apiKey: apiKey,
              costController: CostController(maxRequestsPerDay: 50),
            )
          : null, // 没有 API Key 时不使用 LLM
      localEngine: LocalRuleEngine(),
      db: _dbService,
      network: NetworkChecker(),
    );

    // 启动离线队列处理器
    if (apiKey != null && apiKey.isNotEmpty) {
      _queueProcessor = OfflineQueueProcessor(
        db: _dbService,
        agent: TaxInferenceAgent(apiKey: apiKey),
        network: NetworkChecker(),
      );
      _queueProcessor!.start();
    }
  }

  void setTotalAmount(double value) {
    if (_traditionalState.totalAmount == value) return;
    _traditionalState.totalAmount = value;
    _calculate();
  }

  void setTaxRate(double value) {
    if (_traditionalState.taxRate == value) return;
    _traditionalState.taxRate = value;
    _calculate();
  }

  void _calculate() {
    String? legalUri;
    if (policyConfig != null) {
      try {
        legalUri = policyConfig!.rates
            .firstWhere((r) => r.value == _traditionalState.taxRate)
            .legalUri;
      } catch (_) {}
    }

    _traditionalState.result = VATCalculator.calculate(
      totalAmount: _traditionalState.totalAmount,
      rate: _traditionalState.taxRate,
      legalUri: legalUri,
    );
    notifyListeners();
  }

  /// 保存当前计算结果到历史记录
  Future<void> saveCurrentRecord({String? merchantName}) async {
    if (_traditionalState.result == null ||
        _traditionalState.totalAmount == 0) {
      return;
    }

    final record = TaxRecordMapper.fromVatResult(
      result: _traditionalState.result!,
      merchantName: merchantName,
    );

    await _dbService.insertRecord(record);
    await loadHistory();
  }

  Future<void> saveIndirectTaxRecord({String? merchantName}) async {
    if (_smartState.result == null) return;

    final record = TaxRecordMapper.fromIndirectTaxResult(
      result: _smartState.result!,
      merchantName: merchantName,
    );
    if (record == null) return;

    await _dbService.insertRecord(record);
    await loadHistory();
  }

  /// 加载所有历史记录
  Future<void> loadHistory() async {
    _history = await _dbService.getAllRecords();
    notifyListeners();
  }

  /// 删除特定记录
  Future<void> deleteRecord(int id) async {
    await _dbService.deleteRecord(id);
    await loadHistory();
  }

  /// 清空所有记录
  Future<void> clearHistory() async {
    await _dbService.clearAll();
    _history = [];
    notifyListeners();
  }

  // ========== 新增方法：间接税推断 ==========

  /// 计算间接税（使用新系统）
  Future<void> calculateIndirectTax(ConsumptionInput input) async {
    if (_coordinator == null) {
      _initializeCoordinator();
    }

    _smartState.result = null;
    _smartState.isCalculating = true;
    notifyListeners();

    try {
      final result = await _coordinator!.calculate(input);
      _smartState.result = result;

      if (result.source == ResultSource.pending) {
        // 离线状态，已加入队列
        await _refreshPendingQueue();
      } else {
        // 如果有商户名，保存偏好
        if (input.merchantName != null &&
            input.merchantName!.isNotEmpty &&
            result.vat != null) {
          final rate = result.vat!.rate;
          await _dbService.updateMerchantPreference(
            input.merchantName!,
            rate,
            null,
          );
        }
      }
    } catch (e) {
      debugPrint('计算失败：$e');
      // 降级到旧系统
      _calculate();
    } finally {
      _smartState.isCalculating = false;
      notifyListeners();
    }
  }

  /// 刷新待处理队列
  Future<void> _refreshPendingQueue() async {
    _smartState.pendingQueue = await _dbService.getPendingCalculations();
    notifyListeners();
  }

  /// 手动删除待处理项
  Future<void> deletePendingCalculation(String id) async {
    await _dbService.deletePendingCalculation(id);
    await _refreshPendingQueue();
  }

  /// 手动触发队列处理
  Future<void> processQueueNow() async {
    if (_queueProcessor != null) {
      await _queueProcessor!.triggerProcessing();
      await _refreshPendingQueue();
    }
  }

  /// 设置间接税结果（用于发票扫描等直接输入）
  void setIndirectTaxResult(IndirectTaxResult result) {
    _smartState.result = result;
    notifyListeners();
  }

  void clearIndirectTaxResult() {
    if (_smartState.result == null) return;
    _smartState.result = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _queueProcessor?.stop();
    super.dispose();
  }
}
