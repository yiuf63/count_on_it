import 'dart:async';
import 'dart:convert';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'bookkeeping/category.dart';
import 'database_platform.dart';
import 'bookkeeping/ledger_account.dart';
import 'indirect_tax_models.dart';
import 'tax_rate_table_record.dart';
import 'models.dart' as models;

class TaxRecord {
  final int? id;
  final double totalAmount;
  final double rate;
  final double vatAmount;

  /// 价内消费税（白酒、烟草、成品油等）。默认 0，表示该笔记录未涉及消费税。
  ///
  /// 历史上（schema v4 及以前）该值被 [TaxRecordMapper] 计算后丢弃，
  /// 导致烟酒油类记录的统计口径偏小；v5 起完整落库。
  final double consumptionTaxAmount;

  /// 附加税合计（城建税 + 教育费附加 + 地方教育附加）。
  ///
  /// 税基为增值税 + 消费税，见 `TaxCalculationEngine.calculateSurcharges`。
  final double surchargeAmount;

  /// 该笔记录实际计入统计的间接税总额 = 增值税 + 消费税 + 附加税。
  ///
  /// 统计口径的唯一入口：所有对外展示的"税"金额都应取此值，
  /// 不要再用 [vatAmount] 单独求和。
  double get indirectTaxTotal =>
      vatAmount + consumptionTaxAmount + surchargeAmount;

  final double netAmount;
  final DateTime dateTime;
  final String? merchantName;
  final String? taxId;
  final int? transactionId;
  final String? userNote;
  final models.RecordSource source;
  final models.RecordStatus status;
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
    this.consumptionTaxAmount = 0,
    this.surchargeAmount = 0,
    required this.netAmount,
    required this.dateTime,
    this.merchantName,
    this.taxId,
    this.transactionId,
    this.userNote,
    this.source = models.RecordSource.manual,
    this.status = models.RecordStatus.confirmed,
    this.confidence = 1.0,
    this.clarificationQuestions,
    this.clarificationOptions,
    this.imagePath,
    this.invoicePath,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'total_amount': totalAmount,
      'rate': rate,
      'vat_amount': vatAmount,
      'consumption_tax_amount': consumptionTaxAmount,
      'surcharge_amount': surchargeAmount,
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

    List<List<String>>? parseJsonListOfLists(String? key) {
      final val = map[key];
      if (val == null) return null;
      if (val is String) {
        try {
          final decoded = jsonDecode(val) as List;
          return decoded.map((e) => (e as List).cast<String>()).toList();
        } catch (_) {
          return null;
        }
      }
      if (val is List) {
        return val.map((e) => (e as List).cast<String>()).toList();
      }
      return null;
    }

    return TaxRecord(
      id: map['id'],
      totalAmount: map['total_amount'],
      rate: map['rate'],
      vatAmount: map['vat_amount'],
      // v5 之前的历史记录没有这两列，读回时按 0 处理（与写入时的默认值一致）
      consumptionTaxAmount:
          (map['consumption_tax_amount'] as num?)?.toDouble() ?? 0,
      surchargeAmount: (map['surcharge_amount'] as num?)?.toDouble() ?? 0,
      netAmount: map['net_amount'],
      dateTime: DateTime.parse(map['date_time']),
      merchantName: map['merchant_name'],
      taxId: map['tax_id'],
      transactionId: map['transaction_id'] as int?,
      userNote: map['user_note'] as String?,
      source: models.RecordSource.values.firstWhere(
        (e) => e.name == map['source'],
        orElse: () => models.RecordSource.manual,
      ),
      status: models.RecordStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => models.RecordStatus.confirmed,
      ),
      confidence: (map['confidence'] as num?)?.toDouble() ?? 1.0,
      clarificationQuestions: parseJsonList('clarification_questions'),
      clarificationOptions: parseJsonListOfLists('clarification_options'),
      imagePath: map['image_path'] as String?,
      invoicePath: map['invoice_path'] as String?,
    );
  }
}

class DatabaseService {
  static final Map<String, DatabaseService> _instances =
      <String, DatabaseService>{};
  static final Map<String, Database?> _databases = <String, Database?>{};
  static String? _databaseNameOverride;

  final String _databaseName;

