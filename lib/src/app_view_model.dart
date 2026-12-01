import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api/models.dart';
import 'api/database_service.dart';
import 'api/llm_service.dart';
import 'api/message_processor.dart';
import 'api/account_service.dart';
import 'api/network_checker.dart';
import 'api/policy_service.dart';
import 'api/llm_config.dart';
import 'api/bill_importer.dart';
import 'api/bill_tax_estimator.dart';
import 'api/invoice_parser.dart';
import 'api/invoice_pdf_parser.dart';
import 'api/invoice_parser_coordinator.dart';
import 'api/invoice_llm_parser.dart';
import 'api/image_ocr_service.dart';
import 'api/merchant_rate_library.dart';
import 'api/salary_tax_calculator.dart';
import 'api/direct_tax.dart';
import 'api/tax_ledger.dart';
import 'api/tax_rate_table.dart';
import 'api/tax_rate_table_record.dart';
import 'api/bookkeeping/bookkeeping_repository.dart';
import 'api/bookkeeping/ledger_account.dart';
import 'api/bookkeeping/ledger_entry.dart';
import 'api/bookkeeping/budget.dart';
import 'api/bookkeeping/report_engine.dart';
import 'api/social_insurance_model.dart';

enum TimelineItemType {
  dateHeader,
  transaction,
  clarification,
  processing,
  error,
  pendingUpgrade,
}

class TimelineItem {
  final TimelineItemType type;
  final Transaction? transaction;
  final TaxRecord? taxRecord;
  final String? label;
  final String? userNote;
  final List<String> questions;
  final List<List<String>> options;
  final String? errorMessage;

  TimelineItem({
    required this.type,
    this.transaction,
    this.taxRecord,
    this.label,
    this.userNote,
    this.questions = const [],
    this.options = const [],
    this.errorMessage,
  });

  factory TimelineItem.dateHeader(String label) =>
      TimelineItem(type: TimelineItemType.dateHeader, label: label);

  factory TimelineItem.processing() =>
      TimelineItem(type: TimelineItemType.processing);

  factory TimelineItem.error(String message) =>
      TimelineItem(type: TimelineItemType.error, errorMessage: message);

  factory TimelineItem.clarification({
    required String userNote,
    required List<String> questions,
    required List<List<String>> options,
  }) =>
      TimelineItem(
        type: TimelineItemType.clarification,
        userNote: userNote,
        questions: questions,
        options: options,
      );
}

class AppViewModel with ChangeNotifier {
  final DatabaseService _db = DatabaseService();
  final AccountService _accountService = AccountService();
  final NetworkChecker _network = NetworkChecker();
  final PolicyService _policyService = PolicyService();
  late MessageProcessor _messageProcessor;
  LLMService? _llmService;
  StreamSubscription<bool>? _networkStatusSubscription;

  int _selectedNavIndex = 0;
  bool _isDarkMode = false;
  List<TimelineItem> _timelineItems = [];
  List<Transaction> _transactions = [];
  List<TaxRecord> _taxRecords = [];
  List<Account> _accounts = [];
  bool _isOffline = false;
  String? _lastUserInput;

  // ---- V4：完整记账域 ----
  final BookkeepingRepository _bookkeeping = BookkeepingRepository();
  List<LedgerAccount> _ledgerAccounts = [];
  List<LedgerEntry> _ledgerEntries = [];
  List<Budget> _budgets = [];
  List<RecurringRule> _recurringRules = [];

  /// 记账账户（资产/负债/受限）。
  List<LedgerAccount> get ledgerAccounts => List.unmodifiable(_ledgerAccounts);

  /// 记账条目。
  List<LedgerEntry> get ledgerEntries => List.unmodifiable(_ledgerEntries);

  List<Budget> get budgets => List.unmodifiable(_budgets);

  List<RecurringRule> get recurringRules => List.unmodifiable(_recurringRules);

  /// 净资产。
  NetWorth get netWorth => NetWorth.fromAccounts(_ledgerAccounts);

  /// 记账域仓储（供界面直接做增删改）。
  BookkeepingRepository get bookkeeping => _bookkeeping;

