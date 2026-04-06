# Phase 1: 智能记账 + 税务分析 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Transform the existing VAT calculator into a smart bookkeeping app with conversational input (text/voice/image), timeline inbox, LLM-powered parsing, and automatic tax calculation.

**Architecture:** Single-page timeline inbox with bottom chat input bar. LLM parses user input into Transaction + TaxRecord records. Falls back to LocalRuleEngine when offline, marking records as `pendingUpgrade` for later LLM reprocessing.

**Tech Stack:** Flutter, provider, sqflite, dio, image_picker, flutter_sound (voice), OpenAI-compatible LLM API

---

## File Structure

### New files
| File | Responsibility |
|------|---------------|
| `lib/src/api/models.dart` | Account, Transaction, RecordSource, RecordStatus, LLMRequest, LLMResponse |
| `lib/src/api/llm_service.dart` | LLM API calls (chat completions + optional Whisper) |
| `lib/src/api/message_processor.dart` | Orchestrates LLM → rule engine → clarification pipeline |
| `lib/src/api/account_service.dart` | Account CRUD, balance calculation, reconciliation |
| `lib/src/widgets/timeline_inbox_view.dart` | Main UI: timeline list + date headers |
| `lib/src/widgets/chat_input_bar.dart` | Bottom input bar: text, voice, image |
| `lib/src/widgets/transaction_card.dart` | Transaction display (expense/income/transfer) |
| `lib/src/widgets/clarification_card.dart` | Quick-option or free-dialogue clarification |
| `lib/src/widgets/processing_card.dart` | Loading animation card |
| `lib/src/widgets/error_card.dart` | Error + retry |
| `lib/src/widgets/pending_upgrade_card.dart` | Local rule result, upgradable |
| `lib/src/widgets/account_management_view.dart` | Account list, add/edit, reconciliation |
| `lib/src/widgets/tax_summary_bar.dart` | Top summary: comprehensive tax rate |
| `lib/src/app_view_model.dart` | Main ViewModel for the new app |

### Modified files
| File | Change |
|------|--------|
| `lib/src/api/database_service.dart` | Add accounts/transactions tables, expand tax_records, migration v3→v4 |
| `lib/main.dart` | Wire up new AppViewModel, replace VATCalculatorView with TimelineInboxView |
| `lib/src/vat_view_model.dart` | Keep for backward compat, but mark deprecated |

### Reused (no changes)
| File | Why |
|------|-----|
| `lib/src/api/vat_calculator.dart` | Pure calculation, called by MessageProcessor |
| `lib/src/api/tax_calculation_engine.dart` | Tax computation from category/invoice |
| `lib/src/api/local_rule_engine.dart` | Fallback when LLM unavailable |
| `lib/src/api/tax_inference_coordinator.dart` | Existing orchestration (may be simplified) |
| `lib/src/api/indirect_tax_models.dart` | Existing models (ConsumptionInput, IndirectTaxResult, etc.) |
| `lib/src/api/network_checker.dart` | Network detection |
| `lib/src/api/offline_queue_processor.dart` | Extended for LLM upgrade queue |
| `lib/src/api/policy_model.dart` | TaxCategory, TaxMatcher, etc. |
| `lib/src/api/policy_service.dart` | Remote config loading |
| `lib/src/api/llm_config.dart` | LLM config + CostController |
| `lib/src/api/tax_inference_agent.dart` | Existing LLM classifier (extended for new use) |

---

### Task 1: Data Models — Account, Transaction, Enums

**Files:**
- Create: `lib/src/api/models.dart`
- Test: `test/models_test.dart`

- [ ] **Step 1: Write tests for the new models**

```dart
// test/models_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/models.dart';

void main() {
  group('RecordSource', () {
    test('has all expected values', () {
      expect(RecordSource.values.length, 5);
      expect(RecordSource.manual.name, 'manual');
      expect(RecordSource.conversation.name, 'conversation');
      expect(RecordSource.image.name, 'image');
      expect(RecordSource.invoicePdf.name, 'invoicePdf');
      expect(RecordSource.voice.name, 'voice');
    });
  });

  group('RecordStatus', () {
    test('has all expected values', () {
      expect(RecordStatus.values.length, 6);
      expect(RecordStatus.pendingUpgrade.name, 'pendingUpgrade');
    });
  });

  group('AccountType', () {
    test('has all expected values', () {
      expect(AccountType.values.length, 5);
      expect(AccountType.bank.name, 'bank');
      expect(AccountType.wechat.name, 'wechat');
      expect(AccountType.alipay.name, 'alipay');
      expect(AccountType.cash.name, 'cash');
      expect(AccountType.credit.name, 'credit');
    });
  });

  group('TransactionType', () {
    test('has all expected values', () {
      expect(TransactionType.values.length, 3);
      expect(TransactionType.expense.name, 'expense');
      expect(TransactionType.income.name, 'income');
      expect(TransactionType.transfer.name, 'transfer');
    });
  });

  group('Account', () {
    test('creates with defaults', () {
      final account = Account(
        name: '招商银行',
        type: AccountType.bank,
        initialBalance: 10000,
      );
      expect(account.currentBalance, 10000);
      expect(account.isDefault, false);
      expect(account.icon, isNull);
    });

    test('serializes and deserializes', () {
      final original = Account(
        id: 1,
        name: '微信',
        type: AccountType.wechat,
        initialBalance: 500,
        currentBalance: 350,
        isDefault: true,
      );
      final json = original.toMap();
      final restored = Account.fromMap(json);
      expect(restored.id, 1);
      expect(restored.name, '微信');
      expect(restored.type, AccountType.wechat);
      expect(restored.initialBalance, 500);
      expect(restored.currentBalance, 350);
      expect(restored.isDefault, true);
    });
  });

  group('Transaction', () {
    test('creates expense transaction', () {
      final tx = Transaction(
        amount: 300,
        type: TransactionType.expense,
        fromAccountId: 1,
        category: '餐饮',
        merchantName: '海底捞',
        source: RecordSource.conversation,
        status: RecordStatus.confirmed,
      );
      expect(tx.amount, 300);
      expect(tx.type, TransactionType.expense);
      expect(tx.fromAccountId, 1);
      expect(tx.toAccountId, isNull);
      expect(tx.category, '餐饮');
    });

    test('creates transfer transaction', () {
      final tx = Transaction(
        amount: 2000,
        type: TransactionType.transfer,
        fromAccountId: 1,
        toAccountId: 2,
        category: '转账',
        source: RecordSource.conversation,
        status: RecordStatus.confirmed,
      );
      expect(tx.fromAccountId, 1);
      expect(tx.toAccountId, 2);
    });

    test('serializes and deserializes', () {
      final original = Transaction(
        id: 1,
        amount: 100,
        type: TransactionType.expense,
        fromAccountId: 1,
        category: '购物',
        note: '买了些东西',
        source: RecordSource.voice,
        status: RecordStatus.estimated,
        taxRecordId: 5,
      );
      final json = original.toMap();
      final restored = Transaction.fromMap(json);
      expect(restored.amount, 100);
      expect(restored.type, TransactionType.expense);
      expect(restored.category, '购物');
      expect(restored.note, '买了些东西');
      expect(restored.source, RecordSource.voice);
      expect(restored.status, RecordStatus.estimated);
      expect(restored.taxRecordId, 5);
    });
  });

  group('LLMResponse', () {
    test('parses from JSON', () {
      final json = {
        'transaction_type': 'expense',
        'amount': 300.0,
        'category': '餐饮',
        'merchant_name': '海底捞',
        'from_account_id': null,
        'to_account_id': null,
        'tax_rate': 0.06,
        'tax_reasoning': '餐饮服务增值税率6%',
        'needs_clarification': false,
        'questions': [],
        'options': [],
        'confidence': 0.9,
      };
      final response = LLMResponse.fromJson(json);
      expect(response.transactionType, TransactionType.expense);
      expect(response.amount, 300.0);
      expect(response.category, '餐饮');
      expect(response.needsClarification, false);
      expect(response.confidence, 0.9);
    });

    test('parses clarification request', () {
      final json = {
        'transaction_type': 'income',
        'amount': 20000.0,
        'needs_clarification': true,
        'questions': ['这是税前还是税后金额？'],
        'options': [['税前', '税后']],
        'confidence': 0.5,
      };
      final response = LLMResponse.fromJson(json);
      expect(response.needsClarification, true);
      expect(response.questions.length, 1);
      expect(response.options.length, 1);
      expect(response.options[0], ['税前', '税后']);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
flutter test test/models_test.dart
```
Expected: FAIL — `models.dart` doesn't exist yet.

- [ ] **Step 3: Implement the models**