  factory DatabaseService({String databaseName = 'tax_footprint.db'}) {
    return _instances.putIfAbsent(
      databaseName,
      () => DatabaseService._internal(databaseName),
    );
  }

  DatabaseService._internal(this._databaseName);

  static void useTestDatabase(String databaseName) {
    _databaseNameOverride = databaseName;
  }

  static void clearTestDatabaseOverride() {
    _databaseNameOverride = null;
  }

  /// 进行中的初始化 Future，按库名缓存。
  ///
  /// 必须有这个：`database` getter 是 async 的，两个调用方并发进入时
  /// 都会看到 `_databases[name] == null`，于是同时调 `openDatabase()`。
  /// sqflite 对同一路径的并发 open 在 Web 端会互相阻塞、双双挂死——
  /// 表现为记账主页永远转圈（2026-11-30 线上事故的根因）。
  /// 原生端因为 open 很快通常看不出来，Web 端 wasm 初始化慢就把竞态放大了。
  static final Map<String, Future<Database>> _pendingOpens = {};

  Future<Database> get database async {
    final databaseName = _databaseNameOverride ?? _databaseName;
    final existingDatabase = _databases[databaseName];
    if (existingDatabase != null) return existingDatabase;

    // 已有初始化在进行：复用同一个 Future，绝不重复 open
    final pending = _pendingOpens[databaseName];
    if (pending != null) return pending;

    final future = _initDatabase(databaseName).then((db) {
      _databases[databaseName] = db;
      return db;
    }).whenComplete(() {
      _pendingOpens.remove(databaseName);
    });
    _pendingOpens[databaseName] = future;
    return future;
  }

  Future<Database> _initDatabase(String databaseName) async {
    // Web 端传纯文件名（IndexedDB），原生端传 getDatabasesPath() 拼的路径
    final path = await DatabasePlatform.databasePath(databaseName);
    return await openDatabase(
      path,
      version: 7,
      onCreate: (db, version) async {
        await db.execute(
          '''
          CREATE TABLE tax_records(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            total_amount REAL,
            rate REAL,
            vat_amount REAL,
            consumption_tax_amount REAL DEFAULT 0,
            surcharge_amount REAL DEFAULT 0,
            net_amount REAL,
            date_time TEXT,
            merchant_name TEXT,
            tax_id TEXT,
            transaction_id INTEGER,
            user_note TEXT,
            source TEXT DEFAULT 'manual',
            status TEXT DEFAULT 'confirmed',
            confidence REAL DEFAULT 1.0,
            clarification_questions TEXT,
            clarification_options TEXT,
            image_path TEXT,
            invoice_path TEXT
          )
          ''',
        );
        await _createPrefsTable(db);
        await _createPendingQueueTable(db);
        await _createConversationsTable(db);
        await _createAccountsTable(db);
        await _createTransactionsTable(db);
        await _createTaxRateTables(db);
        await _createBookkeepingV7(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db
              .execute('ALTER TABLE tax_records ADD COLUMN merchant_name TEXT');
          await db.execute('ALTER TABLE tax_records ADD COLUMN tax_id TEXT');
          await _createPrefsTable(db);
        }
        if (oldVersion < 3) {
          await _createPendingQueueTable(db);
          await _createConversationsTable(db);
        }
        if (oldVersion < 4) {
          await _createAccountsTable(db);
          await _createTransactionsTable(db);
          await _alterTaxRecordsTable(db);
        }
        if (oldVersion < 5) {
          // v5：补齐间接税拆分（消费税 + 附加税）。
          // 历史记录的两列保持 0，意味着它们仍按"仅增值税"统计——
          // 这是旧数据的真实口径，不做追溯性补齐（也不应补：原始税额未知）。
          await _addColumnsIfMissing(db, 'tax_records', {
            'consumption_tax_amount': 'REAL DEFAULT 0',
            'surcharge_amount': 'REAL DEFAULT 0',
          });
        }
        if (oldVersion < 6) {
          // v6：税率表入库，支持热更新与版本回滚。
          // 旧版用户首次启动时由 TaxRateTable 用资产种子写入。
          await _createTaxRateTables(db);
        }
        if (oldVersion < 7) {
          // v7：完整记账域——账户、分录、分账、标签、预算、循环账单。
          // 旧 accounts/transactions 表保留不动（legacy 记账流仍在使用），
          // 新记账功能走 ledger_* 一组表。
          await _createBookkeepingV7(db);
          await _migrateLegacyToLedger(db);
        }
      },
    );
  }

