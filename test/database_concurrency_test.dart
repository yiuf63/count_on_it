import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:count_on_it/src/api/database_service.dart';

/// 数据库并发初始化回归测试。
///
/// 背景：2026-11-30 线上白屏，根因是 [DatabaseService.database] 这个
/// async getter 在并发调用时都看到缓存为空，于是同时 openDatabase。
/// Web 端 wasm 初始化慢，两个 open 互相阻塞双双挂死，页面永远转圈。
///
/// 这个测试在原生 sqlite 上跑得很快，可能抓不到挂死，但能确保
/// 「并发 N 次只初始化一次」这个不变量不被破坏。
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseService.useTestDatabase('database_concurrency_test.db');
  });

  test('并发 100 次访问 database getter 拿到同一个实例', () async {
    final service = DatabaseService();

    final futures = List.generate(100, (_) => service.database);
    final dbs = await Future.wait(futures);

    // 全部是同一个 Database 对象
    for (final db in dbs) {
      expect(identical(db, dbs.first), isTrue,
          reason: '并发 open 产生了多个 Database 实例');
    }
    expect(dbs.first.isOpen, isTrue);
  });

  test('并发访问后仍能正常查询', () async {
    final service = DatabaseService();
    await Future.wait(List.generate(20, (_) => service.database));

    final db = await service.database;
    final result = await db.rawQuery('SELECT 1 AS v');
    expect(result.first['v'], 1);
  });

  test('并发写入不丢数据', () async {
    final service = DatabaseService();
    final db = await service.database;
    await db.delete('tax_records');

    // 并发插入 30 条，验证连接唯一且无锁死
    await Future.wait(List.generate(
      30,
      (i) => DatabaseService().insertRecord(
        TaxRecord(
          totalAmount: 100 + i.toDouble(),
          rate: 0.13,
          vatAmount: 11.5,
          netAmount: 88.5,
          dateTime: DateTime(2026, 1, 1).add(Duration(days: i)),
        ),
      ),
    ));

    final records = await DatabaseService().getAllRecords();
    expect(records.length, 30);
  });
}
