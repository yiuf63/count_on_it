import 'dart:async';
import 'indirect_tax_models.dart';
import 'database_service.dart';
import 'network_checker.dart';
import 'tax_inference_agent.dart';
import 'tax_calculation_engine.dart';

/// 离线队列处理器
class OfflineQueueProcessor {
  final DatabaseService _db;
  final TaxInferenceAgent _agent;
  final NetworkChecker _network;
  final TaxCalculationEngine _calcEngine;

  Timer? _timer;
  StreamSubscription? _subscription;
  bool _isProcessing = false;

  OfflineQueueProcessor({
    required DatabaseService db,
    required TaxInferenceAgent agent,
    required NetworkChecker network,
    TaxCalculationEngine? calcEngine,
  })  : _db = db,
        _agent = agent,
        _network = network,
        _calcEngine = calcEngine ?? TaxCalculationEngine();

  /// 启动处理器
  void start() {
    _subscription = _network.onStatusChange.listen((isOnline) {
      if (isOnline && !_isProcessing) {
        _processQueue();
      }
    });

    _timer = Timer.periodic(const Duration(minutes: 5), (_) {
      if (!_isProcessing) {
        _checkAndProcess();
      }
    });
  }

  /// 停止处理器
  void stop() {
    _timer?.cancel();
    _timer = null;
    _subscription?.cancel();
    _subscription = null;
  }

  /// 检查并处理队列
  Future<void> _checkAndProcess() async {
    final isOnline = await _network.isOnline();
    if (isOnline && !_isProcessing) {
      await _processQueue();
    }
  }

  /// 处理队列
  Future<void> _processQueue() async {
    if (_isProcessing) return;

    _isProcessing = true;

    try {
      final pending = await _db.getPendingCalculations();

      for (final item in pending) {
        try {
          await _db.updatePendingStatus(item.id, PendingStatus.processing);

          // LLM 分类 + 计算引擎
          final classification = await _agent.classify(item.input);
          final result = _calcEngine.calculateFromClassification(
            input: item.input,
            classification: classification,
          );

          // 保存结果到历史记录
          await _saveResult(result);

          await _db.updatePendingStatus(item.id, PendingStatus.completed);
        } catch (e) {
          if (item.retryCount >= 3) {
            await _db.updatePendingStatus(
              item.id,
              PendingStatus.failed,
              error: e.toString(),
            );
          } else {
            await _db.incrementRetry(item.id);
          }
        }

        await Future.delayed(const Duration(seconds: 1));
      }
    } finally {
      _isProcessing = false;
    }
  }

  /// 保存结果到历史记录
  Future<void> _saveResult(IndirectTaxResult result) async {
    if (result.grade == ResultGrade.insufficient) return;

    final record = TaxRecord(
      totalAmount: result.input.paidAmount,
      rate: result.vat?.rate ?? 0,
      vatAmount: result.vat?.amount ?? 0,
      netAmount: result.input.paidAmount - (result.vat?.amount ?? 0),
      dateTime: result.input.timestamp,
      merchantName: result.merchant?.name,
    );

    await _db.insertRecord(record);
  }

  /// 手动触发处理
  Future<void> triggerProcessing() async {
    if (!_isProcessing) {
      await _processQueue();
    }
  }
}
