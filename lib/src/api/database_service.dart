import 'dart:async';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class TaxRecord {
  final int? id;
  final double totalAmount;
  final double rate;
  final double vatAmount;
  final double netAmount;
  final DateTime dateTime;
  final String? merchantName;
  final String? taxId;

  TaxRecord({
    this.id,
    required this.totalAmount,
    required this.rate,
    required this.vatAmount,
    required this.netAmount,
    required this.dateTime,
    this.merchantName,
    this.taxId,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'total_amount': totalAmount,
      'rate': rate,
      'vat_amount': vatAmount,
      'net_amount': netAmount,
      'date_time': dateTime.toIso8601String(),
      'merchant_name': merchantName,
      'tax_id': taxId,
    };
  }

  factory TaxRecord.fromMap(Map<String, dynamic> map) {
    return TaxRecord(
      id: map['id'],
      totalAmount: map['total_amount'],
      rate: map['rate'],
      vatAmount: map['vat_amount'],
      netAmount: map['net_amount'],
      dateTime: DateTime.parse(map['date_time']),
      merchantName: map['merchant_name'],
      taxId: map['tax_id'],
    );
  }
}

class DatabaseService {
  static final DatabaseService _instance = DatabaseService._internal();
  static Database? _database;

  factory DatabaseService() => _instance;

  DatabaseService._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final path = join(await getDatabasesPath(), 'tax_footprint.db');
    return await openDatabase(
      path,
      version: 2,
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
            tax_id TEXT
          )
          ''',
        );
        await _createPrefsTable(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE tax_records ADD COLUMN merchant_name TEXT');
          await db.execute('ALTER TABLE tax_records ADD COLUMN tax_id TEXT');
          await _createPrefsTable(db);
        }
      },
    );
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

  Future<void> updateMerchantPreference(String identifier, double rate, String? type) async {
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
    
    // Auto-update preference if merchant name is available
    if (record.merchantName != null && record.merchantName!.isNotEmpty) {
      await updateMerchantPreference(record.merchantName!, record.rate, null);
    }
  }

  Future<List<TaxRecord>> getAllRecords() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query('tax_records', orderBy: 'date_time DESC');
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
}