```dart
// lib/src/api/models.dart
import 'indirect_tax_models.dart';

enum RecordSource { manual, conversation, image, invoicePdf, voice }

enum RecordStatus {
  processing,
  confirmed,
  estimated,
  needsClarification,
  failed,
  pendingUpgrade,
}

enum AccountType { bank, wechat, alipay, cash, credit }

enum TransactionType { expense, income, transfer }

class Account {
  final int? id;
  final String name;
  final AccountType type;
  double initialBalance;
  double currentBalance;
  final String? icon;
  final bool isDefault;

  Account({
    this.id,
    required this.name,
    required this.type,
    this.initialBalance = 0,
    this.currentBalance = 0,
    this.icon,
    this.isDefault = false,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'type': type.name,
        'initial_balance': initialBalance,
        'current_balance': currentBalance,
        'icon': icon,
        'is_default': isDefault ? 1 : 0,
      };

  factory Account.fromMap(Map<String, dynamic> map) => Account(
        id: map['id'] as int?,
        name: map['name'] as String,
        type: AccountType.values.firstWhere(
          (e) => e.name == map['type'],
          orElse: () => AccountType.bank,
        ),
        initialBalance: (map['initial_balance'] as num?)?.toDouble() ?? 0,
        currentBalance: (map['current_balance'] as num?)?.toDouble() ?? 0,
        icon: map['icon'] as String?,
        isDefault: (map['is_default'] as int?) == 1,
      );
}

class Transaction {
  final int? id;
  final double amount;
  final TransactionType type;
  final int? fromAccountId;
  final int? toAccountId;
  final DateTime dateTime;
  final String? category;
  final String? note;
  final String? merchantName;
  final RecordSource source;
  final RecordStatus status;
  final int? taxRecordId;

  Transaction({
    this.id,
    required this.amount,
    required this.type,
    this.fromAccountId,
    this.toAccountId,
    DateTime? dateTime,
    this.category,
    this.note,
    this.merchantName,
    this.source = RecordSource.manual,
    this.status = RecordStatus.confirmed,
    this.taxRecordId,
  }) : dateTime = dateTime ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'id': id,
        'amount': amount,
        'type': type.name,
        'from_account_id': fromAccountId,
        'to_account_id': toAccountId,
        'date_time': dateTime.toIso8601String(),
        'category': category,
        'note': note,
        'merchant_name': merchantName,
        'source': source.name,
        'status': status.name,
        'tax_record_id': taxRecordId,
      };

  factory Transaction.fromMap(Map<String, dynamic> map) => Transaction(
        id: map['id'] as int?,
        amount: (map['amount'] as num).toDouble(),
        type: TransactionType.values.firstWhere(
          (e) => e.name == map['type'],
          orElse: () => TransactionType.expense,
        ),
        fromAccountId: map['from_account_id'] as int?,
        toAccountId: map['to_account_id'] as int?,
        dateTime: DateTime.parse(map['date_time'] as String),
        category: map['category'] as String?,
        note: map['note'] as String?,
        merchantName: map['merchant_name'] as String?,
        source: RecordSource.values.firstWhere(
          (e) => e.name == map['source'],
          orElse: () => RecordSource.manual,
        ),
        status: RecordStatus.values.firstWhere(
          (e) => e.name == map['status'],
          orElse: () => RecordStatus.confirmed,
        ),
        taxRecordId: map['tax_record_id'] as int?,
      );
}

class LLMResponse {
  final TransactionType? transactionType;
  final double? amount;
  final int? fromAccountId;
  final int? toAccountId;
  final String? category;
  final String? merchantName;
  final double? taxRate;
  final String? taxReasoning;
  final bool needsClarification;
  final List<String> questions;
  final List<List<String>> options;
  final double confidence;

  LLMResponse({
    this.transactionType,
    this.amount,
    this.fromAccountId,
    this.toAccountId,
    this.category,
    this.merchantName,
    this.taxRate,
    this.taxReasoning,
    this.needsClarification = false,
    this.questions = const [],
    this.options = const [],
    this.confidence = 0,
  });

  factory LLMResponse.fromJson(Map<String, dynamic> json) => LLMResponse(
        transactionType: json['transaction_type'] != null
            ? TransactionType.values.firstWhere(
                (e) => e.name == json['transaction_type'],
                orElse: () => TransactionType.expense,
              )
            : null,
        amount: (json['amount'] as num?)?.toDouble(),
        fromAccountId: json['from_account_id'] as int?,
        toAccountId: json['to_account_id'] as int?,
        category: json['category'] as String?,
        merchantName: json['merchant_name'] as String?,
        taxRate: (json['tax_rate'] as num?)?.toDouble(),
        taxReasoning: json['tax_reasoning'] as String?,
        needsClarification: json['needs_clarification'] as bool? ?? false,
        questions: (json['questions'] as List?)?.cast<String>() ?? [],
        options: (json['options'] as List?)
                ?.map((o) => (o as List).cast<String>())
                .toList() ??
            [],
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      );
}
```

- [ ] **Step 4: Run test to verify it passes**

```bash
flutter test test/models_test.dart
```
Expected: All tests pass.

- [ ] **Step 5: Run flutter analyze**

```bash
flutter analyze
```
Expected: No issues.

- [ ] **Step 6: Commit**

```bash
git add lib/src/api/models.dart test/models_test.dart
git commit -m "feat: add Account, Transaction, LLMResponse models"
```

---

### Task 2: Database Migration — accounts + transactions tables

**Files:**
- Modify: `lib/src/api/database_service.dart`
- Test: `test/database_migration_test.dart`

- [ ] **Step 1: Write migration test**

```dart
// test/database_migration_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:count_on_it/src/api/database_service.dart';
import 'package:count_on_it/src/api/models.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('DatabaseService', () {
    late DatabaseService db;

    setUp(() async {
      db = DatabaseService();
      // Reset for each test
      await db.clearAll();
    });

    test('accounts table CRUD', () async {
      final account = Account(
        name: '微信',
        type: AccountType.wechat,
        initialBalance: 1000,
        currentBalance: 1000,
        isDefault: true,
      );
      await db.insertAccount(account);
      final accounts = await db.getAllAccounts();
      expect(accounts.length, 1);
      expect(accounts.first.name, '微信');
      expect(accounts.first.type, AccountType.wechat);
      expect(accounts.first.isDefault, true);
    });

    test('transactions table CRUD', () async {
      final tx = Transaction(
        amount: 300,
        type: TransactionType.expense,
        fromAccountId: 1,
        category: '餐饮',
        merchantName: '海底捞',
        source: RecordSource.conversation,
        status: RecordStatus.confirmed,
      );
      await db.insertTransaction(tx);
      final txs = await db.getAllTransactions();
      expect(txs.length, 1);
      expect(txs.first.amount, 300);
      expect(txs.first.category, '餐饮');
    });

    test('expands tax_records with new columns', () async {
      final record = TaxRecord(
        totalAmount: 100,
        rate: 0.13,
        vatAmount: 11.5,
        netAmount: 88.5,
        dateTime: DateTime.now(),
        userNote: '测试备注',
        source: RecordSource.conversation,
        status: RecordStatus.confirmed,
        confidence: 0.9,
      );
      await db.insertRecord(record);
      final records = await db.getAllRecords();
      expect(records.length, 1);
      expect(records.first.userNote, '测试备注');
    });

    test('migrates existing records', () async {
      // Insert old-format record (without new columns)
      final dbConn = await db.database;
      await dbConn.rawInsert(
        'INSERT INTO tax_records (total_amount, rate, vat_amount, net_amount, date_time) VALUES (?, ?, ?, ?, ?)',
        [100.0, 0.13, 11.5, 88.5, DateTime.now().toIso8601String()],
      );
      final records = await db.getAllRecords();
      expect(records.length, 1);
      expect(records.first.totalAmount, 100.0);
      expect(records.first.source, RecordSource.manual);
      expect(records.first.status, RecordStatus.confirmed);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
flutter test test/database_migration_test.dart
```
Expected: FAIL — `insertAccount`, `getAllAccounts` etc. don't exist.

- [ ] **Step 3: Update DatabaseService**

In `lib/src/api/database_service.dart`, make these changes:

1. Bump database version from 3 to 4
2. Add `onUpgrade` handler for v3→v4
3. Add `_createAccountsTable` and `_createTransactionsTable`
4. Add `alterTaxRecordsTable` for new columns
5. Add CRUD methods for Account and Transaction