  /// 本月现金流。
  CashFlowSummary get currentMonthCashFlow {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, 1);
    final end = DateTime(now.year, now.month + 1, 1);
    return ReportEngine.cashFlow(_ledgerEntries, start: start, end: end);
  }

  /// 加载记账域全部数据。
  Future<void> loadBookkeeping() async {
    try {
      _ledgerAccounts = await _bookkeeping.loadAccounts();
      _ledgerEntries = await _bookkeeping.loadEntries(limit: 500);
      _budgets = await _bookkeeping.loadBudgets();
      _recurringRules = await _bookkeeping.loadRecurring();
    } catch (e) {
      debugPrint('记账数据加载失败: $e');
    }
    notifyListeners();
  }

  /// 记账数据变更后刷新（保存条目、改账户后调用）。
  Future<void> refreshBookkeeping() async {
    await loadBookkeeping();
  }

  int get selectedNavIndex => _selectedNavIndex;
  bool get isDarkMode => _isDarkMode;
  List<TimelineItem> get timelineItems => _timelineItems;
  List<Transaction> get transactions => _transactions;
  List<TaxRecord> get taxRecords => _taxRecords;
  List<Account> get accounts => _accounts;
  bool get isOffline => _isOffline;

  void setSelectedNavIndex(int index) {
    _selectedNavIndex = index;
    notifyListeners();
  }

  void toggleDarkMode() {
    _isDarkMode = !_isDarkMode;
    notifyListeners();
  }

  Future<String?> exportData() async {
    try {
      final data = StringBuffer();
      data.writeln('时间,金额,商户,增值税,消费税,附加税,税额合计,税率');
      for (final r in _taxRecords) {
        data.writeln('${r.dateTime},${r.totalAmount},${r.merchantName},'
            '${r.vatAmount},${r.consumptionTaxAmount},${r.surchargeAmount},'
            '${r.indirectTaxTotal},${r.rate}');
      }
      return data.toString();
    } catch (e) {
      return null;
    }
  }

  /// 票面真值税额合计（分）。统一走台账，不再在这里各自 fold。
  int get invoiceFaceTaxCents => TaxLedger.summarize(
        TaxLedger.fromRecords(_taxRecords),
      ).invoiceFaceCents;

  /// 指定年份的票面真值税额合计（分）。
  int invoiceFaceTaxCentsForYear(int year) => TaxLedger.summarize(
        TaxLedger.fromRecords(_taxRecords, year: year),
      ).invoiceFaceCents;

  /// 本月票面真值税额合计（分）。
  int get invoiceFaceTaxCentsThisMonth {
    final now = DateTime.now();
    final entries = TaxLedger.fromRecords(_taxRecords)
        .where((e) =>
            e.occurredAt != null &&
            e.occurredAt!.year == now.year &&
            e.occurredAt!.month == now.month)
        .toList();
    return TaxLedger.summarize(entries).invoiceFaceCents;
  }

  /// 综合税率 = 台账里的间接税 / 消费总额。
  double get comprehensiveTaxRate {
    final totalTax = invoiceFaceTaxCents / 100;
    final total = _taxRecords.fold<double>(0, (s, r) => s + r.totalAmount);
    if (total == 0) return 0;
    return totalTax / total;
  }

  double get monthlyExpense {
    final now = DateTime.now();
    return _transactions
        .where((t) =>
            t.type == TransactionType.expense &&
            t.dateTime.year == now.year &&
            t.dateTime.month == now.month)
        .fold<double>(0, (s, t) => s + t.amount);
  }

  double get monthlyTax => invoiceFaceTaxCentsThisMonth / 100;

  AppViewModel() {
    _init();
  }

  /// 税率表加载状态（供设置页展示口径与加载错误）。
  String get taxRateVersion => TaxRateTable.instance.version;
  String get taxRateCaliber => TaxRateTable.instance.caliberSummary;
  String? get taxRateLoadError => TaxRateTable.instance.loadError;

  /// 当前税率表来源（数据库 / 资产种子 / 内置常量）。
  String get taxRateSource => TaxRateTable.instance.sourceLabel;

  /// 本地已安装的税率表版本（供设置页展示与回滚）。
  List<TaxRateTableRecord> _taxRateVersions = const [];
  List<TaxRateTableRecord> get taxRateVersions => _taxRateVersions;

  Future<void> loadTaxRateVersions() async {
    _taxRateVersions = await TaxRateTable.instance.installedVersions();
    notifyListeners();
  }

  /// 切换税率表版本（回滚到旧版或切到新版）。
  ///
  /// 切换后所有后续税额计算立即使用新版本；已落库的历史记录不受影响
  /// （它们记的是当时的税额，不会被追溯重算）。
  Future<bool> activateTaxRateVersion(String version) async {
    final ok = await TaxRateTable.instance.activateVersion(version);
    if (ok) await loadTaxRateVersions();
    notifyListeners();
    return ok;
  }

  /// 用一份税率表 JSON 做热更新（先校验后入库，失败保留原版本）。
  Future<bool> installTaxRateTable(
    String rawJson, {
    String? sourceUrl,
    String? legalBasis,
  }) async {
    final ok = await TaxRateTable.instance.installFromJsonString(
      rawJson,
      sourceUrl: sourceUrl,
      legalBasis: legalBasis,
    );
    if (ok) await loadTaxRateVersions();
    notifyListeners();
    return ok;
  }

  Future<void> _init() async {
    // 先加载版本化税率表：后续所有税额计算都要用它
    await TaxRateTable.instance.ensureLoaded();
    await loadTaxRateVersions();
    // 税率表加载完就通知一次：设置页可能在 _init 之前就 build 了，
    // 那时读到的是「未加载」。尽早通知让口径信息正确显示。
    notifyListeners();
    await _policyService.init();

    final config = LLMConfig.fromEnv();
    if (config != null) {
      _llmService = LLMService(
        apiKey: config.apiKey,
        baseUrl: config.baseUrl,
        model: config.model,
      );
    }

    _messageProcessor = MessageProcessor(
      llmService: _llmService ?? _createFallbackLLMService(),
      network: _network,
    );

    await _loadData();
    await loadSalaryProfile();
    await loadInsuranceIdentity();
    await loadDirectTaxEntries();
    await loadBookkeeping();
    _networkStatusSubscription = _network.onStatusChange.listen((online) {
      _isOffline = !online;
      notifyListeners();
    });
    _isOffline = !(await _network.isOnline());
    notifyListeners();
  }

  LLMService _createFallbackLLMService() {
    return LLMService(
        apiKey: 'none', baseUrl: 'http://localhost', model: 'none');
  }

  Future<void> _loadData() async {
    _accounts = await _accountService.getAccounts();
    _transactions = await _db.getAllTransactions(limit: 200);
    _taxRecords = await _db.getAllRecords();
    _buildTimeline();
  }

  void _buildTimeline() {
    _timelineItems = [];
    String? lastDate;

    final allItems = [
      ..._transactions.map((t) => _TimelineEntry.transaction(t)),
      ..._taxRecords.map((r) => _TimelineEntry.taxRecord(r)),
    ];
    allItems.sort((a, b) => b.dateTime.compareTo(a.dateTime));

    for (final entry in allItems) {
      final dateStr = _formatDate(entry.dateTime);
      if (dateStr != lastDate) {
        _timelineItems.add(TimelineItem.dateHeader(dateStr));
        lastDate = dateStr;
      }

      if (entry.isTransaction) {
        final tx = entry.transaction!;
        TaxRecord? taxRecord;
        if (tx.taxRecordId != null) {
          try {
            taxRecord = _taxRecords.firstWhere((r) => r.id == tx.taxRecordId);
          } catch (_) {}
        }

        if (tx.status == RecordStatus.pendingUpgrade) {
          _timelineItems.add(TimelineItem(
            type: TimelineItemType.pendingUpgrade,
            transaction: tx,
          ));
        } else {
          _timelineItems.add(TimelineItem(
            type: TimelineItemType.transaction,
            transaction: tx,
            taxRecord: taxRecord,
          ));
        }
      } else {
        final record = entry.taxRecord!;
        if (record.status == RecordStatus.needsClarification &&
            record.clarificationQuestions != null) {
          _timelineItems.add(TimelineItem.clarification(
            userNote: record.userNote ?? '',
            questions: record.clarificationQuestions!,
            options: record.clarificationOptions ?? [],
          ));
        }
      }
    }
  }

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
      return '今天';
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (dt.year == yesterday.year &&
        dt.month == yesterday.month &&
        dt.day == yesterday.day) {
      return '昨天';
    }
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  Future<void> processUserInput(String text) async {
    _lastUserInput = text;

    _timelineItems.insert(0, TimelineItem.processing());
    notifyListeners();

    try {
      final result = await _messageProcessor.processInput(
        userInput: text,
        accounts: _accounts,
        recentHistory: _transactions.take(10).toList(),
      );

      _timelineItems.removeAt(0);

      if (result.isFailed) {
        _timelineItems.insert(0, TimelineItem.error(result.errorMessage!));
      } else if (result.needsClarification) {
        _timelineItems.insert(
            0,
            TimelineItem.clarification(
              userNote: text,
              questions: result.questions,
              options: result.options,
            ));
      } else if (result.isPendingUpgrade) {
        _timelineItems.insert(
            0,
            TimelineItem(
              type: TimelineItemType.pendingUpgrade,
              transaction: result.transaction,
            ));
        if (result.transaction != null) {
          await _accountService.recordTransaction(result.transaction!);
        }
      } else if (result.isSuccess) {
        if (result.transaction != null) {
          await _accountService.recordTransaction(result.transaction!);
        }
        if (result.taxRecord != null) {
          await _db.insertRecord(result.taxRecord!);
        }
        await _loadData();
      }
    } catch (e) {
      _timelineItems.removeWhere((i) => i.type == TimelineItemType.processing);
      _timelineItems.insert(0, TimelineItem.error(e.toString()));
    }

    notifyListeners();
  }

  Future<void> handleClarificationResponse(
      int questionIdx, int optionIdx) async {
    final clarIdx = _timelineItems
        .indexWhere((i) => i.type == TimelineItemType.clarification);
    if (clarIdx == -1) return;

    _timelineItems.insert(clarIdx, TimelineItem.processing());
    _timelineItems.removeAt(clarIdx + 1);
    notifyListeners();

    await processUserInput(_lastUserInput ?? '');
  }

  Future<void> retryLastInput() async {
    if (_lastUserInput != null) {
      _timelineItems.removeWhere((i) => i.type == TimelineItemType.error);
      await processUserInput(_lastUserInput!);
    }
  }

  Future<void> deleteTaxRecord(int id) async {
    await _db.deleteRecord(id);
    await _loadData();
    notifyListeners();
  }

  Future<void> upgradeToLLM(Transaction transaction) async {
    if (_llmService == null || !(await _network.isOnline())) return;

    final note = transaction.note ?? '';
    _timelineItems.insert(0, TimelineItem.processing());
    notifyListeners();

    try {
      final result = await _messageProcessor.processInput(
        userInput: note,
        accounts: _accounts,
        recentHistory: _transactions.take(10).toList(),
      );

      _timelineItems.removeAt(0);

      if (result.isSuccess) {
        await _loadData();
      }
    } catch (e) {
      _timelineItems.removeWhere((i) => i.type == TimelineItemType.processing);
      notifyListeners();
    }
  }

  Future<void> processImageInput(XFile image) async {
    processUserInput('图片输入（即将支持）');
  }

  Future<void> processVoiceInput(String text) async {
    await processUserInput(text);
  }

  Future<void> processImageOCRInput(String imagePath) async {
    _timelineItems.insert(0, TimelineItem.processing());
    notifyListeners();

    try {
      final ocrService = ImageOCRService();
      final result = await ocrService.parseReceipt(imagePath);
      ocrService.dispose();

      if (result != null && result.totalAmount > 0) {
        final tx = Transaction(
          amount: result.totalAmount,
          type: TransactionType.expense,
          category: '图片识别',
          merchantName: result.merchantName,
          source: RecordSource.image,
          status: RecordStatus.confirmed,
        );
        await _accountService.recordTransaction(tx);
        await _loadData();
      } else {
        _timelineItems.insert(0, TimelineItem.error('无法识别图片，请重试'));
      }
    } catch (e) {
      _timelineItems.insert(0, TimelineItem.error('图片识别失败: $e'));
    }

    notifyListeners();
  }

  Future<void> processInvoiceInput(dynamic file) async {
    _timelineItems.insert(0, TimelineItem.processing());
    notifyListeners();

    try {
      final coordinator = InvoiceParserCoordinator(
        llmParser: _llmService != null
            ? InvoiceLLMParser(apiKey: _llmService!.config.apiKey)
            : null,
      );

      String? text;
      String? imageBase64;

      if (file is XFile) {
        // File selected - could convert to base64 for LLM processing
      }

      final result =
          await coordinator.parse(text: text, imageBase64: imageBase64);

      if (result != null) {
        final tx = Transaction(
          amount: result.amount,
          type: TransactionType.expense,
          category: '发票消费',
          merchantName: result.merchantName,
          source: RecordSource.invoicePdf,
          status: RecordStatus.confirmed,
        );

        if (result.rate != null) {
          final taxRecord = TaxRecord(
            totalAmount: result.amount,
            rate: result.rate!,
            vatAmount: result.tax,
            // 发票票面只给出增值税，消费税/附加税未在票面体现，保持 0
            netAmount: result.amount - result.tax,
            dateTime: DateTime.now(),
            merchantName: result.merchantName,
            source: RecordSource.invoicePdf,
            status: RecordStatus.confirmed,
            confidence: 1.0,
          );
          await _db.insertRecord(taxRecord);
        }

        await _accountService.recordTransaction(tx);
        await _loadData();
      } else {
        _timelineItems.insert(0, TimelineItem.error('无法解析发票，请重试'));
      }
    } catch (e) {
      _timelineItems.insert(0, TimelineItem.error('解析发票失败: $e'));
    }

    notifyListeners();
  }

  // ---- V1：工资透视（纯本地）----

  SalaryTaxBreakdown? _salaryBreakdown;
  SalaryTaxBreakdown? get salaryBreakdown => _salaryBreakdown;

  /// 保存工资画像并重算税负光谱。纯本地计算与存储。
  Future<void> saveSalaryInput(SalaryTaxInput input) async {
    // 切回单位职工身份：清掉另两套社保模型，避免两套同时计入台账
    _identity = InsuranceIdentity.employee;
    _flexibleBreakdown = null;
    _residentBreakdown = null;
    _salaryBreakdown = const SalaryTaxCalculator().calculate(input);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('identity', _identity.name);
      await prefs.setDouble('salary_monthly_gross', input.monthlyGross);
      await prefs.setString('salary_city', input.city.name);
      await prefs.setDouble('salary_housing_fund_rate', input.housingFundRate);
      await prefs.setDouble(
          'salary_special_deduction', input.monthlySpecialAdditionalDeduction);
    } catch (e) {
      debugPrint('工资画像保存失败（不影响计算）: $e');
    }
    notifyListeners();
  }

  Future<void> loadSalaryProfile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final gross = prefs.getDouble('salary_monthly_gross');
      final cityKey = prefs.getString('salary_city');
      if (gross == null || cityKey == null) return;
      CityProfile? city;
      for (final c in CityProfile.builtIn.values) {
        if (c.name == cityKey) {
          city = c;
          break;
        }
      }
      _salaryBreakdown = const SalaryTaxCalculator().calculate(SalaryTaxInput(
        monthlyGross: gross,
        city: city,
        housingFundRate: prefs.getDouble('salary_housing_fund_rate'),
        monthlySpecialAdditionalDeduction:
            prefs.getDouble('salary_special_deduction') ?? 0,
      ));
    } catch (e) {
      debugPrint('工资画像读取失败: $e');
    }
  }

  // ---- V1：发票（真值入口）----

  /// 从发票二维码内容解析并落库。税额为票面真值。
  Future<TaxRecord?> addInvoiceFromQR(String qrCode) async {
    final data = InvoiceParser().parse(qrCode);
    if (data == null) return null;

    final record = TaxRecord(
      totalAmount: data.totalAmount,
      rate: data.totalAmount == 0 ? 0 : data.taxAmount / data.totalAmount,
      vatAmount: data.taxAmount,
      netAmount: data.amountExcludingTax,
      dateTime: _parseInvoiceDate(data.date),
      merchantName: null, // 二维码不含商户名，V2 由用户补选品类
      taxId: '${data.invoiceCode}-${data.invoiceNumber}',
      source: RecordSource.invoicePdf,
      status: RecordStatus.confirmed,
      confidence: 1.0,
    );
    await _db.insertRecord(record);
    await _loadData();
    notifyListeners();
    // 回读带数据库 id 的记录（商户标注需要 id）
    for (final r in _taxRecords) {
      if (r.taxId == record.taxId) return r;
    }
    return record;
  }

  // ---- V2：账单估算轨（与发票真值严格分离）----

  BillImportSummary? _billSummary;
  BillImportSummary? get billSummary => _billSummary;

  /// 导入账单 CSV 文本，产出带区间与依据的税额估算。
  /// 注意：账单估算不写入 TaxRecord（那是真值表），只在内存中汇总。
  /// 估算税率优先使用本机发票实测档案（≥10 张的商户）。
  Future<BillImportSummary?> importBillText(String csvText) async {
    final entries = BillImporter().parse(csvText);
    if (entries.isEmpty) return null;

    final estimator = BillTaxEstimator(
      measuredProfiles: MerchantRateLibrary.aggregate(_taxRecords),
    );
    final summary = await estimator.estimateAll(entries);
    _billSummary = summary;
    notifyListeners();
    return summary;
  }

  /// 本机商户实测税率档案（来自已标注的发票真值）
  List<MerchantRateProfile> get merchantRateProfiles =>
      MerchantRateLibrary.aggregate(_taxRecords);

  // ---- V3：直接税申报（用户自己知道的税）----

  List<DirectTaxEntry> _directTaxEntries = [];

  /// 用户申报的直接税条目（房产税、车购税、契税等）。
  List<DirectTaxEntry> get directTaxEntries =>
      List.unmodifiable(_directTaxEntries);

  /// 直接税汇总（默认当年）。
  DirectTaxSummary directTaxSummaryFor({int? year}) =>
      DirectTaxLedger.summarize(_directTaxEntries, year: year);

  /// 新增一条直接税申报并落本地存储。
  ///
  /// 存储介质与工资画像一致：SharedPreferences，纯本地，不上传。
  Future<void> addDirectTaxEntry(DirectTaxEntry entry) async {
    _directTaxEntries = [..._directTaxEntries, entry];
    await _persistDirectTaxEntries();
    notifyListeners();
  }

  /// 删除一条直接税申报。
  Future<void> removeDirectTaxEntry(int index) async {
    if (index < 0 || index >= _directTaxEntries.length) return;
    final next = [..._directTaxEntries]..removeAt(index);
    _directTaxEntries = next;
    await _persistDirectTaxEntries();
    notifyListeners();
  }

  Future<void> _persistDirectTaxEntries() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'direct_tax_entries',
        DirectTaxLedgerStorage.encode(_directTaxEntries),
      );
    } catch (e) {
      debugPrint('直接税申报保存失败（不影响本次会话）: $e');
    }
  }

  Future<void> loadDirectTaxEntries() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('direct_tax_entries');
      if (raw == null || raw.isEmpty) return;
      _directTaxEntries = DirectTaxLedgerStorage.decode(raw);
    } catch (e) {
      debugPrint('直接税申报读取失败: $e');
    }
  }

  // ---- V3：非单位职工身份（灵活就业 / 城乡居民）----

  FlexibleEmploymentBreakdown? _flexibleBreakdown;
  ResidentBreakdown? _residentBreakdown;

  /// 当前参保身份。
  ///
  /// 三选一：单位职工走 [salaryBreakdown]，灵活就业走 [flexibleBreakdown]，
  /// 城乡居民走 [residentBreakdown]。切换身份时清掉另两类，
  /// 否则会把两套社保同时计入台账（重复计算）。
  InsuranceIdentity _identity = InsuranceIdentity.employee;
  InsuranceIdentity get insuranceIdentity => _identity;

  FlexibleEmploymentBreakdown? get flexibleBreakdown => _flexibleBreakdown;
  ResidentBreakdown? get residentBreakdown => _residentBreakdown;

  /// 保存灵活就业画像（纯本地，与工资画像同一套存储）。
  Future<void> saveFlexibleEmploymentInput({
    required double monthlyIncome,
    required String cityKey,
    required double baseTier,
    double? medicalRate,
  }) async {
    final city = CityProfile.byKey(cityKey);
    _identity = InsuranceIdentity.flexibleEmployment;
    _salaryBreakdown = null;
    _residentBreakdown = null;
    _flexibleBreakdown = NonEmployeeCalculator.flexibleEmployment(
      monthlyIncome: monthlyIncome,
      cityAverageMonthlySalary: city.averageMonthlySalary,
      baseTier: baseTier,
      medicalRate: medicalRate,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('identity', _identity.name);
      await prefs.setDouble('flex_income', monthlyIncome);
      await prefs.setString('flex_city', cityKey);
      await prefs.setDouble('flex_tier', baseTier);
      if (medicalRate != null) {
        await prefs.setDouble('flex_medical_rate', medicalRate);
      } else {
        await prefs.remove('flex_medical_rate');
      }
    } catch (e) {
      debugPrint('灵活就业画像保存失败（不影响计算）: $e');
    }
    notifyListeners();
  }

  /// 保存城乡居民画像。
  Future<void> saveResidentInput({
    double pensionAnnual = 0,
    String? pensionTierNote,
  }) async {
    _identity = InsuranceIdentity.resident;
    _salaryBreakdown = null;
    _flexibleBreakdown = null;
    _residentBreakdown = NonEmployeeCalculator.resident(
      pensionAnnual: pensionAnnual,
      pensionTierNote: pensionTierNote,
    );
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('identity', _identity.name);
      await prefs.setDouble('resident_pension', pensionAnnual);
      if (pensionTierNote != null) {
        await prefs.setString('resident_tier_note', pensionTierNote);
      }
    } catch (e) {
      debugPrint('居民画像保存失败（不影响计算）: $e');
    }
    notifyListeners();
  }

  /// 恢复身份画像（在工资画像加载之后调用）。
  Future<void> loadInsuranceIdentity() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('identity');
      if (raw == null) return;
      final identity = InsuranceIdentity.values.firstWhere(
        (i) => i.name == raw,
        orElse: () => InsuranceIdentity.employee,
      );
      switch (identity) {
        case InsuranceIdentity.employee:
          return;
        case InsuranceIdentity.flexibleEmployment:
          final income = prefs.getDouble('flex_income');
          final cityKey = prefs.getString('flex_city');
          if (income == null || cityKey == null) return;
          _identity = identity;
          _salaryBreakdown = null;
          _flexibleBreakdown = NonEmployeeCalculator.flexibleEmployment(
            monthlyIncome: income,
            cityAverageMonthlySalary:
                CityProfile.byKey(cityKey).averageMonthlySalary,
            baseTier: prefs.getDouble('flex_tier') ?? 1.0,
            medicalRate: prefs.getDouble('flex_medical_rate'),
          );
        case InsuranceIdentity.resident:
          _identity = identity;
          _salaryBreakdown = null;
          _residentBreakdown = NonEmployeeCalculator.resident(
            pensionAnnual: prefs.getDouble('resident_pension') ?? 0,
            pensionTierNote: prefs.getString('resident_tier_note'),
          );
      }
    } catch (e) {
      debugPrint('参保身份读取失败: $e');
    }
  }

  // ---- V3：统一台账（纳税足迹的唯一取数入口）----

  /// 汇总当前所有数据源的税务台账。
  ///
  /// 三个来源分别标注证据等级：
  /// - 发票记录 → [TaxEvidence.invoiceFace]（票面真值）
  /// - 工资画像 + 直接税申报 → [TaxEvidence.userDeclared]
  /// - 账单估算 → [TaxEvidence.estimated]（只在内存里，不写库）
  ///
  /// [year] 不为空时按自然年过滤。
  TaxLedgerSummary buildTaxLedger({int? year}) {
    final entries = <TaxLedgerEntry>[
      ...TaxLedger.fromRecords(_taxRecords, year: year),
      ..._directTaxEntries.isEmpty
          ? const <TaxLedgerEntry>[]
          : TaxLedger.fromDirectTax(_directTaxEntries, year: year),
      ..._salaryBreakdown == null
          ? const <TaxLedgerEntry>[]
          : TaxLedger.fromSalary(_salaryBreakdown!, year: year),
      // 非单位职工身份：灵活就业 / 城乡居民（与工资侧互斥，由用户选择）
      ..._flexibleBreakdown == null
          ? const <TaxLedgerEntry>[]
          : TaxLedger.fromFlexibleEmployment(_flexibleBreakdown!, year: year),
      ..._residentBreakdown == null
          ? const <TaxLedgerEntry>[]
          : TaxLedger.fromResident(_residentBreakdown!, year: year),
    ];

    final bill = _billSummary;
    if (bill != null) {
      // 账单估算取区间中点作为单条估算条目，并明确标注"估算"。
      // 不把 low 和 high 都塞进台账（那会让总额重复计一次）。
      final midCents = TaxLedger.yuanToCents(
          (bill.estimatedTaxLow + bill.estimatedTaxHigh) / 2);
      entries.addAll(TaxLedger.fromEstimate(
        kind: TaxKind.vat,
        amountCents: midCents,
        label: '账单估算（区间中点）',
        source: '¥${bill.estimatedTaxLow.toStringAsFixed(0)} ~ '
            '¥${bill.estimatedTaxHigh.toStringAsFixed(0)}，覆盖率 '
            '${(bill.coverage * 100).toStringAsFixed(0)}%',
      ));
    }

    return TaxLedger.summarize(entries, year: year);
  }

  /// 为已落库的发票记录标注商户名/品类。
  /// 二维码不含商户信息，由用户补录（V2 众包税率库的结构化数据源）。
  Future<void> annotateInvoiceMerchant(
      int recordId, String merchantName) async {
    final name = merchantName.trim();
    if (name.isEmpty) return;

    final matches = _taxRecords.where((r) => r.id == recordId);
    if (matches.isEmpty) return;
    final old = matches.first;

    final updated = TaxRecord(
      id: old.id,
      totalAmount: old.totalAmount,
      rate: old.rate,
      vatAmount: old.vatAmount,
      consumptionTaxAmount: old.consumptionTaxAmount,
      surchargeAmount: old.surchargeAmount,
      netAmount: old.netAmount,
      dateTime: old.dateTime,
      merchantName: name,
      taxId: old.taxId,
      transactionId: old.transactionId,
      userNote: old.userNote,
      source: old.source,
      status: old.status,
      confidence: old.confidence,
      clarificationQuestions: old.clarificationQuestions,
      clarificationOptions: old.clarificationOptions,
      imagePath: old.imagePath,
      invoicePath: old.invoicePath,
    );
    await _db.updateRecord(updated);
    await _loadData();
    notifyListeners();
  }

  DateTime _parseInvoiceDate(String date) {
    final clean = date.replaceAll('-', '').replaceAll('/', '');
    if (clean.length >= 8) {
      final parsed = DateTime.tryParse(
          '${clean.substring(0, 4)}-${clean.substring(4, 6)}-${clean.substring(6, 8)}');
      if (parsed != null) return parsed;
    }
    return DateTime.now();
  }

  /// Web/桌面端：上传的电子发票文本解析并落库。
  Future<TaxRecord?> addInvoiceFromText(String text) async {
    final result = InvoicePdfParser().parseText(text);
    if (result == null) return null;

    final totalAmount = result.amount;
    final record = TaxRecord(
      totalAmount: totalAmount,
      rate: totalAmount == 0 ? 0 : result.tax / totalAmount,
      // 电子发票文本只带增值税；消费税/附加税不入估
      vatAmount: result.tax,
      netAmount: result.amount - result.tax,
      dateTime: DateTime.now(),
      merchantName: result.merchantName,
      source: RecordSource.invoicePdf,
      status: RecordStatus.confirmed,
      confidence: 1.0,
    );
    await _db.insertRecord(record);
    await _loadData();
    notifyListeners();
    return record;
  }

  @override
  void dispose() {
    _networkStatusSubscription?.cancel();
    _networkStatusSubscription = null;
    super.dispose();
  }
}

class _TimelineEntry {
  final Transaction? transaction;
  final TaxRecord? taxRecord;
  final DateTime dateTime;
  final bool isTransaction;

  _TimelineEntry.transaction(this.transaction)
      : taxRecord = null,
        dateTime = transaction!.dateTime,
        isTransaction = true;

  _TimelineEntry.taxRecord(this.taxRecord)
      : transaction = null,
        dateTime = taxRecord!.dateTime,
        isTransaction = false;
}