  /// v7 完整记账域的表结构。
  ///
  /// 与旧 `accounts` / `transactions` 分开的原因：
  /// 旧表金额是 REAL（double）、分类是自由文本、账户不分资产负债，
  /// 直接在旧表上加列会留下一堆语义混乱的兼容分支。
  /// 旧表保持只读兼容，新功能全部走这组表。
  Future<void> _createBookkeepingV7(Database db) async {
    // 账户：区分资产/负债/受限，带信贷条款
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ledger_accounts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        kind TEXT NOT NULL DEFAULT 'asset',
        opening_balance_cents INTEGER NOT NULL DEFAULT 0,
        current_balance_cents INTEGER NOT NULL DEFAULT 0,
        credit_limit_cents INTEGER,
        billing_day INTEGER,
        due_day INTEGER,
        minimum_payment_rate REAL DEFAULT 0.1,
        note TEXT,
        is_archived INTEGER NOT NULL DEFAULT 0,
        is_default INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    // 记账条目：金额整数分，分类为稳定 id
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ledger_entries(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        type TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        occurred_at TEXT NOT NULL,
        account_id INTEGER,
        to_account_id INTEGER,
        category_id TEXT,
        merchant TEXT,
        note TEXT,
        tags TEXT,
        reimbursement TEXT NOT NULL DEFAULT 'notApplicable',
        tax_record_id INTEGER,
        source_label TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // 分账明细：一笔支出拆到多个分类
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ledger_entry_splits(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id INTEGER NOT NULL,
        category_id TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        note TEXT,
        FOREIGN KEY (entry_id) REFERENCES ledger_entries(id) ON DELETE CASCADE
      )
    ''');

    // 预算
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ledger_budgets(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        category_id TEXT NOT NULL,
        limit_cents INTEGER NOT NULL,
        period TEXT NOT NULL,
        starts_on TEXT,
        note TEXT,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    // 循环账单
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ledger_recurring(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        amount_cents INTEGER NOT NULL,
        frequency TEXT NOT NULL,
        anchor_day INTEGER NOT NULL,
        anchor_month INTEGER NOT NULL DEFAULT 1,
        category_id TEXT,
        account_id INTEGER,
        start_date TEXT,
        end_date TEXT,
        is_active INTEGER NOT NULL DEFAULT 1,
        auto_remind INTEGER NOT NULL DEFAULT 1,
        note TEXT
      )
    ''');

    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ledger_entries_time ON ledger_entries(occurred_at)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ledger_entries_category ON ledger_entries(category_id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_ledger_splits_entry ON ledger_entry_splits(entry_id)');
  }

  /// 把旧 accounts / transactions 迁移到新记账表。
  ///
  /// 只在 v7 升级时跑一次，且**幂等**：新表已有数据就跳过，
  /// 避免重复升级时把历史流水翻倍。
  Future<void> _migrateLegacyToLedger(Database db) async {
    final existing =
        await db.rawQuery('SELECT COUNT(*) AS c FROM ledger_entries');
    final entryCount = (existing.first['c'] as int?) ?? 0;
    if (entryCount > 0) return;

    // 1) 账户迁移
    final oldAccounts = await db.query('accounts');
    final accountIdMap = <int, int>{};
    for (final row in oldAccounts) {
      final id = row['id'] as int?;
      final typeName = row['type'] as String? ?? 'bank';
      final mapped = _mapLegacyAccountType(typeName);
      final newId = await db.insert('ledger_accounts', {
        'name': row['name'] as String? ?? '未命名账户',
        'type': mapped.name,
        'kind': mapped.kind.name,
        'opening_balance_cents':
            (((row['initial_balance'] as num?)?.toDouble() ?? 0) * 100).round(),
        'current_balance_cents':
            (((row['current_balance'] as num?)?.toDouble() ?? 0) * 100).round(),
        'note': '从旧版账户迁移',
        'is_default': (row['is_default'] as int?) ?? 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      if (id != null) accountIdMap[id] = newId;
    }

    // 2) 流水迁移
    final oldTx = await db.query('transactions', orderBy: 'date_time ASC');
    for (final row in oldTx) {
      final amount = (row['amount'] as num?)?.toDouble() ?? 0;
      final typeName = row['type'] as String? ?? 'expense';
      final legacyCategory = row['category'] as String?;
      final mappedCategory =
          CategoryCatalog.mapLegacyLabel(legacyCategory) ?? 'exp_other';

      await db.insert('ledger_entries', {
        'type': typeName,
        'amount_cents': (amount * 100).round(),
        'occurred_at':
            row['date_time'] as String? ?? DateTime.now().toIso8601String(),
        'account_id': accountIdMap[row['from_account_id'] as int?] ??
            accountIdMap[row['to_account_id'] as int?],
        'to_account_id': accountIdMap[row['to_account_id'] as int?],
        'category_id': typeName == 'transfer' ? null : mappedCategory,
        'merchant': row['merchant_name'] as String?,
        'note': row['note'] as String?,
        'tags': legacyCategory == null ? null : jsonEncode([legacyCategory]),
        'reimbursement': 'notApplicable',
        'tax_record_id': row['tax_record_id'] as int?,
        'source_label': '旧版流水迁移（原分类：${legacyCategory ?? '无'}）',
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
    }
  }

  static BookkeepingAccountType _mapLegacyAccountType(String legacy) {
    switch (legacy) {
      case 'wechat':
      case 'alipay':
        return BookkeepingAccountType.wallet;
      case 'cash':
        return BookkeepingAccountType.cash;
      case 'credit':
        return BookkeepingAccountType.creditCard;
      case 'bank':
      default:
        return BookkeepingAccountType.debitCard;
    }
  }

  /// 幂等地给表补列，已存在则跳过。
  Future<void> _addColumnsIfMissing(
    Database db,
    String table,
    Map<String, String> columns,
  ) async {
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final existing = info.map((c) => c['name'] as String).toSet();
    for (final entry in columns.entries) {
      if (existing.contains(entry.key)) continue;
      await db
          .execute('ALTER TABLE $table ADD COLUMN ${entry.key} ${entry.value}');
    }
  }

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
    final columns = await db.rawQuery('PRAGMA table_info(tax_records)');
    final existingCols = columns.map((c) => c['name'] as String).toSet();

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
        await db.execute(
            'ALTER TABLE tax_records ADD COLUMN ${entry.key} ${entry.value}');
      }
    }
  }

  Future<void> _createPendingQueueTable(Database db) async {
    await db.execute('''
      CREATE TABLE pending_calculations(
        id TEXT PRIMARY KEY,
        input_json TEXT NOT NULL,
        created_at TEXT NOT NULL,
        status TEXT NOT NULL,
        retry_count INTEGER DEFAULT 0,
        last_error TEXT,
        last_attempt_at TEXT
      )
    ''');
  }

  Future<void> _createConversationsTable(Database db) async {
    await db.execute('''
      CREATE TABLE agent_conversations(
        id TEXT PRIMARY KEY,
        calculation_id TEXT,
        messages_json TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  /// v6：税率表版本库。
  ///
  /// 整表 JSON 存在 payload_json 里（读取模式是全量加载，无按字段查询需求），
  /// version 为主键，is_active 标记当前生效版本。
  Future<void> _createTaxRateTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tax_rate_tables(
        version TEXT PRIMARY KEY,
        effective_from TEXT NOT NULL,
        legal_basis TEXT,
        source_url TEXT,
        payload_json TEXT NOT NULL,
        installed_at TEXT NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future<void> _createPrefsTable(Database db) async {
    await db.execute(
      '''
      CREATE TABLE merchant_preferences(
        identifier TEXT PRIMARY KEY, 
        last_rate REAL,
        taxpayer_type TEXT
      )
      ''',
    );
  }

  // ========== Account CRUD ==========

  Future<void> insertAccount(models.Account account) async {
    final db = await database;
    await db.insert('accounts', account.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<models.Account>> getAllAccounts() async {
    final db = await database;
    final maps =
        await db.query('accounts', orderBy: 'is_default DESC, name ASC');
    return maps.map((m) => models.Account.fromMap(m)).toList();
  }

  Future<void> updateAccount(models.Account account) async {
    final db = await database;
    await db.update('accounts', account.toMap(),
        where: 'id = ?', whereArgs: [account.id]);
  }

  Future<void> deleteAccount(int id) async {
    final db = await database;
    await db.delete('accounts', where: 'id = ?', whereArgs: [id]);
  }

  // ========== Transaction CRUD ==========

  Future<void> insertTransaction(models.Transaction tx) async {
    final db = await database;
    await db.insert('transactions', tx.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<models.Transaction>> getAllTransactions({int limit = 200}) async {
    final db = await database;
    final maps = await db.query(
      'transactions',
      orderBy: 'date_time DESC',
      limit: limit,
    );
    return maps.map((m) => models.Transaction.fromMap(m)).toList();
  }

  Future<void> updateTransaction(models.Transaction tx) async {
    final db = await database;
    await db.update('transactions', tx.toMap(),
        where: 'id = ?', whereArgs: [tx.id]);
  }

  Future<void> deleteTransaction(int id) async {
    final db = await database;
    await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }

  // ========== TaxRecord CRUD ==========

  Future<void> updateMerchantPreference(
      String identifier, double rate, String? type) async {
    final db = await database;
    await db.insert(
      'merchant_preferences',
      {
        'identifier': identifier,
        'last_rate': rate,
        'taxpayer_type': type,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getMerchantPreference(String identifier) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'merchant_preferences',
      where: 'identifier = ?',
      whereArgs: [identifier],
    );
    if (maps.isEmpty) return null;
    return maps.first;
  }

  Future<void> insertRecord(TaxRecord record) async {
    final db = await database;
    await db.insert(
      'tax_records',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    if (record.merchantName != null && record.merchantName!.isNotEmpty) {
      await updateMerchantPreference(record.merchantName!, record.rate, null);
    }
  }

  Future<void> updateRecord(TaxRecord record) async {
    final db = await database;
    await db.update(
      'tax_records',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [record.id],
    );

    if (record.merchantName != null && record.merchantName!.isNotEmpty) {
      await updateMerchantPreference(record.merchantName!, record.rate, null);
    }
  }

  Future<List<TaxRecord>> getAllRecords() async {
    final db = await database;
    final List<Map<String, dynamic>> maps =
        await db.query('tax_records', orderBy: 'date_time DESC');
    return List.generate(maps.length, (i) => TaxRecord.fromMap(maps[i]));
  }

  Future<void> deleteRecord(int id) async {
    final db = await database;
    await db.delete(
      'tax_records',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> clearAll() async {
    final db = await database;
    await db.delete('tax_records');
  }

  // ========== 税率表版本库 ==========

  /// 写入一版税率表。同版本号覆盖（用于同版本内容修正）。
  Future<void> upsertTaxRateTable(TaxRateTableRecord record) async {
    final db = await database;
    await db.insert(
      'tax_rate_tables',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 原子地把某一版设为激活版本：清掉旧的 active，再置新的。
  Future<void> setActiveTaxRateTable(String version) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update(
        'tax_rate_tables',
        {'is_active': 0},
        where: 'is_active = ?',
        whereArgs: [1],
      );
      await txn.update(
        'tax_rate_tables',
        {'is_active': 1},
        where: 'version = ?',
        whereArgs: [version],
      );
    });
  }

  /// 当前激活的税率表；没有则为 null。
  Future<TaxRateTableRecord?> getActiveTaxRateTable() async {
    final db = await database;
    final maps = await db.query(
      'tax_rate_tables',
      where: 'is_active = ?',
      whereArgs: [1],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return TaxRateTableRecord.fromMap(maps.first);
  }

  /// 指定版本；没有则为 null。
  Future<TaxRateTableRecord?> getTaxRateTable(String version) async {
    final db = await database;
    final maps = await db.query(
      'tax_rate_tables',
      where: 'version = ?',
      whereArgs: [version],
      limit: 1,
    );
    if (maps.isEmpty) return null;
    return TaxRateTableRecord.fromMap(maps.first);
  }

  /// 所有已安装版本，按生效日期倒序。
  Future<List<TaxRateTableRecord>> getAllTaxRateTables() async {
    final db = await database;
    final maps =
        await db.query('tax_rate_tables', orderBy: 'effective_from DESC');
    return maps.map(TaxRateTableRecord.fromMap).toList();
  }

  /// 删除除 [keepVersions] 之外的旧版本，避免无限增长。
  ///
  /// 保留最近若干版是为了「出问题时能切回上一版」；
  /// 不保留全部则是为了避免每换一次口径就永久多一份 JSON。
  Future<void> pruneTaxRateTables({int keepVersions = 5}) async {
    final all = await getAllTaxRateTables();
    if (all.length <= keepVersions) return;
    final db = await database;
    for (final old in all.skip(keepVersions)) {
      // 永不清除当前激活版本
      if (old.isActive) continue;
      await db.delete('tax_rate_tables',
          where: 'version = ?', whereArgs: [old.version]);
    }
  }

  // ========== 离线队列操作方法 ==========

  Future<void> addPendingCalculation(PendingCalculation item) async {
    final db = await database;
    await db.insert(
      'pending_calculations',
      {
        'id': item.id,
        'input_json': jsonEncode(item.input.toJson()),
        'created_at': item.createdAt.toIso8601String(),
        'status': item.status.name,
        'retry_count': item.retryCount,
        'last_error': item.lastError,
        'last_attempt_at': item.lastAttemptAt?.toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<PendingCalculation>> getPendingCalculations() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'pending_calculations',
      where: 'status = ?',
      whereArgs: ['pending'],
      orderBy: 'created_at ASC',
    );
    return maps
        .map((map) {
          try {
            return PendingCalculation.fromMap({
              ...map,
              'input': _parseJson(map['input_json'] as String),
            });
          } catch (e) {
            return null;
          }
        })
        .whereType<PendingCalculation>()
        .toList();
  }

  Future<void> updatePendingStatus(
    String id,
    PendingStatus status, {
    String? error,
  }) async {
    final db = await database;
    await db.update(
      'pending_calculations',
      {
        'status': status.name,
        'last_error': error,
        'last_attempt_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> incrementRetry(String id) async {
    final db = await database;
    await db.rawUpdate('''
      UPDATE pending_calculations 
      SET retry_count = retry_count + 1, 
          last_attempt_at = ?
      WHERE id = ?
    ''', [DateTime.now().toIso8601String(), id]);
  }

  Future<List<PendingCalculation>> getCompletedCalculations(
      {int limit = 10}) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'pending_calculations',
      where: 'status = ?',
      whereArgs: ['completed'],
      orderBy: 'last_attempt_at DESC',
      limit: limit,
    );
    return maps
        .map((map) {
          try {
            return PendingCalculation.fromMap({
              ...map,
              'input': _parseJson(map['input_json'] as String),
            });
          } catch (e) {
            return null;
          }
        })
        .whereType<PendingCalculation>()
        .toList();
  }

  Future<void> deletePendingCalculation(String id) async {
    final db = await database;
    await db.delete(
      'pending_calculations',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ========== Agent 对话历史操作方法 ==========

  Future<void> saveConversation({
    required String calculationId,
    required List<Map<String, dynamic>> messages,
  }) async {
    final db = await database;
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    final now = DateTime.now().toIso8601String();

    await db.insert(
      'agent_conversations',
      {
        'id': id,
        'calculation_id': calculationId,
        'messages_json': jsonEncode(messages),
        'created_at': now,
        'updated_at': now,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>?> getConversation(
      String calculationId) async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      'agent_conversations',
      where: 'calculation_id = ?',
      whereArgs: [calculationId],
      orderBy: 'created_at DESC',
      limit: 1,
    );

    if (maps.isEmpty) return null;

    try {
      final messagesJson = maps.first['messages_json'] as String;
      return _parseJson(messagesJson) as List<Map<String, dynamic>>;
    } catch (e) {
      return null;
    }
  }

  // ========== 辅助方法 ==========

  dynamic _parseJson(String jsonString) {
    try {
      return jsonDecode(jsonString);
    } catch (e) {
      return {};
    }
  }
}
