import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'api/models.dart';
import 'api/database_service.dart';
import 'api/llm_service.dart';
import 'api/message_processor.dart';
import 'api/account_service.dart';
import 'api/network_checker.dart';
import 'api/policy_service.dart';
import 'api/llm_config.dart';
import 'api/invoice_parser_coordinator.dart';
import 'api/invoice_llm_parser.dart';
import 'api/image_ocr_service.dart';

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

  int _selectedNavIndex = 0;
  bool _isDarkMode = false;
  List<TimelineItem> _timelineItems = [];
  List<Transaction> _transactions = [];
  List<TaxRecord> _taxRecords = [];
  List<Account> _accounts = [];
  bool _isOffline = false;
  String? _lastUserInput;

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
      data.writeln('时间,金额,商户,税额,税率');
      for (final r in _taxRecords) {
        data.writeln(
            '${r.dateTime},${r.totalAmount},${r.merchantName},${r.vatAmount},${r.rate}');
      }
      return data.toString();
    } catch (e) {
      return null;
    }
  }

  double get comprehensiveTaxRate {
    final totalTax = _taxRecords.fold<double>(0, (s, r) => s + r.vatAmount);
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

  double get monthlyTax {
    final now = DateTime.now();
    return _taxRecords
        .where(
            (r) => r.dateTime.year == now.year && r.dateTime.month == now.month)
        .fold<double>(0, (s, r) => s + r.vatAmount);
  }

  AppViewModel() {
    _init();
  }

  Future<void> _init() async {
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
    _network.onStatusChange.listen((online) {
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
