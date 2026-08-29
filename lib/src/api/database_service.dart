import 'dart:async';
import 'dart:convert';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart' hide Transaction;
import 'indirect_tax_models.dart';
import 'models.dart' as models;

class TaxRecord {
  final int? id;
  final double totalAmount;
  final double rate;
  final double vatAmount;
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

  Future<Database> get database async {
    final databaseName = _databaseNameOverride ?? _databaseName;
    final existingDatabase = _databases[databaseName];
    if (existingDatabase != null) return existingDatabase;

    final initializedDatabase = await _initDatabase(databaseName);
    _databases[databaseName] = initializedDatabase;
    return initializedDatabase;
  }

  Future<Database> _initDatabase(String databaseName) async {
    final path = join(await getDatabasesPath(), databaseName);
    return await openDatabase(
      path,
      version: 4,
      onCreate: (db, version) async {
        await db.execute(
          '''
          CREATE TABLE tax_records(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            total_amount REAL,
            rate REAL,
            vat_amount REAL,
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
      },
    );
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
