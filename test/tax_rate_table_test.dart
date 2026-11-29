import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:count_on_it/src/api/database_service.dart';
import 'package:count_on_it/src/api/tax_knowledge_base.dart';
import 'package:count_on_it/src/api/tax_rate_table.dart';

void main() {
  setUpAll(() {
    // rootBundle 需要 binding 才能读资产文件
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseService.useTestDatabase('tax_rate_table_test.db');
  });

  group('TaxKnowledgeBase.fromJsonString', () {
    test('能解析资产文件并保留版本元数据', () {
      final raw = File('assets/data/tax_categories.json').readAsStringSync();
      final kb = TaxKnowledgeBase.fromJsonString(raw);

      expect(kb.tableVersion, isNotEmpty);
      expect(kb.getAll(), isNotEmpty);
      for (final category in kb.getAll()) {
        expect(category.id, isNotEmpty);
        expect(category.legalBasis, isNotEmpty);
      }
    });

    test('缺 schema_version 抛 FormatException', () {
      expect(
        () => TaxKnowledgeBase.fromJsonString('{"categories":[]}'),
        throwsA(isA<FormatException>()),
      );
    });

    test('categories 为空抛 FormatException', () {
      expect(
        () => TaxKnowledgeBase.fromJsonString(
          '{"schema_version":"X","categories":[]}',
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('非法 JSON 抛 FormatException', () {
      expect(
        () => TaxKnowledgeBase.fromJsonString('not json'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('资产文件与内置常量必须一致', () {
    test('assets/data/tax_categories.json 与 defaultCategories 完全一致', () {
      // 这是防漂移的关键测试：改税率的唯一真源是 defaultCategories，
      // JSON 由 tool/dump_tax_categories.dart 导出。忘记重跑导出脚本时，
      // 这里会立刻失败。
      final raw = File('assets/data/tax_categories.json').readAsStringSync();
      final fromAsset = TaxKnowledgeBase.fromJsonString(raw);
      final builtIn = TaxKnowledgeBase();

      expect(fromAsset.tableVersion, TaxKnowledgeBase.schemaVersion);
      expect(
        fromAsset.tableEffectiveFrom,
        TaxKnowledgeBase.effectiveFrom,
      );

      final assetById = {
        for (final c in fromAsset.getAll()) c.id: c,
      };
      final builtInById = {
        for (final c in builtIn.getAll()) c.id: c,
      };

      expect(
        assetById.keys.toSet(),
        builtInById.keys.toSet(),
        reason: '税目集合不一致：请重跑 '
            '`dart run tool/dump_tax_categories.dart`',
      );

      for (final entry in builtInById.entries) {
        final asset = assetById[entry.key]!;
        final builtInCategory = entry.value;
        expect(
          asset.vatRate,
          builtInCategory.vatRate,
          reason: '${entry.key} 的增值税率不一致',
        );
        expect(
          asset.name,
          builtInCategory.name,
          reason: '${entry.key} 的名称不一致',
        );
        expect(
          asset.keywords.toSet(),
          builtInCategory.keywords.toSet(),
          reason: '${entry.key} 的关键词不一致',
        );
        expect(
          asset.legalBasis,
          builtInCategory.legalBasis,
          reason: '${entry.key} 的法规依据不一致',
        );
      }
    });
  });

  group('TaxRateTable.validate', () {
    test('真实资产文件通过校验', () {
      final raw = File('assets/data/tax_categories.json').readAsStringSync();
      expect(TaxRateTable.validate(raw), isEmpty);
    });

    test('越界税率被检出', () {
      const bad = '{"schema_version":"X","categories":['
          '{"id":"bad","name":"坏税目","keywords":[],"examples":[],'
          '"vat_rate":0.5,"legal_basis":"某文件"}]}';
      final problems = TaxRateTable.validate(bad);
      expect(problems.length, 1);
      expect(problems.single, contains('不在现行法定档位'));
    });

    test('缺 legalBasis 被检出', () {
      const bad = '{"schema_version":"X","categories":['
          '{"id":"no_basis","name":"无依据","keywords":[],"examples":[],'
          '"vat_rate":0.13,"legal_basis":""}]}';
      final problems = TaxRateTable.validate(bad);
      expect(problems.any((p) => p.contains('legalBasis')), isTrue);
    });

    test('重复 id 被检出', () {
      const bad = '{"schema_version":"X","categories":['
          '{"id":"dup","name":"A","keywords":[],"examples":[],'
          '"vat_rate":0.13,"legal_basis":"某文件"},'
          '{"id":"dup","name":"B","keywords":[],"examples":[],'
          '"vat_rate":0.09,"legal_basis":"某文件"}]}';
      final problems = TaxRateTable.validate(bad);
      expect(problems.any((p) => p.contains('重复')), isTrue);
    });
  });

  group('TaxRateTable 运行时装载', () {
    tearDown(TaxRateTable.resetForTest);

    test('载入资产后 current 换成版本化表，并生成口径说明', () {
      final raw = File('assets/data/tax_categories.json').readAsStringSync();
      TaxRateTable.instance.loadFromJsonString(raw);

      final table = TaxRateTable.instance;
      expect(table.loadError, isNull);
      expect(table.version, TaxKnowledgeBase.schemaVersion);
      expect(table.caliberSummary, contains(TaxKnowledgeBase.schemaVersion));
      expect(table.caliberSummary, contains('2026-01-01'));
      expect(table.caliberSummary, contains('来源：'));

      // 全局 current 被替换：其它计算模块默认使用版本化表
      expect(
        TaxKnowledgeBase.current.tableVersion,
        TaxKnowledgeBase.schemaVersion,
      );
    });

    test('resetForTest 恢复内置常量', () {
      final raw = File('assets/data/tax_categories.json').readAsStringSync();
      TaxRateTable.instance.loadFromJsonString(raw);
      expect(TaxRateTable.instance.loadedFromDatabase, isTrue);

      TaxRateTable.resetForTest();
      expect(TaxRateTable.instance.loadedFromDatabase, isFalse);
      expect(
        TaxKnowledgeBase.current.tableVersion,
        TaxKnowledgeBase.schemaVersion,
      );
    });
  });

  group('encode 往返', () {
    test('序列化后再解析，税目数量与税率保持一致', () {
      final kb = TaxKnowledgeBase();
      final encoded = TaxRateTable.encode(kb);
      final back = TaxKnowledgeBase.fromJsonString(encoded);

      expect(back.getAll().length, kb.getAll().length);
      for (final category in kb.getAll()) {
        final restored = back.getById(category.id);
        expect(restored, isNotNull, reason: '${category.id} 往返丢失');
        expect(restored!.vatRate, category.vatRate);
      }
    });
  });

  group('税率表入库（v6）', () {
    late DatabaseService db;

    setUp(() async {
      TaxRateTable.resetForTest();
      db = DatabaseService();
      final conn = await db.database;
      await conn.delete('tax_rate_tables');
    });

    tearDown(TaxRateTable.resetForTest);

    test('首次加载：写库并激活，来源标注为数据库', () async {
      await TaxRateTable.instance.ensureLoaded(database: db);

      final table = TaxRateTable.instance;
      expect(table.loadError, isNull);
      expect(table.sourceLabel, contains('数据库'));

      final active = await db.getActiveTaxRateTable();
      expect(active, isNotNull);
      expect(active!.version, TaxKnowledgeBase.schemaVersion);
      expect(active.isActive, isTrue);
      // 整表 JSON 落库，可完整还原
      final restored = TaxKnowledgeBase.fromJsonString(active.payloadJson);
      expect(
          restored.getAll().length, TaxKnowledgeBase.defaultCategories.length);
    });

    test('再次加载：直接读数据库，不重写种子', () async {
      await TaxRateTable.instance.ensureLoaded(database: db);
      final firstInstalledAt = (await db.getActiveTaxRateTable())!.installedAt;

      // 模拟重启：清掉内存状态
      TaxRateTable.resetForTest();
      await TaxRateTable.instance.ensureLoaded(database: db);

      final secondInstalledAt = (await db.getActiveTaxRateTable())!.installedAt;
      expect(secondInstalledAt, firstInstalledAt, reason: '已入库时不应重复写入种子');
    });

    test('热更新：安装新版本后立即生效并保留旧版本', () async {
      await TaxRateTable.instance.ensureLoaded(database: db);

      // 构造一份新版本表：只改一个税目的关键词，版本号递增
      final kb = TaxKnowledgeBase();
      final payload = kb.getAll().map((c) => c.toJson()).toList();
      final newPayload = {
        'schema_version': 'CN-VAT-2027.0',
        'effective_from': '2027-01-01T00:00:00.000',
        'categories': payload,
      };
      final raw = const JsonEncoder.withIndent('  ').convert(newPayload);

      final ok = await TaxRateTable.instance
          .installFromJsonString(raw, database: db, legalBasis: '测试新版本');
      expect(ok, isTrue);
      expect(TaxRateTable.instance.version, 'CN-VAT-2027.0');

      // 两个版本都在库里，只有新版本是 active
      final all = await db.getAllTaxRateTables();
      expect(all.length, 2);
      expect(all.where((r) => r.isActive).length, 1);
      expect((await db.getActiveTaxRateTable())!.version, 'CN-VAT-2027.0');
    });

    test('回滚：切回旧版本', () async {
      await TaxRateTable.instance.ensureLoaded(database: db);
      final originalVersion = TaxRateTable.instance.version;

      final kb = TaxKnowledgeBase();
      final raw = const JsonEncoder.withIndent('  ').convert({
        'schema_version': 'CN-VAT-2027.0',
        'effective_from': '2027-01-01T00:00:00.000',
        'categories': kb.getAll().map((c) => c.toJson()).toList(),
      });
      await TaxRateTable.instance.installFromJsonString(raw, database: db);
      expect(TaxRateTable.instance.version, 'CN-VAT-2027.0');

      final rolledBack = await TaxRateTable.instance
          .activateVersion(originalVersion, database: db);
      expect(rolledBack, isTrue);
      expect(TaxRateTable.instance.version, originalVersion);
      expect(TaxRateTable.instance.sourceLabel, contains('回滚'));
    });

    test('非法税率表被拒绝，原版本不受影响', () async {
      await TaxRateTable.instance.ensureLoaded(database: db);
      final before = TaxRateTable.instance.version;

      final bad = const JsonEncoder.withIndent('  ').convert({
        'schema_version': 'BAD-1.0',
        'effective_from': '2026-01-01T00:00:00.000',
        'categories': [
          {
            'id': 'bad',
            'name': '非法档位',
            'keywords': <String>[],
            'examples': <String>[],
            'vat_rate': 0.5,
            'legal_basis': '某文件',
          }
        ],
      });

      final ok =
          await TaxRateTable.instance.installFromJsonString(bad, database: db);
      expect(ok, isFalse);
      expect(TaxRateTable.instance.loadError, contains('校验未通过'));
      expect(TaxRateTable.instance.version, before);
      // 库里也不应多出一版
      expect((await db.getAllTaxRateTables()).length, 1);
    });

    test('格式错误的 JSON 被拒绝', () async {
      final ok = await TaxRateTable.instance
          .installFromJsonString('not json', database: db);
      expect(ok, isFalse);
      expect(TaxRateTable.instance.loadError, contains('格式错误'));
    });

    test('已安装版本列表按生效日期倒序', () async {
      await TaxRateTable.instance.ensureLoaded(database: db);
      final kb = TaxKnowledgeBase();
      for (final year in [2027, 2028]) {
        final raw = const JsonEncoder.withIndent('  ').convert({
          'schema_version': 'CN-VAT-$year.0',
          'effective_from': '$year-01-01T00:00:00.000',
          'categories': kb.getAll().map((c) => c.toJson()).toList(),
        });
        await TaxRateTable.instance
            .installFromJsonString(raw, database: db, activate: false);
      }

      final versions =
          await TaxRateTable.instance.installedVersions(database: db);
      expect(versions.length, 3);
      expect(versions.first.version, 'CN-VAT-2028.0');
    });
  });
}
