import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:count_on_it/src/api/database_service.dart';
import 'package:count_on_it/src/api/models.dart' as models;
import 'package:count_on_it/src/api/tax_rate_table_record.dart';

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
      // v5 新增列在旧数据上应回落为 0，且 indirectTaxTotal 只等于增值税
      expect(records.first.consumptionTaxAmount, 0);
      expect(records.first.surchargeAmount, 0);
      expect(records.first.indirectTaxTotal, 11.5);
    });

    test('v5: 消费税与附加税完整落库', () async {
      await db.clearAll();
      final record = TaxRecord(
        totalAmount: 113,
        rate: 0.13,
        vatAmount: 13,
        consumptionTaxAmount: 20,
        surchargeAmount: 3.3,
        netAmount: 100,
        dateTime: DateTime.now(),
        merchantName: '酒类专卖',
      );
      await db.insertRecord(record);

      final records = await db.getAllRecords();
      expect(records.length, 1);
      final r = records.first;
      expect(r.vatAmount, 13);
      expect(r.consumptionTaxAmount, 20);
      expect(r.surchargeAmount, 3.3);
      // 合计口径 = 13 + 20 + 3.3，不再只看增值税
      expect(r.indirectTaxTotal, closeTo(36.3, 1e-9));
    });

    test('v5: schema 版本为 5 且两列存在', () async {
      final dbConn = await db.database;
      expect(await dbConn.getVersion(), 6);
      final info = await dbConn.rawQuery('PRAGMA table_info(tax_records)');
      final cols = info.map((c) => c['name'] as String).toSet();
      expect(cols.contains('consumption_tax_amount'), isTrue);
      expect(cols.contains('surcharge_amount'), isTrue);
    });

    test('v6: 税率表版本库表存在且可读写', () async {
      final dbConn = await db.database;
      final info = await dbConn.rawQuery('PRAGMA table_info(tax_rate_tables)');
      final cols = info.map((c) => c['name'] as String).toSet();
      expect(cols.contains('version'), isTrue);
      expect(cols.contains('payload_json'), isTrue);
      expect(cols.contains('is_active'), isTrue);
    });

    test('v6: 税率表版本 CRUD 与激活切换', () async {
      final conn0 = await db.database;
      await conn0.delete('tax_rate_tables');
      final recordA = TaxRateTableRecord(
        version: 'TEST-A',
        effectiveFrom: DateTime(2026, 1, 1),
        payloadJson: '{"schema_version":"TEST-A","categories":[]}',
        installedAt: DateTime(2026, 1, 1),
        legalBasis: '测试',
        isActive: true,
      );
      final recordB = TaxRateTableRecord(
        version: 'TEST-B',
        effectiveFrom: DateTime(2027, 1, 1),
        payloadJson: '{"schema_version":"TEST-B","categories":[]}',
        installedAt: DateTime(2027, 1, 1),
      );

      await db.upsertTaxRateTable(recordA);
      await db.upsertTaxRateTable(recordB);
      await db.setActiveTaxRateTable('TEST-A');

      var active = await db.getActiveTaxRateTable();
      expect(active?.version, 'TEST-A');

      // 切换激活版本：旧的必须被清掉，同一时刻只有一行为 active
      await db.setActiveTaxRateTable('TEST-B');
      active = await db.getActiveTaxRateTable();
      expect(active?.version, 'TEST-B');

      final all = await db.getAllTaxRateTables();
      expect(all.length, 2);
      expect(all.where((r) => r.isActive).length, 1);
      // 按生效日期倒序
      expect(all.first.version, 'TEST-B');
    });

    test('v6: prune 保留最近版本且不删激活版本', () async {
      final conn1 = await db.database;
      await conn1.delete('tax_rate_tables');
      for (var i = 0; i < 8; i++) {
        await db.upsertTaxRateTable(TaxRateTableRecord(
          version: 'PRUNE-$i',
          effectiveFrom: DateTime(2020 + i, 1, 1),
          payloadJson: '{"schema_version":"PRUNE-$i","categories":[]}',
          installedAt: DateTime(2020 + i, 1, 1),
        ));
      }
      // 把最旧的一版设为激活，验证 prune 不会删掉它
      await db.setActiveTaxRateTable('PRUNE-0');
      await db.pruneTaxRateTables(keepVersions: 3);

      final remaining = await db.getAllTaxRateTables();
      // 保留最近 3 版 + 激活版本（若不在最近 3 版内）
      expect(remaining.length, lessThanOrEqualTo(4));
      expect(remaining.any((r) => r.version == 'PRUNE-0'), isTrue,
          reason: '激活版本不能被 prune 删除');
      expect(remaining.any((r) => r.version == 'PRUNE-7'), isTrue,
          reason: '最新版本必须保留');
    });
  });
}