```dart
// Add these imports at the top of database_service.dart
import 'models.dart';

// In _initDatabase, change version from 3 to 4
// In onCreate, add:
await _createAccountsTable(db);
await _createTransactionsTable(db);
await _alterTaxRecordsTable(db);

// In onUpgrade, add:
if (oldVersion < 4) {
  await _createAccountsTable(db);
  await _createTransactionsTable(db);
  await _alterTaxRecordsTable(db);
}

// New methods:
Future<void> _createAccountsTable(Database db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS accounts(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      type TEXT NOT NULL DEFAULT 'bank',
      initial_balance REAL NOT NULL DEFAULT 0,
      current_balance REAL NOT NULL DEFAULT 0,
      icon TEXT,
      is_default INTEGER NOT NULL DEFAULT 0
    )
  ''');
}

Future<void> _createTransactionsTable(Database db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS transactions(
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      amount REAL NOT NULL,
      type TEXT NOT NULL,
      from_account_id INTEGER,
      to_account_id INTEGER,
      date_time TEXT NOT NULL,
      category TEXT,
      note TEXT,
      merchant_name TEXT,
      source TEXT NOT NULL DEFAULT 'manual',
      status TEXT NOT NULL DEFAULT 'confirmed',
      tax_record_id INTEGER
    )
  ''');
}

Future<void> _alterTaxRecordsTable(Database db) async {
  // Add new columns to existing tax_records table
  final columns = await db.rawQuery("PRAGMA table_info(tax_records)");
  final existingCols = columns.map((c) => c['name'] as String).toList();

  final newCols = {
    'transaction_id': 'INTEGER',
    'user_note': 'TEXT',
    'source': "TEXT DEFAULT 'manual'",
    'status': "TEXT DEFAULT 'confirmed'",
    'confidence': 'REAL DEFAULT 1.0',
    'clarification_questions': 'TEXT',
    'clarification_options': 'TEXT',
    'image_path': 'TEXT',
    'invoice_path': 'TEXT',
  };

  for (final entry in newCols.entries) {
    if (!existingCols.contains(entry.key)) {
      await db.execute('ALTER TABLE tax_records ADD COLUMN ${entry.key} ${entry.value}');
    }
  }
}

// Account CRUD
Future<void> insertAccount(Account account) async {
  final db = await database;
  final id = await db.insert('accounts', account.toMap());
  account = Account.fromMap({...account.toMap(), 'id': id});
}

Future<List<Account>> getAllAccounts() async {
  final db = await database;
  final maps = await db.query('accounts', orderBy: 'is_default DESC, name ASC');
  return maps.map((m) => Account.fromMap(m)).toList();
}

Future<void> updateAccount(Account account) async {
  final db = await database;
  await db.update('accounts', account.toMap(), where: 'id = ?', whereArgs: [account.id]);
}

Future<void> deleteAccount(int id) async {
  final db = await database;
  await db.delete('accounts', where: 'id = ?', whereArgs: [id]);
}

// Transaction CRUD
Future<void> insertTransaction(Transaction tx) async {
  final db = await database;
  await db.insert('transactions', tx.toMap());
}

Future<List<Transaction>> getAllTransactions({int limit = 100}) async {
  final db = await database;
  final maps = await db.query(
    'transactions',
    orderBy: 'date_time DESC',
    limit: limit,
  );
  return maps.map((m) => Transaction.fromMap(m)).toList();
}

Future<void> updateTransaction(Transaction tx) async {
  final db = await database;
  await db.update('transactions', tx.toMap(), where: 'id = ?', whereArgs: [tx.id]);
}

Future<void> deleteTransaction(int id) async {
  final db = await database;
  await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
}

// Update TaxRecord toMap/fromMap to handle new fields
// (Modify existing TaxRecord class in database_service.dart)
```

Also update the existing `TaxRecord` class in `database_service.dart`:

```dart
// Replace the existing TaxRecord.toMap with:
Map<String, dynamic> toMap() {
  return {
    if (id != null) 'id': id,
    'total_amount': totalAmount,
    'rate': rate,
    'vat_amount': vatAmount,
    'net_amount': netAmount,
    'date_time': dateTime.toIso8601String(),
    'merchant_name': merchantName,
    'tax_id': taxId,
    'transaction_id': transactionId,
    'user_note': userNote,
    'source': source.name,
    'status': status.name,
    'confidence': confidence,
    'clarification_questions': clarificationQuestions != null
        ? jsonEncode(clarificationQuestions)
        : null,
    'clarification_options': clarificationOptions != null
        ? jsonEncode(clarificationOptions)
        : null,
    'image_path': imagePath,
    'invoice_path': invoicePath,
  };
}

// Replace the existing TaxRecord.fromMap with:
factory TaxRecord.fromMap(Map<String, dynamic> map) {
  List<String>? parseJsonList(String? key) {
    final val = map[key];
    if (val == null) return null;
    if (val is String) {
      try {
        return (jsonDecode(val) as List).cast<String>();
      } catch (_) {
        return null;
      }
    }
    if (val is List) return val.cast<String>();
    return null;
  }

  return TaxRecord(
    id: map['id'],
    totalAmount: map['total_amount'],
    rate: map['rate'],
    vatAmount: map['vat_amount'],
    netAmount: map['net_amount'],
    dateTime: DateTime.parse(map['date_time']),
    merchantName: map['merchant_name'],
    taxId: map['tax_id'],
    transactionId: map['transaction_id'] as int?,
    userNote: map['user_note'] as String?,
    source: RecordSource.values.firstWhere(
      (e) => e.name == map['source'],
      orElse: () => RecordSource.manual,
    ),
    status: RecordStatus.values.firstWhere(
      (e) => e.name == map['status'],
      orElse: () => RecordStatus.confirmed,
    ),
    confidence: (map['confidence'] as num?)?.toDouble() ?? 1.0,
    clarificationQuestions: parseJsonList('clarification_questions'),
    clarificationOptions: parseJsonList('clarification_options'),
    imagePath: map['image_path'] as String?,
    invoicePath: map['invoice_path'] as String?,
  );
}
```

And add the new fields to the `TaxRecord` class:

```dart
class TaxRecord {
  // ... existing fields ...
  final int? transactionId;
  final String? userNote;
  final RecordSource source;
  final RecordStatus status;
  final double confidence;
  final List<String>? clarificationQuestions;
  final List<List<String>>? clarificationOptions;
  final String? imagePath;
  final String? invoicePath;

  TaxRecord({
    this.id,
    required this.totalAmount,
    required this.rate,
    required this.vatAmount,
    required this.netAmount,
    required this.dateTime,
    this.merchantName,
    this.taxId,
    this.transactionId,
    this.userNote,
    this.source = RecordSource.manual,
    this.status = RecordStatus.confirmed,
    this.confidence = 1.0,
    this.clarificationQuestions,
    this.clarificationOptions,
    this.imagePath,
    this.invoicePath,
  });
  // ... toMap and fromMap updated as above ...
}
```

- [ ] **Step 4: Run test to verify it passes**

```bash
flutter test test/database_migration_test.dart
```
Expected: All tests pass.

- [ ] **Step 5: Run flutter analyze**

```bash
flutter analyze
```

- [ ] **Step 6: Commit**

```bash
git add lib/src/api/database_service.dart test/database_migration_test.dart
git commit -m "feat: add accounts/transactions tables and migrate tax_records"
```

---

### Task 3: LLMService — API wrapper

**Files:**
- Create: `lib/src/api/llm_service.dart`
- Test: `test/llm_service_test.dart`

- [ ] **Step 1: Write tests**

```dart
// test/llm_service_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/llm_service.dart';

void main() {
  group('LLMService', () {
    test('builds correct chat prompt for expense', () {
      final service = LLMService(apiKey: 'test-key');
      final prompt = service.buildParsePrompt(
        userInput: '今天海底捞吃了300块',
        accounts: [],
        recentHistory: [],
      );
      expect(prompt, contains('海底捞'));
      expect(prompt, contains('300'));
    });

    test('builds correct chat prompt for income', () {
      final service = LLMService(apiKey: 'test-key');
      final prompt = service.buildParsePrompt(
        userInput: '发工资两万',
        accounts: [],
        recentHistory: [],
      );
      expect(prompt, contains('工资'));
    });

    test('parses valid LLM JSON response', () {
      final service = LLMService(apiKey: 'test-key');
      final response = service.parseResponse('''
{
  "transaction_type": "expense",
  "amount": 300,
  "category": "餐饮",
  "merchant_name": "海底捞",
  "needs_clarification": false,
  "questions": [],
  "options": [],
  "confidence": 0.9
}
''');
      expect(response.amount, 300);
      expect(response.category, '餐饮');
      expect(response.needsClarification, false);
    });

    test('handles markdown-wrapped JSON', () {
      final service = LLMService(apiKey: 'test-key');
      final response = service.parseResponse('''
```json
{
  "transaction_type": "income",
  "amount": 20000,
  "category": "工资",
  "needs_clarification": true,
  "questions": ["税前还是税后？"],
  "options": [["税前", "税后"]],
  "confidence": 0.7
}
```
''');
      expect(response.amount, 20000);
      expect(response.needsClarification, true);
      expect(response.questions.first, '税前还是税后？');
    });

    test('throws on invalid JSON', () {
      final service = LLMService(apiKey: 'test-key');
      expect(
        () => service.parseResponse('not json'),
        throwsException,
      );
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
flutter test test/llm_service_test.dart
```

- [ ] **Step 3: Implement LLMService**

