import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/bookkeeping/bookkeeping_exporter.dart';
import 'package:count_on_it/src/api/bookkeeping/ledger_account.dart';
import 'package:count_on_it/src/api/bookkeeping/ledger_entry.dart';
import 'package:count_on_it/src/api/bookkeeping/money.dart';
import 'package:count_on_it/src/api/bookkeeping/report_engine.dart';
import 'package:count_on_it/src/api/bookkeeping/category.dart';

void main() {
  group('CSV 导出', () {
    test('表头与基本行', () {
      final entries = [
        LedgerEntry(
          type: EntryType.expense,
          amountCents: 3550,
          occurredAt: DateTime(2026, 1, 5),
          categoryId: 'exp_food_meal',
          merchant: '兰州拉面',
          note: '午饭',
        ),
      ];
      final csv = BookkeepingExporter.entriesToCsv(entries);
      final lines = csv.trim().split('\n');

      expect(lines.first, '日期,类型,分类,金额(元),账户,商户,备注,标签,报销状态');
      expect(lines.length, 2);
      expect(lines[1], contains('2026-01-05'));
      expect(lines[1], contains('支出'));
      expect(lines[1], contains('餐饮 / 堂食'));
      expect(lines[1], contains('35.50'));
      expect(lines[1], contains('兰州拉面'));
    });

    test('含逗号/引号的字段被正确转义', () {
      final entries = [
        LedgerEntry(
          type: EntryType.expense,
          amountCents: 10000,
          occurredAt: DateTime(2026, 1, 5),
          categoryId: 'exp_food_meal',
          merchant: 'A,B 餐厅',
          note: '他说"好吃"',
        ),
      ];
      final csv = BookkeepingExporter.entriesToCsv(entries);
      expect(csv, contains('"A,B 餐厅"'));
      expect(csv, contains('"他说""好吃"""'));
    });

    test('分账条目在分类列展开', () {
      final entries = [
        LedgerEntry(
          type: EntryType.expense,
          amountCents: 10000,
          occurredAt: DateTime(2026, 1, 5),
          splits: const [
            EntrySplit(categoryId: 'exp_food_meal', amountCents: 6000),
            EntrySplit(categoryId: 'exp_shopping_daily', amountCents: 4000),
          ],
        ),
      ];
      final csv = BookkeepingExporter.entriesToCsv(entries);
      expect(csv, contains('餐饮 / 堂食:60.00'));
      expect(csv, contains('购物 / 日用百货:40.00'));
    });

    test('按日期升序排列', () {
      final entries = [
        LedgerEntry(
          type: EntryType.expense,
          amountCents: 100,
          occurredAt: DateTime(2026, 1, 9),
          categoryId: 'exp_other',
        ),
        LedgerEntry(
          type: EntryType.expense,
          amountCents: 200,
          occurredAt: DateTime(2026, 1, 2),
          categoryId: 'exp_other',
        ),
      ];
      final lines =
          BookkeepingExporter.entriesToCsv(entries).trim().split('\n');
      expect(lines[1], contains('2026-01-02'));
      expect(lines[2], contains('2026-01-09'));
    });

    test('账户名映射', () {
      final entries = [
        LedgerEntry(
          type: EntryType.expense,
          amountCents: 100,
          occurredAt: DateTime(2026, 1, 1),
          accountId: 1,
          categoryId: 'exp_other',
        ),
      ];
      final csv = BookkeepingExporter.entriesToCsv(
        entries,
        accounts: [
          LedgerAccount(
            id: 1,
            name: '招行借记卡',
            type: BookkeepingAccountType.debitCard,
          ),
        ],
      );
      expect(csv, contains('招行借记卡'));
    });

    test('标签用分号连接', () {
      final entries = [
        LedgerEntry(
          type: EntryType.expense,
          amountCents: 100,
          occurredAt: DateTime(2026, 1, 1),
          categoryId: 'exp_other',
          tags: const ['出差', '上海'],
        ),
      ];
      expect(BookkeepingExporter.entriesToCsv(entries), contains('出差;上海'));
    });
  });

  group('JSON 导出', () {
    test('结构完整且可解析', () {
      final entries = [
        LedgerEntry(
          type: EntryType.expense,
          amountCents: 3550,
          occurredAt: DateTime(2026, 1, 5),
          categoryId: 'exp_food_meal',
          merchant: '兰州拉面',
          tags: const ['工作日'],
        ),
      ];
      final json = BookkeepingExporter.toJson(
        entries,
        accounts: [
          LedgerAccount(
            id: 1,
            name: '现金',
            type: BookkeepingAccountType.cash,
            currentBalanceCents: 50000,
          ),
        ],
      );

      expect(json, contains('count_on_it.bookkeeping.v1'));
      expect(json, contains('"amount_cents": 3550'));
      expect(json, contains('exp_food_meal'));
      expect(json, contains('"balance_cents": 50000'));
      expect(json, contains('工作日'));
    });
  });

  group('日聚合', () {
    test('dailyExpense 按日累加', () {
      final entries = [
        LedgerEntry(
          type: EntryType.expense,
          amountCents: 1000,
          occurredAt: DateTime(2026, 1, 5, 9),
          categoryId: 'exp_other',
        ),
        LedgerEntry(
          type: EntryType.expense,
          amountCents: 2000,
          occurredAt: DateTime(2026, 1, 5, 20),
          categoryId: 'exp_other',
        ),
      ];
      final daily = ReportEngine.dailyExpense(
        entries,
        start: DateTime(2026, 1, 1),
        end: DateTime(2026, 2, 1),
      );
      expect(daily[DateTime(2026, 1, 5)], 3000);
    });
  });

  group('分类目录完整性', () {
    test('所有分类的 icon 名非空（界面要渲染）', () {
      for (final c in CategoryCatalog.all) {
        expect(c.icon, isNotNull, reason: '${c.id} 缺少 icon');
      }
    });

    test('税率提示的区间是合法的', () {
      for (final c in CategoryCatalog.all) {
        final hint = c.taxHint;
        if (hint == null) continue;
        expect(hint.vatRateLow, greaterThanOrEqualTo(0));
        expect(hint.vatRateHigh, lessThanOrEqualTo(1));
        expect(hint.vatRateLow, lessThanOrEqualTo(hint.vatRateHigh),
            reason: '${c.id} 税率区间反了');
        expect(hint.note, isNotEmpty);
      }
    });

    test('收入分类不带增值税税率误导（工资等）', () {
      final salary = CategoryCatalog.byId('inc_salary')!;
      expect(salary.taxHint!.vatRateLow, 0);
      expect(salary.taxHint!.vatRateHigh, 0);
      expect(salary.taxHint!.note, contains('个人所得税'));
    });
  });

  group('Money 与导出格式一致', () {
    test('金额输出两位小数且与 cents 一致', () {
      for (final cents in [1, 99, 100, 12345, 100000000]) {
        final text = Money(cents).toString();
        expect(text, matches(RegExp(r'^\d+\.\d{2}$')));
        final parsed = Money.tryParseYuan(text);
        expect(parsed!.cents, cents);
      }
    });
  });
}
