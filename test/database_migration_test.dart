import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:count_on_it/src/api/database_service.dart';
import 'package:count_on_it/src/api/models.dart' as models;

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseService.useTestDatabase('database_migration_test.db');
  });

  group('DatabaseService', () {
    late DatabaseService db;

    setUp(() async {
      db = DatabaseService();
      await db.clearAll();
      final dbConn = await db.database;
      await dbConn.delete('accounts');
      await dbConn.delete('transactions');
    });

    test('accounts table CRUD', () async {
      final account = models.Account(
        name: '微信',
        type: models.AccountType.wechat,
        initialBalance: 1000,
        currentBalance: 1000,
        isDefault: true,
      );
      await db.insertAccount(account);
      final accounts = await db.getAllAccounts();
      expect(accounts.length, 1);
      expect(accounts.first.name, '微信');
      expect(accounts.first.type, models.AccountType.wechat);
      expect(accounts.first.isDefault, true);
    });

    test('transactions table CRUD', () async {
      final tx = models.Transaction(
        amount: 300,
        type: models.TransactionType.expense,
        fromAccountId: 1,
        category: '餐饮',
        merchantName: '海底捞',
        source: models.RecordSource.conversation,
        status: models.RecordStatus.confirmed,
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
        source: models.RecordSource.conversation,
        status: models.RecordStatus.confirmed,
        confidence: 0.9,
      );
      await db.insertRecord(record);
      final records = await db.getAllRecords();
      expect(records.length, 1);
      expect(records.first.userNote, '测试备注');
    });

    test('migrates existing records', () async {
      await db.clearAll();
      final dbConn = await db.database;
      await dbConn.rawInsert(
        'INSERT INTO tax_records (total_amount, rate, vat_amount, net_amount, date_time) VALUES (?, ?, ?, ?, ?)',
        [100.0, 0.13, 11.5, 88.5, DateTime.now().toIso8601String()],
      );
      final records = await db.getAllRecords();
      expect(records.length, 1);
      expect(records.first.totalAmount, 100.0);
      expect(records.first.source, models.RecordSource.manual);
      expect(records.first.status, models.RecordStatus.confirmed);
    });
  });
}