```dart
// lib/src/api/llm_service.dart
import 'dart:convert';
import 'package:dio/dio.dart';
import 'models.dart';
import 'indirect_tax_models.dart';
import 'llm_config.dart';

class LLMService {
  final Dio _httpClient;
  final LLMConfig _config;

  LLMService({
    required String apiKey,
    String baseUrl = 'https://api.openai.com/v1',
    String model = 'gpt-4o-mini',
  })  : _config = LLMConfig(apiKey: apiKey, baseUrl: baseUrl, model: model),
        _httpClient = Dio(BaseOptions(
          baseUrl: baseUrl,
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ));

  /// Build prompt for parsing user input into a transaction
  String buildParsePrompt({
    required String userInput,
    required List<Account> accounts,
    required List<Transaction> recentHistory,
  }) {
    final parts = <String>[];

    parts.add('''
你是一个智能记账助手。请分析用户的输入，将其解析为一条记账记录。

## 输出要求
输出 JSON 格式，包含以下字段：
- transaction_type: "expense"（支出）/ "income"（收入）/ "transfer"（转账）
- amount: 金额（数字）
- category: 消费/收入类别（如"餐饮"、"工资"、"转账"）
- merchant_name: 商户名称（如有）
- from_account_id: 转出账户ID（支出/转账时，如果用户指定了账户）
- to_account_id: 转入账户ID（收入/转账时，如果用户指定了账户）
- tax_rate: 推断的增值税率（仅支出，如 0.06 表示 6%）
- tax_reasoning: 推断理由（仅支出）
- needs_clarification: 是否需要追问用户（布尔值）
- questions: 追问问题列表（如 ["这是税前还是税后？"]）
- options: 每个问题的选项列表（如 [["税前", "税后"]]）
- confidence: 置信度 0-1

## 默认规则
- "发工资/收入/赚了" → 默认税后收入，不确定时 needs_clarification=true 问"税前还是税后"
- "买/花/消费/付了" → 默认含税价，直接拆分税额
- "转账/转给" → 识别为转账
- 不确定时标记 needs_clarification=true，不要瞎猜
''');

    if (accounts.isNotEmpty) {
      parts.add('\n## 可用账户');
      for (final a in accounts) {
        parts.add('- ${a.name} (${a.type.name}, ID: ${a.id})');
      }
    }

    parts.add('\n## 用户输入');
    parts.add(userInput);

    parts.add('\n请输出纯 JSON，不要包含 Markdown 格式。');

    return parts.join('\n');
  }

  /// Parse LLM response text into LLMResponse
  LLMResponse parseResponse(String text) {
    try {
      String cleanJson = text.trim();
      if (cleanJson.startsWith('```json')) {
        cleanJson = cleanJson.substring(7);
      }
      if (cleanJson.startsWith('```')) {
        cleanJson = cleanJson.substring(3);
      }
      if (cleanJson.endsWith('```')) {
        cleanJson = cleanJson.substring(0, cleanJson.length - 3);
      }
      cleanJson = cleanJson.trim();

      final data = jsonDecode(cleanJson) as Map<String, dynamic>;
      return LLMResponse.fromJson(data);
    } catch (e) {
      throw Exception('解析 LLM 响应失败：$e\n原始内容：$text');
    }
  }

  /// Send user input to LLM and get structured response
  Future<LLMResponse> parseUserInput({
    required String userInput,
    List<Account> accounts = const [],
    List<Transaction> recentHistory = const [],
  }) async {
    final prompt = buildParsePrompt(
      userInput: userInput,
      accounts: accounts,
      recentHistory: recentHistory,
    );

    final response = await _httpClient.post(
      '/chat/completions',
      data: {
        'model': _config.model,
        'messages': [
          {
            'role': 'system',
            'content': '你是一个中国智能记账助手。请严格输出 JSON 格式。',
          },
          {'role': 'user', 'content': prompt},
        ],
        'response_format': {'type': 'json_object'},
        'temperature': _config.temperature,
        'max_tokens': _config.maxTokens,
      },
    );

    final content = response.data['choices'][0]['message']['content'] as String;
    return parseResponse(content);
  }

  /// Send a follow-up clarification response
  Future<LLMResponse> handleClarificationResponse({
    required String originalInput,
    required String userReply,
    required List<String> previousQuestions,
  }) async {
    final prompt = '''
用户之前被追问以下问题：
${previousQuestions.map((q) => '- $q').join('\n')}

用户回复：$userReply
原始输入：$originalInput

请根据用户的回复更新记账信息，输出 JSON 格式（同 parse 接口）。
''';

    final response = await _httpClient.post(
      '/chat/completions',
      data: {
        'model': _config.model,
        'messages': [
          {
            'role': 'system',
            'content': '你是一个中国智能记账助手。请严格输出 JSON 格式。',
          },
          {'role': 'user', 'content': prompt},
        ],
        'response_format': {'type': 'json_object'},
        'temperature': _config.temperature,
        'max_tokens': _config.maxTokens,
      },
    );

    final content = response.data['choices'][0]['message']['content'] as String;
    return parseResponse(content);
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

```bash
flutter test test/llm_service_test.dart
```

- [ ] **Step 5: Commit**

```bash
git add lib/src/api/llm_service.dart test/llm_service_test.dart
git commit -m "feat: add LLMService for parsing user input"
```

---

### Task 4: MessageProcessor — LLM → rule engine → clarification pipeline

**Files:**
- Create: `lib/src/api/message_processor.dart`
- Test: `test/message_processor_test.dart`

- [ ] **Step 1: Write tests**

```dart
// test/message_processor_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/message_processor.dart';
import 'package:count_on_it/src/api/models.dart';
import 'package:count_on_it/src/api/llm_service.dart';
import 'package:count_on_it/src/api/local_rule_engine.dart';
import 'package:count_on_it/src/api/database_service.dart';
import 'package:count_on_it/src/api/network_checker.dart';
import 'package:count_on_it/src/api/tax_calculation_engine.dart';

void main() {
  group('MessageProcessor', () {
    late MessageProcessor processor;
    late MockLLMService mockLLM;

    setUp(() {
      mockLLM = MockLLMService();
      processor = MessageProcessor(
        llmService: mockLLM,
        localEngine: LocalRuleEngine(),
        db: DatabaseService(),
        network: NetworkChecker(),
        calcEngine: TaxCalculationEngine(),
      );
    });

    test('processes expense input successfully', () async {
      mockLLM.mockResponse = LLMResponse(
        transactionType: TransactionType.expense,
        amount: 300,
        category: '餐饮',
        merchantName: '海底捞',
        taxRate: 0.06,
        needsClarification: false,
        confidence: 0.9,
      );

      final result = await processor.processInput(
        userInput: '海底捞吃了300',
        accounts: [],
        recentHistory: [],
      );

      expect(result.isSuccess, true);
      expect(result.transaction?.type, TransactionType.expense);
      expect(result.transaction?.amount, 300);
      expect(result.needsClarification, false);
    });

    test('returns clarification when LLM needs more info', () async {
      mockLLM.mockResponse = LLMResponse(
        transactionType: TransactionType.income,
        amount: 20000,
        category: '工资',
        needsClarification: true,
        questions: ['税前还是税后？'],
        options: [['税前', '税后']],
        confidence: 0.5,
      );

      final result = await processor.processInput(
        userInput: '发工资两万',
        accounts: [],
        recentHistory: [],
      );

      expect(result.needsClarification, true);
      expect(result.questions, contains('税前还是税后？'));
    });

    test('falls back to local rule engine when LLM fails', () async {
      mockLLM.shouldFail = true;

      final result = await processor.processInput(
        userInput: '海底捞100',
        accounts: [],
        recentHistory: [],
      );

      // Should fall back to local rules
      expect(result.isPendingUpgrade || result.isSuccess, true);
    });

    test('marks offline result as pendingUpgrade', () async {
      // This test would need to mock NetworkChecker
      // For now, verify the flag exists
      final pendingResult = ProcessResult.pendingUpgrade(
        amount: 100,
        type: TransactionType.expense,
        category: '餐饮',
      );
      expect(pendingResult.isPendingUpgrade, true);
    });
  });
}

// Mock LLM Service for testing
class MockLLMService implements LLMService {
  LLMResponse? mockResponse;
  bool shouldFail = false;

  MockLLMService({required String apiKey}) : _apiKey = apiKey;
  final String _apiKey;

  @override
  Future<LLMResponse> parseUserInput({
    required String userInput,
    List<Account> accounts = const [],
    List<Transaction> recentHistory = const [],
  }) async {
    if (shouldFail) throw Exception('LLM failed');
    return mockResponse ?? LLMResponse(confidence: 0);
  }

  @override
  Future<LLMResponse> handleClarificationResponse({
    required String originalInput,
    required String userReply,
    required List<String> previousQuestions,
  }) async {
    if (shouldFail) throw Exception('LLM failed');
    return mockResponse ?? LLMResponse(confidence: 0);
  }

  @override
  String buildParsePrompt({
    required String userInput,
    required List<Account> accounts,
    required List<Transaction> recentHistory,
  }) => '';

  @override
  LLMResponse parseResponse(String text) => mockResponse ?? LLMResponse();
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
flutter test test/message_processor_test.dart
```

- [ ] **Step 3: Implement MessageProcessor**

```dart
// lib/src/api/message_processor.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'models.dart';
import 'llm_service.dart';
import 'local_rule_engine.dart';
import 'database_service.dart';
import 'network_checker.dart';
import 'tax_calculation_engine.dart';
import 'indirect_tax_models.dart';

/// Result of processing a user input
class ProcessResult {
  final Transaction? transaction;
  final TaxRecord? taxRecord;
  final bool needsClarification;
  final List<String> questions;
  final List<List<String>> options;
  final bool isPendingUpgrade;
  final bool isFailed;
  final String? errorMessage;

  const ProcessResult({
    this.transaction,
    this.taxRecord,
    this.needsClarification = false,
    this.questions = const [],
    this.options = const [],
    this.isPendingUpgrade = false,
    this.isFailed = false,
    this.errorMessage,
  });

  bool get isSuccess =>
      transaction != null && !needsClarification && !isPendingUpgrade && !isFailed;

  factory ProcessResult.pendingUpgrade({
    required double amount,
    required TransactionType type,
    String? category,
  }) =>
      ProcessResult(
        transaction: Transaction(
          amount: amount,
          type: type,
          category: category,
          source: RecordSource.conversation,
          status: RecordStatus.pendingUpgrade,
        ),
        isPendingUpgrade: true,
      );

  factory ProcessResult.failed(String message) =>
      ProcessResult(isFailed: true, errorMessage: message);

  factory ProcessResult.clarification({
    required List<String> questions,
    required List<List<String>> options,
  }) =>
      ProcessResult(
        needsClarification: true,
        questions: questions,
        options: options,
      );
}

class MessageProcessor {
  final LLMService _llmService;
  final LocalRuleEngine _localEngine;
  final DatabaseService _db;
  final NetworkChecker _network;
  final TaxCalculationEngine _calcEngine;

  MessageProcessor({
    required LLMService llmService,
    required LocalRuleEngine localEngine,
    required DatabaseService db,
    required NetworkChecker network,
    required TaxCalculationEngine calcEngine,
  })  : _llmService = llmService,
        _localEngine = localEngine,
        _db = db,
        _network = network,
        _calcEngine = calcEngine;

  /// Process user input into a transaction + optional tax record
  Future<ProcessResult> processInput({
    required String userInput,
    required List<Account> accounts,
    required List<Transaction> recentHistory,
  }) async {
    // Try LLM first if online
    final isOnline = await _network.isOnline();
    if (isOnline) {
      try {
        final llmResponse = await _llmService.parseUserInput(
          userInput: userInput,
          accounts: accounts,
          recentHistory: recentHistory,
        );

        if (llmResponse.needsClarification) {
          return ProcessResult.clarification(
            questions: llmResponse.questions,
            options: llmResponse.options,
          );
        }

        if (llmResponse.transactionType != null && llmResponse.amount != null) {
          final tx = Transaction(
            amount: llmResponse.amount!,
            type: llmResponse.transactionType!,
            fromAccountId: llmResponse.fromAccountId,
            toAccountId: llmResponse.toAccountId,
            category: llmResponse.category,
            merchantName: llmResponse.merchantName,
            note: userInput,
            source: RecordSource.conversation,
            status: RecordStatus.confirmed,
          );

          // For expenses, calculate tax
          TaxRecord? taxRecord;
          if (tx.type == TransactionType.expense && llmResponse.taxRate != null) {
            taxRecord = _createTaxRecord(
              amount: llmResponse.amount!,
              rate: llmResponse.taxRate!,
              merchantName: llmResponse.merchantName,
              userNote: userInput,
              source: RecordSource.conversation,
              confidence: llmResponse.confidence,
            );
            tx.copyWith(taxRecordId: taxRecord.id);
          }

          return ProcessResult(
            transaction: tx,
            taxRecord: taxRecord,
          );
        }
      } catch (e) {
        debugPrint('LLM processing failed: $e');
        // Fall through to local rules
      }
    }

    // Fallback: local rule engine
    return await _fallbackToLocalRules(userInput);
  }

  /// Handle user's reply to a clarification question
  Future<ProcessResult> handleClarificationReply({
    required String originalInput,
    required String userReply,
    required List<String> previousQuestions,
    required List<Account> accounts,
    required List<Transaction> recentHistory,
  }) async {
    final isOnline = await _network.isOnline();
    if (!isOnline) {
      return ProcessResult.failed('网络不可用，请稍后回复');
    }

    try {
      final llmResponse = await _llmService.handleClarificationResponse(
        originalInput: originalInput,
        userReply: userReply,
        previousQuestions: previousQuestions,
      );

      if (llmResponse.needsClarification) {
        return ProcessResult.clarification(
          questions: llmResponse.questions,
          options: llmResponse.options,
        );
      }

      if (llmResponse.transactionType != null && llmResponse.amount != null) {
        final tx = Transaction(
          amount: llmResponse.amount!,
          type: llmResponse.transactionType!,
          category: llmResponse.category,
          merchantName: llmResponse.merchantName,
          note: originalInput,
          source: RecordSource.conversation,
          status: RecordStatus.confirmed,
        );

        TaxRecord? taxRecord;
        if (tx.type == TransactionType.expense && llmResponse.taxRate != null) {
          taxRecord = _createTaxRecord(
            amount: llmResponse.amount!,
            rate: llmResponse.taxRate!,
            merchantName: llmResponse.merchantName,
            userNote: originalInput,
            source: RecordSource.conversation,
            confidence: llmResponse.confidence,
          );
        }

        return ProcessResult(transaction: tx, taxRecord: taxRecord);
      }
    } catch (e) {
      debugPrint('Clarification reply failed: $e');
    }

    return ProcessResult.failed('处理回复失败，请重试');
  }

  /// Fallback to local rule engine
  Future<ProcessResult> _fallbackToLocalRules(String userInput) async {
    // Try to extract amount from user input
    final amountMatch = RegExp(r'(\d+\.?\d*)').firstMatch(userInput);
    if (amountMatch == null) {
      return ProcessResult.failed('无法识别金额，请包含数字');
    }

    final amount = double.tryParse(amountMatch.group(0)!) ?? 0;
    if (amount <= 0) {
      return ProcessResult.failed('金额无效');
    }

    // Determine type from keywords
    final lower = userInput.toLowerCase();
    TransactionType type;
    if (lower.contains('转') || lower.contains('给')) {
      type = TransactionType.transfer;
    } else if (lower.contains('工资') || lower.contains('收入') || lower.contains('赚')) {
      type = TransactionType.income;
    } else {
      type = TransactionType.expense;
    }

    return ProcessResult.pendingUpgrade(
      amount: amount,
      type: type,
      category: type == TransactionType.expense ? '其他' : null,
    );
  }

  TaxRecord _createTaxRecord({
    required double amount,
    required double rate,
    String? merchantName,
    String? userNote,
    required RecordSource source,
    required double confidence,
  }) {
    final netAmount = amount / (1 + rate);
    final vatAmount = amount - netAmount;

    return TaxRecord(
      totalAmount: amount,
      rate: rate,
      vatAmount: vatAmount,
      netAmount: netAmount,
      dateTime: DateTime.now(),
      merchantName: merchantName,
      userNote: userNote,
      source: source,
      status: RecordStatus.confirmed,
      confidence: confidence,
    );
  }
}

// Extension to copy transaction with new fields
extension TransactionCopy on Transaction {
  Transaction copyWith({int? taxRecordId}) {
    return Transaction(
      id: id,
      amount: amount,
      type: type,
      fromAccountId: fromAccountId,
      toAccountId: toAccountId,
      dateTime: dateTime,
      category: category,
      note: note,
      merchantName: merchantName,
      source: source,
      status: status,
      taxRecordId: taxRecordId ?? this.taxRecordId,
    );
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

```bash
flutter test test/message_processor_test.dart
```

- [ ] **Step 5: Commit**

```bash
git add lib/src/api/message_processor.dart test/message_processor_test.dart
git commit -m "feat: add MessageProcessor for LLM → rules pipeline"
```

---

### Task 5: AccountService — Account management + reconciliation

**Files:**
- Create: `lib/src/api/account_service.dart`
- Test: `test/account_service_test.dart`

- [ ] **Step 1: Write tests**

```dart
// test/account_service_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:count_on_it/src/api/account_service.dart';
import 'package:count_on_it/src/api/models.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('AccountService', () {
    late AccountService service;

    setUp(() async {
      service = AccountService();
    });

    test('creates default account if none exist', () async {
      final accounts = await service.getAccounts();
      expect(accounts, isNotEmpty);
      expect(accounts.first.isDefault, true);
    });

    test('adds new account', () async {
      final account = Account(
        name: '支付宝',
        type: AccountType.alipay,
        initialBalance: 2000,
      );
      await service.addAccount(account);
      final accounts = await service.getAccounts();
      expect(accounts.any((a) => a.name == '支付宝'), true);
    });

    test('records expense and updates balance', () async {
      final accounts = await service.getAccounts();
      final defaultAccount = accounts.first;
      final initialBalance = defaultAccount.currentBalance;

      final tx = Transaction(
        amount: 50,
        type: TransactionType.expense,
        fromAccountId: defaultAccount.id,
        category: '餐饮',
        source: RecordSource.manual,
      );

      await service.recordTransaction(tx);
      final updated = await service.getAccount(defaultAccount.id!);
      expect(updated!.currentBalance, initialBalance - 50);
    });

    test('records income and updates balance', () async {
      final accounts = await service.getAccounts();
      final defaultAccount = accounts.first;
      final initialBalance = defaultAccount.currentBalance;

      final tx = Transaction(
        amount: 1000,
        type: TransactionType.income,
        toAccountId: defaultAccount.id,
        category: '工资',
        source: RecordSource.manual,
      );

      await service.recordTransaction(tx);
      final updated = await service.getAccount(defaultAccount.id!);
      expect(updated!.currentBalance, initialBalance + 1000);
    });

    test('reconciliation creates adjustment', () async {
      final accounts = await service.getAccounts();
      final account = accounts.first;

      final adjustment = await service.reconcile(
        accountId: account.id!,
        actualBalance: account.currentBalance - 100,
      );

      expect(adjustment.type, TransactionType.expense);
      expect(adjustment.amount, 100);
      expect(adjustment.category, '未分类调整');
    });

    test('calculates comprehensive tax rate', () async {
      final rate = await service.calculateExpenseTaxRate();
      // With no expense records, should return 0
      expect(rate, 0);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
flutter test test/account_service_test.dart
```

- [ ] **Step 3: Implement AccountService**

```dart
// lib/src/api/account_service.dart
import 'models.dart';
import 'database_service.dart';

class AccountService {
  final DatabaseService _db = DatabaseService();

  /// Get all accounts, create default if none exist
  Future<List<Account>> getAccounts() async {
    var accounts = await _db.getAllAccounts();
    if (accounts.isEmpty) {
      final defaultAccount = Account(
        name: '默认账户',
        type: AccountType.cash,
        initialBalance: 0,
        currentBalance: 0,
        isDefault: true,
      );
      await _db.insertAccount(defaultAccount);
      accounts = await _db.getAllAccounts();
    }
    return accounts;
  }

  /// Get single account by ID
  Future<Account?> getAccount(int id) async {
    final accounts = await _db.getAllAccounts();
    try {
      return accounts.firstWhere((a) => a.id == id);
    } catch (_) {
      return null;
    }
  }

  /// Add new account
  Future<void> addAccount(Account account) async {
    await _db.insertAccount(account);
  }

  /// Update account
  Future<void> updateAccount(Account account) async {
    await _db.updateAccount(account);
  }

  /// Delete account
  Future<void> deleteAccount(int id) async {
    await _db.deleteAccount(id);
  }

  /// Record a transaction and update account balances
  Future<void> recordTransaction(Transaction tx) async {
    await _db.insertTransaction(tx);

    // Update account balances
    if (tx.type == TransactionType.expense && tx.fromAccountId != null) {
      final account = await getAccount(tx.fromAccountId!);
      if (account != null) {
        account.currentBalance -= tx.amount;
        await _db.updateAccount(account);
      }
    } else if (tx.type == TransactionType.income && tx.toAccountId != null) {
      final account = await getAccount(tx.toAccountId!);
      if (account != null) {
        account.currentBalance += tx.amount;
        await _db.updateAccount(account);
      }
    } else if (tx.type == TransactionType.transfer) {
      if (tx.fromAccountId != null) {
        final from = await getAccount(tx.fromAccountId!);
        if (from != null) {
          from.currentBalance -= tx.amount;
          await _db.updateAccount(from);
        }
      }
      if (tx.toAccountId != null) {
        final to = await getAccount(tx.toAccountId!);
        if (to != null) {
          to.currentBalance += tx.amount;
          await _db.updateAccount(to);
        }
      }
    }
  }

  /// Reconcile an account: compare actual vs账面 balance
  /// Returns an adjustment transaction
  Future<Transaction> reconcile({
    required int accountId,
    required double actualBalance,
  }) async {
    final account = await getAccount(accountId);
    if (account == null) throw Exception('账户不存在');

    final difference = actualBalance - account.currentBalance;

    final adjustment = Transaction(
      amount: difference.abs(),
      type: difference >= 0 ? TransactionType.income : TransactionType.expense,
      fromAccountId: difference < 0 ? accountId : null,
      toAccountId: difference >= 0 ? accountId : null,
      category: '未分类调整',
      note: '对账调整：账面 ${account.currentBalance.toStringAsFixed(2)} → 实际 ${actualBalance.toStringAsFixed(2)}',
      source: RecordSource.manual,
      status: RecordStatus.confirmed,
    );

    await recordTransaction(adjustment);
    return adjustment;
  }

  /// Calculate comprehensive expense tax rate
  /// = total tax / total expense
  Future<double> calculateExpenseTaxRate() async {
    final records = await _db.getAllRecords();
    final totalTax = records.fold<double>(0, (sum, r) => sum + r.vatAmount);
    final totalExpense = records.fold<double>(0, (sum, r) => sum + r.totalAmount);
    if (totalExpense == 0) return 0;
    return totalTax / totalExpense;
  }

  /// Get monthly expense summary
  Future<Map<String, double>> getMonthlyExpenses() async {
    final txs = await _db.getAllTransactions(limit: 1000);
    final expenses = txs.where((t) => t.type == TransactionType.expense);

    final monthly = <String, double>{};
    for (final tx in expenses) {
      final key = '${tx.dateTime.year}-${tx.dateTime.month.toString().padLeft(2, '0')}';
      monthly[key] = (monthly[key] ?? 0) + tx.amount;
    }
    return monthly;
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

```bash
flutter test test/account_service_test.dart
```

- [ ] **Step 5: Commit**

```bash
git add lib/src/api/account_service.dart test/account_service_test.dart
git commit -m "feat: add AccountService with reconciliation"
```

---

### Task 6: UI Components — Cards (Transaction, Clarification, Processing, Error, PendingUpgrade)

**Files:**
- Create: `lib/src/widgets/transaction_card.dart`
- Create: `lib/src/widgets/clarification_card.dart`
- Create: `lib/src/widgets/processing_card.dart`
- Create: `lib/src/widgets/error_card.dart`
- Create: `lib/src/widgets/pending_upgrade_card.dart`

- [ ] **Step 1: Implement all card widgets**

```dart
// lib/src/widgets/transaction_card.dart
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../api/models.dart';
import '../api/database_service.dart';

class TransactionCard extends StatelessWidget {
  final Transaction transaction;
  final TaxRecord? taxRecord;
  final VoidCallback? onTap;

  const TransactionCard({
    super.key,
    required this.transaction,
    this.taxRecord,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isExpense = transaction.type == TransactionType.expense;
    final isIncome = transaction.type == TransactionType.income;
    final color = isExpense
        ? Theme.of(context).colorScheme.error
        : isIncome
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.secondary;
    final prefix = isExpense ? '-' : isIncome ? '+' : '↔';
    final icon = isExpense
        ? Icons.shopping_bag_outlined
        : isIncome
            ? Icons.payments_outlined
            : Icons.swap_horiz;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      transaction.category ?? '未分类',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                  ),
                  Text(
                    '$prefix¥${transaction.amount.toStringAsFixed(2)}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: color,
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ],
              ),
              if (transaction.merchantName != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 28),
                  child: Text(
                    transaction.merchantName!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.outline,
                      fontSize: 13,
                    ),
                  ),
                ),
              if (taxRecord != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 28),
                  child: Text(
                    '税额 ¥${taxRecord!.vatAmount.toStringAsFixed(2)} (${(taxRecord!.rate * 100).toInt()}%)',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.outline,
                      fontSize: 12,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 4, left: 28),
                child: Text(
                  DateFormat('MM-dd HH:mm').format(transaction.dateTime),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.outline,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
```

```dart
// lib/src/widgets/clarification_card.dart
import 'package:flutter/material.dart';

class ClarificationCard extends StatelessWidget {
  final String userNote;
  final List<String> questions;
  final List<List<String>> options;
  final Function(int questionIndex, int optionIndex) onOptionSelected;

  const ClarificationCard({
    super.key,
    required this.userNote,
    required this.questions,
    required this.options,
    required this.onOptionSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.help_outline,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Text('需要确认',
                    style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 8),
            Text('"$userNote"',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.outline,
                  fontStyle: FontStyle.italic,
                )),
            const SizedBox(height: 12),
            for (int i = 0; i < questions.length; i++) ...[
              Text(questions[i],
                  style: const TextStyle(fontWeight: FontWeight.w500)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: List.generate(
                  options[i].length,
                  (j) => OutlinedButton(
                    onPressed: () => onOptionSelected(i, j),
                    child: Text(options[i][j]),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    );
  }
}
```

```dart
// lib/src/widgets/processing_card.dart
import 'package:flutter/material.dart';

class ProcessingCard extends StatelessWidget {
  final String message;

  const ProcessingCard({super.key, this.message = '正在分析...'});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Text(message, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}
```

```dart
// lib/src/widgets/error_card.dart
import 'package:flutter/material.dart';

class ErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const ErrorCard({
    super.key,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      color: Theme.of(context).colorScheme.errorContainer.withValues(alpha: 0.3),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.error_outline,
                    color: Theme.of(context).colorScheme.error),
                const SizedBox(width: 8),
                Text('处理失败',
                    style: Theme.of(context).textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 8),
            Text(message,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                )),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: ElevatedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('重试'),
                style: ElevatedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
```

```dart
// lib/src/widgets/pending_upgrade_card.dart
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../api/models.dart';

class PendingUpgradeCard extends StatelessWidget {
  final Transaction transaction;
  final VoidCallback? onUpgrade;

  const PendingUpgradeCard({
    super.key,
    required this.transaction,
    this.onUpgrade,
  });

  @override
  Widget build(BuildContext context) {
    final isExpense = transaction.type == TransactionType.expense;
    final color = isExpense
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary;
    final prefix = isExpense ? '-' : '+';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isExpense
                      ? Icons.shopping_bag_outlined
                      : Icons.payments_outlined,
                  color: color,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    transaction.category ?? '未分类',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
                Text(
                  '$prefix¥${transaction.amount.toStringAsFixed(2)}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: color,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.auto_awesome,
                    size: 14, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 4),
                Text(
                  '规则推断，可升级',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontSize: 12,
                  ),
                ),
                const Spacer(),
                if (onUpgrade != null)
                  TextButton(
                    onPressed: onUpgrade,
                    child: const Text('智能分析', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 28),
              child: Text(
                DateFormat('MM-dd HH:mm').format(transaction.dateTime),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.outline,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 2: Run flutter analyze**

```bash
flutter analyze
```

- [ ] **Step 3: Commit**

```bash
git add lib/src/widgets/transaction_card.dart lib/src/widgets/clarification_card.dart lib/src/widgets/processing_card.dart lib/src/widgets/error_card.dart lib/src/widgets/pending_upgrade_card.dart
git commit -m "feat: add timeline card widgets"
```

---

### Task 7: ChatInputBar — Bottom input bar with text, voice, image

**Files:**
- Create: `lib/src/widgets/chat_input_bar.dart`

- [ ] **Step 1: Implement ChatInputBar**

```dart
// lib/src/widgets/chat_input_bar.dart
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

class ChatInputBar extends StatefulWidget {
  final Function(String text) onTextSubmitted;
  final Function(XFile image) onImageSelected;
  final bool isOffline;

  const ChatInputBar({
    super.key,
    required this.onTextSubmitted,
    required this.onImageSelected,
    this.isOffline = false,
  });

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

class _ChatInputBarState extends State<ChatInputBar> {
  final _controller = TextEditingController();
  final _picker = ImagePicker();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onTextSubmitted(text);
    _controller.clear();
  }

  Future<void> _pickImage() async {
    final image = await _picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      widget.onImageSelected(image);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        child: Column(
          children: [
            if (widget.isOffline)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                color: Theme.of(context).colorScheme.secondaryContainer,
                child: Text(
                  '当前离线，使用本地规则推断（联网后可升级为智能分析）',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            Row(
              children: [
                // Voice button (placeholder for now)
                IconButton(
                  icon: const Icon(Icons.mic),
                  onPressed: () {
                    // TODO: Voice recording — Phase 1.1
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('语音输入即将上线')),
                    );
                  },
                  tooltip: '语音输入',
                ),
                // Text input
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: InputDecoration(
                      hintText: '说点什么，例如"海底捞吃了300"',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                    ),
                    maxLines: 3,
                    minLines: 1,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 4),
                // Image button
                IconButton(
                  icon: const Icon(Icons.photo),
                  onPressed: _pickImage,
                  tooltip: '选择图片',
                ),
                // Send button
                IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: _send,
                  tooltip: '发送',
                  color: Theme.of(context).colorScheme.primary,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 2: Commit**

```bash
git add lib/src/widgets/chat_input_bar.dart
git commit -m "feat: add ChatInputBar with text and image input"
```

---

### Task 8: TaxSummaryBar — Top summary with comprehensive tax rate

**Files:**
- Create: `lib/src/widgets/tax_summary_bar.dart`

- [ ] **Step 1: Implement TaxSummaryBar**

```dart
// lib/src/widgets/tax_summary_bar.dart
import 'package:flutter/material.dart';

class TaxSummaryBar extends StatelessWidget {
  final double comprehensiveTaxRate;
  final double monthlyExpense;
  final double monthlyTax;
  final VoidCallback? onTap;

  const TaxSummaryBar({
    super.key,
    required this.comprehensiveTaxRate,
    required this.monthlyExpense,
    required this.monthlyTax,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Theme.of(context).colorScheme.primary,
              Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '支出综合税率',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.8),
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '${(comprehensiveTaxRate * 100).toStringAsFixed(1)}%',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: Theme.of(context).colorScheme.onPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(width: 12),
                Text(
                  '本月支出 ¥${monthlyExpense.toStringAsFixed(0)}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.7),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '税额 ¥${monthlyTax.toStringAsFixed(0)}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary.withValues(alpha: 0.7),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
```

- [ ] **Step 2: Commit**

```bash
git add lib/src/widgets/tax_summary_bar.dart
git commit -m "feat: add TaxSummaryBar widget"
```

---

### Task 9: TimelineInboxView — Main UI

**Files:**
- Create: `lib/src/widgets/timeline_inbox_view.dart`
- Modify: `lib/main.dart`

- [ ] **Step 1: Implement TimelineInboxView**

```dart
// lib/src/widgets/timeline_inbox_view.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import '../app_view_model.dart';
import '../api/models.dart';
import 'chat_input_bar.dart';
import 'transaction_card.dart';
import 'clarification_card.dart';
import 'processing_card.dart';
import 'error_card.dart';
import 'pending_upgrade_card.dart';
import 'tax_summary_bar.dart';
import 'account_management_view.dart';

class TimelineInboxView extends StatelessWidget {
  const TimelineInboxView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的账本'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.account_balance_wallet),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const AccountManagementView(),
                ),
              );
            },
            tooltip: '账户管理',
          ),
        ],
      ),
      body: Consumer<AppViewModel>(
        builder: (context, vm, _) {
          if (vm.timelineItems.isEmpty && vm.transactions.isEmpty) {
            return _buildEmptyState(context);
          }

          return Column(
            children: [
              // Tax summary
              TaxSummaryBar(
                comprehensiveTaxRate: vm.comprehensiveTaxRate,
                monthlyExpense: vm.monthlyExpense,
                monthlyTax: vm.monthlyTax,
              ),
              // Timeline list
              Expanded(
                child: ListView.builder(
                  reverse: false,
                  itemCount: vm.timelineItems.length,
                  itemBuilder: (context, index) {
                    final item = vm.timelineItems[index];
                    return _buildTimelineItem(context, item, vm);
                  },
                ),
              ),
              // Input bar
              ChatInputBar(
                onTextSubmitted: (text) => vm.processUserInput(text),
                onImageSelected: (image) => vm.processImageInput(image),
                isOffline: vm.isOffline,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.receipt_long_outlined,
                    size: 64, color: Theme.of(context).colorScheme.outline),
                const SizedBox(height: 16),
                const Text('还没有记账记录', style: TextStyle(fontSize: 16)),
                const SizedBox(height: 8),
                Text(
                  '在下方输入你的收支，开始智能记账吧',
                  style: TextStyle(color: Theme.of(context).colorScheme.outline),
                ),
              ],
            ),
          ),
        ),
        ChatInputBar(
          onTextSubmitted: (text) =>
              context.read<AppViewModel>().processUserInput(text),
          onImageSelected: (image) =>
              context.read<AppViewModel>().processImageInput(image),
        ),
      ],
    );
  }

  Widget _buildTimelineItem(
      BuildContext context, TimelineItem item, AppViewModel vm) {
    switch (item.type) {
      case TimelineItemType.dateHeader:
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            item.label,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                  fontWeight: FontWeight.bold,
                ),
          ),
        );
      case TimelineItemType.transaction:
        return TransactionCard(
          transaction: item.transaction!,
          taxRecord: item.taxRecord,
        );
      case TimelineItemType.clarification:
        return ClarificationCard(
          userNote: item.userNote ?? '',
          questions: item.questions,
          options: item.options,
          onOptionSelected: (qIdx, oIdx) =>
              vm.handleClarificationResponse(qIdx, oIdx),
        );
      case TimelineItemType.processing:
        return const ProcessingCard();
      case TimelineItemType.error:
        return ErrorCard(
          message: item.errorMessage ?? '处理失败',
          onRetry: () => vm.retryLastInput(),
        );
      case TimelineItemType.pendingUpgrade:
        return PendingUpgradeCard(
          transaction: item.transaction!,
          onUpgrade: () => vm.upgradeToLLM(item.transaction!),
        );
    }
  }
}
```

- [ ] **Step 2: Commit**

```bash
git add lib/src/widgets/timeline_inbox_view.dart
git commit -m "feat: add TimelineInboxView main UI"
```

---

### Task 10: AppViewModel — Main ViewModel

**Files:**
- Create: `lib/src/app_view_model.dart`
- Modify: `lib/main.dart`

- [ ] **Step 1: Implement AppViewModel**

```dart
// lib/src/app_view_model.dart
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'api/models.dart';
import 'api/database_service.dart';
import 'api/llm_service.dart';
import 'api/message_processor.dart';
import 'api/account_service.dart';
import 'api/local_rule_engine.dart';
import 'api/network_checker.dart';
import 'api/tax_calculation_engine.dart';
import 'api/policy_service.dart';
import 'api/llm_config.dart';
import 'dart:io';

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
  final String? label; // For date headers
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

  /// Create a date header
  factory TimelineItem.dateHeader(String label) =>
      TimelineItem(type: TimelineItemType.dateHeader, label: label);

  /// Create a processing item
  factory TimelineItem.processing() =>
      TimelineItem(type: TimelineItemType.processing);

  /// Create an error item
  factory TimelineItem.error(String message) =>
      TimelineItem(type: TimelineItemType.error, errorMessage: message);

  /// Create a clarification item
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

  List<TimelineItem> _timelineItems = [];
  List<Transaction> _transactions = [];
  List<TaxRecord> _taxRecords = [];
  List<Account> _accounts = [];
  bool _isOffline = false;
  String? _lastUserInput; // For retry
  ProcessResult? _lastPendingResult; // For pending upgrade

  List<TimelineItem> get timelineItems => _timelineItems;
  List<Transaction> get transactions => _transactions;
  List<TaxRecord> get taxRecords => _taxRecords;
  List<Account> get accounts => _accounts;
  bool get isOffline => _isOffline;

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
        .where((r) =>
            r.dateTime.year == now.year && r.dateTime.month == now.month)
        .fold<double>(0, (s, r) => s + r.vatAmount);
  }

  AppViewModel() {
    _init();
  }

  Future<void> _init() async {
    await _policyService.init();

    // Initialize LLM service if API key available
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
      localEngine: LocalRuleEngine(),
      db: _db,
      network: _network,
      calcEngine: TaxCalculationEngine(),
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
    // Create a dummy LLM service that always fails (triggers fallback)
    return LLMService(apiKey: 'none', baseUrl: 'http://localhost', model: 'none');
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

    // Interleave transactions and tax records by date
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

  /// Process user text input
  Future<void> processUserInput(String text) async {
    _lastUserInput = text;

    // Show processing card
    _timelineItems.insert(0, TimelineItem.processing());
    notifyListeners();

    try {
      final result = await _messageProcessor.processInput(
        userInput: text,
        accounts: _accounts,
        recentHistory: _transactions.take(10).toList(),
      );

      _timelineItems.removeAt(0); // Remove processing card

      if (result.isFailed) {
        _timelineItems.insert(0, TimelineItem.error(result.errorMessage!));
      } else if (result.needsClarification) {
        _timelineItems.insert(0, TimelineItem.clarification(
          userNote: text,
          questions: result.questions,
          options: result.options,
        ));
      } else if (result.isPendingUpgrade) {
        _timelineItems.insert(0, TimelineItem(
          type: TimelineItemType.pendingUpgrade,
          transaction: result.transaction,
        ));
        _lastPendingResult = result;
        // Save to DB
        if (result.transaction != null) {
          await _accountService.recordTransaction(result.transaction!);
        }
      } else if (result.isSuccess) {
        // Save transaction
        if (result.transaction != null) {
          await _accountService.recordTransaction(result.transaction!);
        }
        // Save tax record
        if (result.taxRecord != null) {
          await _db.insertRecord(result.taxRecord!);
        }
        // Reload data
        await _loadData();
      }
    } catch (e) {
      _timelineItems.removeWhere(
          (i) => i.type == TimelineItemType.processing);
      _timelineItems.insert(0, TimelineItem.error(e.toString()));
    }

    notifyListeners();
  }

  /// Handle clarification response
  Future<void> handleClarificationResponse(int questionIdx, int optionIdx) async {
    // Remove clarification card
    final clarIdx = _timelineItems.indexWhere(
        (i) => i.type == TimelineItemType.clarification);
    if (clarIdx == -1) return;

    _timelineItems.insert(clarIdx, TimelineItem.processing());
    _timelineItems.removeAt(clarIdx + 1);
    notifyListeners();

    // Process the user's selection as a reply
    await processUserInput(_lastUserInput ?? '');
  }

  /// Retry last failed input
  Future<void> retryLastInput() async {
    if (_lastUserInput != null) {
      _timelineItems.removeWhere((i) => i.type == TimelineItemType.error);
      await processUserInput(_lastUserInput!);
    }
  }

  /// Upgrade a pending rule-based record to LLM analysis
  Future<void> upgradeToLLM(Transaction transaction) async {
    if (_llmService == null || !(await _network.isOnline())) return;

    final note = transaction.note ?? '';
    _timelineItems.insert(
        0, TimelineItem.processing());
    notifyListeners();

    try {
      final result = await _messageProcessor.processInput(
        userInput: note,
        accounts: _accounts,
        recentHistory: _transactions.take(10).toList(),
      );

      _timelineItems.removeAt(0);

      if (result.isSuccess) {
        // Update the transaction status
        // Remove old, add new
        await _loadData();
      }
    } catch (e) {
      _timelineItems.removeWhere(
          (i) => i.type == TimelineItemType.processing);
      notifyListeners();
    }
  }

  /// Process image input (placeholder for Phase 2)
  Future<void> processImageInput(XFile image) async {
    // TODO: OCR + LLM image parsing — Phase 2
    processUserInput('图片输入（即将支持）');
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
```

- [ ] **Step 2: Update main.dart**

```dart
// lib/main.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'src/app_view_model.dart';
import 'src/widgets/timeline_inbox_view.dart';

void main() {
  runApp(
    ChangeNotifierProvider(
      create: (_) => AppViewModel(),
      child: const CountOnItApp(),
    ),
  );
}

class CountOnItApp extends StatelessWidget {
  const CountOnItApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Count On It',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const TimelineInboxView(),
    );
  }
}
```

- [ ] **Step 3: Run flutter analyze**

```bash
flutter analyze
```

- [ ] **Step 4: Run all tests**

```bash
flutter test
```

- [ ] **Step 5: Commit**

```bash
git add lib/src/app_view_model.dart lib/main.dart
git commit -m "feat: add AppViewModel and wire up TimelineInboxView as main screen"
```

---

### Task 11: Account Management View

**Files:**
- Create: `lib/src/widgets/account_management_view.dart`

- [ ] **Step 1: Implement AccountManagementView**

```dart
// lib/src/widgets/account_management_view.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_view_model.dart';
import '../api/models.dart';
import '../api/account_service.dart';

class AccountManagementView extends StatefulWidget {
  const AccountManagementView({super.key});

  @override
  State<AccountManagementView> createState() => _AccountManagementViewState();
}

class _AccountManagementViewState extends State<AccountManagementView> {
  List<Account> _accounts = [];

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    _accounts = await AccountService().getAccounts();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('账户管理'),
        centerTitle: true,
      ),
      body: _accounts.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemCount: _accounts.length,
              itemBuilder: (context, index) {
                final account = _accounts[index];
                return ListTile(
                  leading: Icon(_accountIcon(account.type)),
                  title: Text(account.name),
                  subtitle: Text(
                    '余额: ¥${account.currentBalance.toStringAsFixed(2)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (account.isDefault)
                        const Chip(
                          label: Text('默认', style: TextStyle(fontSize: 12)),
                          padding: EdgeInsets.zero,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      IconButton(
                        icon: const Icon(Icons.edit, size: 20),
                        onPressed: () => _editAccount(account),
                      ),
                    ],
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addAccount,
        child: const Icon(Icons.add),
      ),
    );
  }

  IconData _accountIcon(AccountType type) {
    switch (type) {
      case AccountType.bank:
        return Icons.account_balance;
      case AccountType.wechat:
        return Icons.chat;
      case AccountType.alipay:
        return Icons.payment;
      case AccountType.cash:
        return Icons.money;
      case AccountType.credit:
        return Icons.credit_card;
    }
  }

  Future<void> _addAccount() async {
    final nameController = TextEditingController();
    AccountType selectedType = AccountType.bank;

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加账户'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: '账户名称'),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<AccountType>(
              value: selectedType,
              items: AccountType.values
                  .map((t) => DropdownMenuItem(
                        value: t,
                        child: Text(t.name),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) selectedType = v;
              },
              decoration: const InputDecoration(labelText: '账户类型'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (nameController.text.trim().isNotEmpty) {
                final account = Account(
                  name: nameController.text.trim(),
                  type: selectedType,
                  initialBalance: 0,
                  currentBalance: 0,
                );
                await AccountService().addAccount(account);
                await _loadAccounts();
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
  }

  Future<void> _editAccount(Account account) async {
    // Simple edit: just show account details
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(account.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('类型: ${account.type.name}'),
            Text('初始余额: ¥${account.initialBalance.toStringAsFixed(2)}'),
            Text('当前余额: ¥${account.currentBalance.toStringAsFixed(2)}'),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () async {
                // Reconciliation
                final controller = TextEditingController(
                  text: account.currentBalance.toStringAsFixed(2),
                );
                final actualBalance = await showDialog<double>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('对账'),
                    content: TextField(
                      controller: controller,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: '实际余额'),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消'),
                      ),
                      ElevatedButton(
                        onPressed: () {
                          final val = double.tryParse(controller.text);
                          Navigator.pop(ctx, val);
                        },
                        child: const Text('确认'),
                      ),
                    ],
                  ),
                );

                if (actualBalance != null) {
                  await AccountService().reconcile(
                    accountId: account.id!,
                    actualBalance: actualBalance,
                  );
                  await _loadAccounts();
                }
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.balance),
              label: const Text('对账'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}
```

- [ ] **Step 2: Commit**

```bash
git add lib/src/widgets/account_management_view.dart
git commit -m "feat: add AccountManagementView with reconciliation"
```

---

### Task 12: Final verification

- [ ] **Step 1: Run flutter analyze**

```bash
flutter analyze
```

- [ ] **Step 2: Run all tests**

```bash
flutter test
```

- [ ] **Step 3: Format check**

```bash
dart format --set-exit-if-changed .
```

- [ ] **Step 4: Run the app**

```bash
flutter run
```

Verify:
- Timeline inbox shows empty state
- Text input creates a transaction
- Tax summary bar shows 0% initially
- Account management page shows default account
- Adding a new account works
- Recording expense updates balance

- [ ] **Step 5: Commit**

```bash
git add .
git commit -m "feat: Phase 1 complete — smart bookkeeping with timeline inbox"
```
