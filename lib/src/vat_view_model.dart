import 'package:flutter/material.dart';
import 'package:count_on_it/src/api/vat_calculator.dart';
import 'package:count_on_it/src/api/database_service.dart';

import 'package:count_on_it/src/api/policy_service.dart';
import 'package:count_on_it/src/api/policy_model.dart';

class VATViewModel with ChangeNotifier {
  final DatabaseService _dbService = DatabaseService();
  final PolicyService _policyService = PolicyService();

  double _totalAmount = 0;
  double _taxRate = 0.13; // Default 13%
  VATResult? _result;
  List<TaxRecord> _history = [];
  
  PolicyConfig? get policyConfig => _policyService.currentConfig;

  double get totalAmount => _totalAmount;
  double get taxRate => _taxRate;
  VATResult? get result => _result;
  List<TaxRecord> get history => _history;

  VATViewModel() {
    _init();
  }

  Future<void> _init() async {
    await _policyService.init();
    // 如果配置加载成功且有税率，默认选中第一个
    if (policyConfig != null && policyConfig!.rates.isNotEmpty) {
      _taxRate = policyConfig!.rates.first.value;
    }
    _calculate();
    await loadHistory();
    notifyListeners();
  }

  void setTotalAmount(double value) {
    if (_totalAmount == value) return;
    _totalAmount = value;
    _calculate();
  }

  void setTaxRate(double value) {
    if (_taxRate == value) return;
    _taxRate = value;
    _calculate();
  }

  void _calculate() {
    String? legalUri;
    if (policyConfig != null) {
      try {
        legalUri = policyConfig!.rates.firstWhere((r) => r.value == _taxRate).legalUri;
      } catch (_) {}
    }

    _result = VATCalculator.calculate(
      totalAmount: _totalAmount,
      rate: _taxRate,
      legalUri: legalUri,
    );
    notifyListeners();
  }

  /// 保存当前计算结果到历史记录
  Future<void> saveCurrentRecord({String? merchantName}) async {
    if (_result == null || _totalAmount == 0) return;

    final record = TaxRecord(
      totalAmount: _result!.totalAmount,
      rate: _result!.rate,
      vatAmount: _result!.vatAmount,
      netAmount: _result!.netAmount,
      dateTime: DateTime.now(),
      merchantName: merchantName,
    );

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
}