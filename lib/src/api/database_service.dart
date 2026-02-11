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

  TaxRecord({
    this.id,
    required this.totalAmount,
    required this.rate,
    required this.vatAmount,
    required this.netAmount,
    required this.dateTime,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'total_amount': totalAmount,
      'rate': rate,
      'vat_amount': vatAmount,
      'net_amount': netAmount,
      'date_time': dateTime.toIso8601String(),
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
      version: 1,
      onCreate: (db, version) {
        return db.execute(
          '''
          CREATE TABLE tax_records(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            total_amount REAL,
            rate REAL,
            vat_amount REAL,
            net_amount REAL,
            date_time TEXT
          )
          ''',
        );
      },
    );
  }

  Future<void> insertRecord(TaxRecord record) async {
    final db = await database;
    await db.insert(
      'tax_records',
      record.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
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
