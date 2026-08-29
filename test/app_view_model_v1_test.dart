import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:count_on_it/src/api/database_service.dart';
import 'package:count_on_it/src/api/salary_tax_calculator.dart';
import 'package:count_on_it/src/app_view_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseService.useTestDatabase('app_view_model_v1_test.db');
    SharedPreferences.setMockInitialValues({});
  });

  group('发票入口（真值落库）', () {
    test('addInvoiceFromQR 解析标准二维码并落库', () async {
      final db = DatabaseService();
      await db.clearAll();

      final vm = AppViewModel();
      const qr = '01,044001900111,12345678,300.00,18.00,20260101,123456';
      final record = await vm.addInvoiceFromQR(qr);

      expect(record, isNotNull);
      expect(record!.vatAmount, 18.0);
      expect(record.netAmount, 300.0);
      expect(record.totalAmount, 318.0);
      expect(record.taxId, '044001900111-12345678');
      expect(record.dateTime.year, 2026);

      // 已落库并可读取
      final records = await db.getAllRecords();
      expect(records.length, 1);
      expect(records.first.vatAmount, 18.0);
    });

    test('addInvoiceFromQR 拒绝非发票二维码', () async {
      final vm = AppViewModel();
      final record = await vm.addInvoiceFromQR('https://example.com');
      expect(record, isNull);
    });

    test('addInvoiceFromText 解析电子发票文本并落库', () async {
      final db = DatabaseService();
      await db.clearAll();

      final vm = AppViewModel();
      final record = await vm.addInvoiceFromText('''
        增值税电子普通发票
        金额: 200.00
        税额: 12.00
        价税合计: 212.00
        销售方名称：某某超市有限公司
      ''');

      expect(record, isNotNull);
      expect(record!.vatAmount, 12.0);
      expect(record.totalAmount, 212.0);
      expect(record.merchantName, '某某超市有限公司');
    });

    test('addInvoiceFromText 拒绝普通文本', () async {
      final vm = AppViewModel();
      final record = await vm.addInvoiceFromText('今天天气不错');
      expect(record, isNull);
    });
  });

  group('工资透视（纯本地）', () {
    test('saveSalaryInput 计算光谱并持久化到本地', () async {
      final vm = AppViewModel();
      await vm.saveSalaryInput(SalaryTaxInput(
        monthlyGross: 15000,
        city: CityProfile.byKey('beijing'),
      ));

      expect(vm.salaryBreakdown, isNotNull);
      expect(vm.salaryBreakdown!.annualPersonalIncomeTax, greaterThan(0));
      expect(vm.salaryBreakdown!.annualEmployerContributions, greaterThan(0));

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getDouble('salary_monthly_gross'), 15000.0);
    });

    test('loadSalaryProfile 从本地恢复光谱', () async {
      SharedPreferences.setMockInitialValues({
        'salary_monthly_gross': 15000.0,
        'salary_city': '北京',
      });

      final vm = AppViewModel();
      await vm.loadSalaryProfile();

      expect(vm.salaryBreakdown, isNotNull);
      expect(vm.salaryBreakdown!.input.monthlyGross, 15000.0);
    });

    test('loadSalaryProfile 无存档时不报错', () async {
      SharedPreferences.setMockInitialValues({});
      final vm = AppViewModel();
      await vm.loadSalaryProfile();
      expect(vm.salaryBreakdown, isNull);
    });
  });

  group('商户标注', () {
    test('addInvoiceFromQR 返回带数据库 id 的记录', () async {
      final db = DatabaseService();
      await db.clearAll();

      final vm = AppViewModel();
      const qr = '01,044001900222,87654321,100.00,6.00,20260102,654321';
      final record = await vm.addInvoiceFromQR(qr);

      expect(record, isNotNull);
      expect(record!.id, isNotNull);
      expect(record.merchantName, isNull);
    });

    test('annotateInvoiceMerchant 更新商户名并落库', () async {
      final db = DatabaseService();
      await db.clearAll();

      final vm = AppViewModel();
      const qr = '01,044001900333,11112222,200.00,12.00,20260103,112233';
      final record = await vm.addInvoiceFromQR(qr);
      expect(record!.id, isNotNull);

      await vm.annotateInvoiceMerchant(record.id!, '海底捞');

      final records = await db.getAllRecords();
      expect(records.length, 1);
      expect(records.first.merchantName, '海底捞');
      // 视图模型同步刷新
      expect(vm.taxRecords.first.merchantName, '海底捞');
    });

    test('annotateInvoiceMerchant 空字符串不落库', () async {
      final db = DatabaseService();
      await db.clearAll();

      final vm = AppViewModel();
      const qr = '01,044001900444,33334444,50.00,3.00,20260104,445566';
      final record = await vm.addInvoiceFromQR(qr);
      await vm.annotateInvoiceMerchant(record!.id!, '   ');

      final records = await db.getAllRecords();
      expect(records.first.merchantName, isNull);
    });
  });

  group('账单估算轨', () {
    test('importBillText 产出带区间的汇总，且不写入 TaxRecord', () async {
      final db = DatabaseService();
      await db.clearAll();

      final vm = AppViewModel();
      const csv = '''
交易创建时间,收/支,交易对方,商品说明,金额(元)
2026-01-15 12:30:00,支出,海底捞,火锅,300.00
2026-01-16 18:20:00,支出,永辉超市,超市购物,150.00
''';
      final summary = await vm.importBillText(csv);

      expect(summary, isNotNull);
      expect(summary!.matched.length, 2);
      expect(summary.estimatedTaxLow, greaterThan(0));
      expect(summary.estimatedTaxHigh, greaterThan(summary.estimatedTaxLow));
      expect(vm.billSummary, isNotNull);

      // 铁律：估算不进真值表
      final records = await db.getAllRecords();
      expect(records, isEmpty);
      expect(vm.taxRecords, isEmpty);
    });

    test('importBillText 无效文本返回 null', () async {
      final vm = AppViewModel();
      expect(await vm.importBillText('不是账单'), isNull);
    });
  });
}
