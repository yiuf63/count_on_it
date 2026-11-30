import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/bookkeeping/budget.dart';
import 'package:count_on_it/src/api/bookkeeping/category.dart';
import 'package:count_on_it/src/api/bookkeeping/ledger_account.dart';
import 'package:count_on_it/src/api/bookkeeping/ledger_entry.dart';
import 'package:count_on_it/src/api/bookkeeping/money.dart';
import 'package:count_on_it/src/api/bookkeeping/report_engine.dart';

LedgerEntry expense({
  required int cents,
  required DateTime at,
  String categoryId = 'exp_food_meal',
  ReimbursementStatus reimbursement = ReimbursementStatus.notApplicable,
  List<EntrySplit> splits = const [],
  List<String> tags = const [],
}) {
  return LedgerEntry(
    type: EntryType.expense,
    amountCents: cents,
    occurredAt: at,
    categoryId: splits.isEmpty ? categoryId : null,
    splits: splits,
    reimbursement: reimbursement,
    tags: tags,
  );
}

LedgerEntry income({
  required int cents,
  required DateTime at,
  String categoryId = 'inc_salary',
}) {
  return LedgerEntry(
    type: EntryType.income,
    amountCents: cents,
    occurredAt: at,
    categoryId: categoryId,
  );
}

void main() {
  final jan = DateTime(2026, 1, 1);
  final feb = DateTime(2026, 2, 1);

  group('分类目录', () {
    test('id 唯一', () {
      final ids = CategoryCatalog.all.map((c) => c.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('二级分类的父级必须存在且同方向', () {
      for (final c in CategoryCatalog.all) {
        if (c.parentId == null) continue;
        final parent = CategoryCatalog.byId(c.parentId!);
        expect(parent, isNotNull, reason: '${c.id} 的父级不存在');
        expect(parent!.flow, c.flow, reason: '${c.id} 与父级方向不一致');
      }
    });

    test('每个一级分类至少有一个二级分类（除少数无细分的）', () {
      final topLevel = CategoryCatalog.topLevel(CategoryFlow.expense);
      final withChildren =
          topLevel.where((c) => CategoryCatalog.childrenOf(c.id).isNotEmpty);
      expect(withChildren.length, greaterThan(topLevel.length ~/ 2));
    });

    test('pathLabel 拼父级路径', () {
      expect(CategoryCatalog.pathLabel('exp_food_takeout'), '餐饮 / 外卖');
      expect(CategoryCatalog.pathLabel('exp_edu'), '教育');
      // 已移除的 id 回落为 id 本身
      expect(CategoryCatalog.pathLabel('not_exist'), 'not_exist');
    });

    test('旧自由文本分类能映射到新分类', () {
      expect(CategoryCatalog.mapLegacyLabel('餐饮'), 'exp_food_meal');
      expect(CategoryCatalog.mapLegacyLabel('超市购物'), 'exp_shopping_daily');
      expect(CategoryCatalog.mapLegacyLabel('工资'), 'inc_salary');
      expect(CategoryCatalog.mapLegacyLabel('图片识别'), 'exp_other');
      expect(CategoryCatalog.mapLegacyLabel('未分类调整'), 'exp_other');
      expect(CategoryCatalog.mapLegacyLabel(null), isNull);
      expect(CategoryCatalog.mapLegacyLabel('乱七八糟'), isNull);
    });

    test('税率提示是区间而不是确定值', () {
      final meal = CategoryCatalog.byId('exp_food_meal')!;
      expect(meal.taxHint, isNotNull);
      expect(meal.taxHint!.vatRateLow, lessThan(meal.taxHint!.vatRateHigh));
      expect(meal.taxHint!.rangeLabel, '1%~6%');
    });
  });

  group('LedgerEntry 校验', () {
    test('正常条目通过', () {
      final entry = expense(cents: 1000, at: jan);
      expect(entry.validate(), isEmpty);
    });

    test('金额必须为正', () {
      final entry = expense(cents: 0, at: jan);
      expect(entry.validate(), isNotEmpty);
    });

    test('未指定分类报错', () {
      final entry = LedgerEntry(
        type: EntryType.expense,
        amountCents: 100,
        occurredAt: jan,
      );
      expect(entry.validate().any((p) => p.contains('分类')), isTrue);
    });

    test('分账必须平衡', () {
      final balanced = expense(cents: 1000, at: jan, splits: [
        const EntrySplit(categoryId: 'exp_food_meal', amountCents: 600),
        const EntrySplit(categoryId: 'exp_shopping_daily', amountCents: 400),
      ]);
      expect(balanced.validate(), isEmpty);
      expect(balanced.splitsBalanced, isTrue);

      final unbalanced = expense(cents: 1000, at: jan, splits: [
        const EntrySplit(categoryId: 'exp_food_meal', amountCents: 600),
      ]);
      expect(unbalanced.splitsBalanced, isFalse);
      expect(unbalanced.validate().any((p) => p.contains('分账合计')), isTrue);
    });

    test('转账必须有对方账户且不能相同', () {
      final noTarget = LedgerEntry(
        type: EntryType.transfer,
        amountCents: 100,
        occurredAt: jan,
        accountId: 1,
        categoryId: 'exp_other',
      );
      expect(noTarget.validate().any((p) => p.contains('对方账户')), isTrue);

      final sameAccount = LedgerEntry(
        type: EntryType.transfer,
        amountCents: 100,
        occurredAt: jan,
        accountId: 1,
        toAccountId: 1,
      );
      expect(sameAccount.validate().any((p) => p.contains('不能相同')), isTrue);
    });
  });

  group('LedgerEntry 语义', () {
    test('已报销的支出不计入自付', () {
      final entry = expense(
        cents: 50000,
        at: jan,
        reimbursement: ReimbursementStatus.reimbursed,
      );
      expect(entry.selfPaidAmount.cents, 0);
      expect(entry.cashFlow.cents, 0);
    });

    test('待报销仍是自付', () {
      final entry = expense(
        cents: 50000,
        at: jan,
        reimbursement: ReimbursementStatus.pending,
      );
      expect(entry.selfPaidAmount.cents, 50000);
    });

    test('转账现金流为 0', () {
      final entry = LedgerEntry(
        type: EntryType.transfer,
        amountCents: 10000,
        occurredAt: jan,
        accountId: 1,
        toAccountId: 2,
      );
      expect(entry.cashFlow.cents, 0);
    });
  });

  group('账户与净资产', () {
    test('负债账户的净值贡献为负', () {
      final card = LedgerAccount(
        id: 1,
        name: '招行信用卡',
        type: BookkeepingAccountType.creditCard,
        currentBalanceCents: 300000, // 欠 3000
      );
      expect(card.netWorthContribution.cents, -300000);
    });

    test('净资产 = 资产 + 受限 − 负债', () {
      final accounts = [
        LedgerAccount(
          id: 1,
          name: '借记卡',
          type: BookkeepingAccountType.debitCard,
          currentBalanceCents: 1000000, // 1 万
        ),
        LedgerAccount(
          id: 2,
          name: '信用卡',
          type: BookkeepingAccountType.creditCard,
          currentBalanceCents: 300000, // 欠 3000
        ),
        LedgerAccount(
          id: 3,
          name: '公积金',
          type: BookkeepingAccountType.housingFund,
          currentBalanceCents: 500000, // 5000
        ),
      ];
      final worth = NetWorth.fromAccounts(accounts, asOf: jan);
      expect(worth.assets.cents, 1000000);
      expect(worth.liabilities.cents, 300000);
      expect(worth.restricted.cents, 500000);
      expect(worth.netWorth.cents, 1200000); // 10000 - 3000 + 5000
      expect(worth.liquidNetWorth.cents, 700000); // 不含受限
    });

    test('信用卡可用额度与使用率', () {
      final card = LedgerAccount(
        name: '信用卡',
        type: BookkeepingAccountType.creditCard,
        currentBalanceCents: 250000,
        creditTerms: const CreditTerms(
          creditLimit: Money(1000000),
          billingDay: 5,
          dueDay: 20,
        ),
      );
      expect(card.availableCredit!.cents, 750000);
      expect(card.utilization, closeTo(0.25, 1e-9));
    });

    test('归档账户不计入净资产', () {
      final accounts = [
        LedgerAccount(
          name: 'A',
          type: BookkeepingAccountType.debitCard,
          currentBalanceCents: 10000,
        ),
        LedgerAccount(
          name: 'B',
          type: BookkeepingAccountType.debitCard,
          currentBalanceCents: 50000,
          isArchived: true,
        ),
      ];
      expect(NetWorth.fromAccounts(accounts, asOf: jan).assets.cents, 10000);
    });

    test('最低还款额估算', () {
      const terms = CreditTerms(
        creditLimit: Money(1000000),
        billingDay: 5,
        dueDay: 20,
      );
      expect(terms.minimumPaymentFor(const Money(300000)).cents, 30000);
      expect(terms.minimumPaymentFor(Money.zero).cents, 0);
    });

    test('余额为零时负债率为 0，不除零', () {
      final worth = NetWorth.empty(jan);
      expect(worth.debtRatio, 0);
    });
  });

  group('ReportEngine 分类汇总', () {
    test('按一级分类归并', () {
      final entries = [
        expense(cents: 3000, at: jan, categoryId: 'exp_food_meal'),
        expense(cents: 2000, at: jan, categoryId: 'exp_food_takeout'),
        expense(cents: 5000, at: jan, categoryId: 'exp_transport_taxi'),
      ];
      final report = ReportEngine.byCategory(
        entries,
        flow: CategoryFlow.expense,
        start: jan,
        end: feb,
      );
      expect(report.totalCents, 10000);
      expect(report.items.length, 2);
      expect(report.items.first.categoryId, 'exp_food');
      expect(report.items.first.amountCents, 5000);
      expect(report.items.first.count, 2);
    });

    test('按二级分类明细', () {
      final entries = [
        expense(cents: 3000, at: jan, categoryId: 'exp_food_meal'),
        expense(cents: 2000, at: jan, categoryId: 'exp_food_takeout'),
      ];
      final report = ReportEngine.byCategory(
        entries,
        flow: CategoryFlow.expense,
        start: jan,
        end: feb,
        level: 2,
      );
      expect(report.items.length, 2);
      expect(report.items.first.categoryId, 'exp_food_meal');
    });

    test('分账条目按分账分类统计，不重复计总额', () {
      final entries = [
        expense(cents: 10000, at: jan, splits: const [
          EntrySplit(categoryId: 'exp_food_meal', amountCents: 6000),
          EntrySplit(categoryId: 'exp_shopping_daily', amountCents: 4000),
        ]),
      ];
      final report = ReportEngine.byCategory(
        entries,
        flow: CategoryFlow.expense,
        start: jan,
        end: feb,
        level: 2,
      );
      expect(report.totalCents, 10000);
      expect(report.items.length, 2);
    });

    test('已报销支出不计入汇总', () {
      final entries = [
        expense(cents: 10000, at: jan),
        expense(
          cents: 50000,
          at: jan,
          reimbursement: ReimbursementStatus.reimbursed,
        ),
      ];
      final report = ReportEngine.byCategory(
        entries,
        flow: CategoryFlow.expense,
        start: jan,
        end: feb,
      );
      expect(report.totalCents, 10000);
    });

    test('区间过滤含首日不含末日', () {
      final entries = [
        expense(cents: 100, at: DateTime(2026, 1, 1)),
        expense(cents: 200, at: DateTime(2026, 1, 31, 23, 59)),
        expense(cents: 400, at: DateTime(2026, 2, 1)),
      ];
      final report = ReportEngine.byCategory(
        entries,
        flow: CategoryFlow.expense,
        start: jan,
        end: feb,
      );
      expect(report.totalCents, 300);
    });

    test('份额计算', () {
      final entries = [
        expense(cents: 7500, at: jan),
        expense(cents: 2500, at: jan, categoryId: 'exp_education'),
      ];
      final report = ReportEngine.byCategory(
        entries,
        flow: CategoryFlow.expense,
        start: jan,
        end: feb,
      );
      expect(report.items.first.share, closeTo(0.75, 1e-9));
      expect(report.topShare(1), closeTo(0.75, 1e-9));
    });
  });

  group('ReportEngine 现金流', () {
    test('收支与结余', () {
      final entries = [
        income(cents: 1000000, at: jan),
        expense(cents: 300000, at: jan),
        expense(cents: 200000, at: jan),
      ];
      final flow = ReportEngine.cashFlow(entries, start: jan, end: feb);
      expect(flow.incomeCents, 1000000);
      expect(flow.expenseCents, 500000);
      expect(flow.net.cents, 500000);
      expect(flow.savingsRate, closeTo(0.5, 1e-9));
    });

    test('待报销金额单独统计', () {
      final entries = [
        expense(
          cents: 80000,
          at: jan,
          reimbursement: ReimbursementStatus.pending,
        ),
      ];
      final flow = ReportEngine.cashFlow(entries, start: jan, end: feb);
      expect(flow.pendingReimbursementCents, 80000);
      expect(flow.expenseCents, 80000);
    });

    test('转账不计入收支', () {
      final entries = [
        LedgerEntry(
          type: EntryType.transfer,
          amountCents: 500000,
          occurredAt: jan,
          accountId: 1,
          toAccountId: 2,
        ),
      ];
      final flow = ReportEngine.cashFlow(entries, start: jan, end: feb);
      expect(flow.incomeCents, 0);
      expect(flow.expenseCents, 0);
      expect(flow.transferCents, 500000);
    });
  });

  group('ReportEngine 月度趋势', () {
    test('返回最近 N 个月，按时间正序', () {
      final entries = [
        income(cents: 1000000, at: DateTime(2026, 1, 15)),
        expense(cents: 300000, at: DateTime(2026, 1, 20)),
        expense(cents: 400000, at: DateTime(2026, 2, 10)),
      ];
      final trend = ReportEngine.monthlyTrend(
        entries,
        now: DateTime(2026, 2, 20),
        months: 2,
      );
      expect(trend.length, 2);
      expect(trend.first.month, DateTime(2026, 1, 1));
      expect(trend.first.incomeCents, 1000000);
      expect(trend.first.expenseCents, 300000);
      expect(trend.last.expenseCents, 400000);
      expect(trend.first.net.cents, 700000);
    });

    test('空数据也返回完整月份序列', () {
      final trend = ReportEngine.monthlyTrend(
        const [],
        now: DateTime(2026, 3, 1),
        months: 3,
      );
      expect(trend.length, 3);
      expect(trend.every((p) => p.expenseCents == 0), isTrue);
    });
  });

  group('预算', () {
    test('月周期区间', () {
      const budget = Budget(
        categoryId: 'exp_food',
        limitCents: 300000,
        period: BudgetPeriod.monthly,
      );
      final range = budget.periodRange(DateTime(2026, 2, 15));
      expect(range.start, DateTime(2026, 2, 1));
      expect(range.end, DateTime(2026, 3, 1));
    });

    test('周周期以周一为始', () {
      const budget = Budget(
        categoryId: 'exp_food',
        limitCents: 100000,
        period: BudgetPeriod.weekly,
      );
      // 2026-02-18 是周三
      final range = budget.periodRange(DateTime(2026, 2, 18));
      expect(range.start.weekday, 1);
      expect(range.end.difference(range.start).inDays, 7);
    });

    test('父分类预算覆盖子分类支出', () {
      final entries = [
        expense(cents: 30000, at: jan, categoryId: 'exp_food_meal'),
        expense(cents: 20000, at: jan, categoryId: 'exp_food_takeout'),
        expense(cents: 10000, at: jan, categoryId: 'exp_transport_taxi'),
      ];
      const budget = Budget(
        categoryId: 'exp_food',
        limitCents: 100000,
        period: BudgetPeriod.monthly,
      );
      final usage = ReportEngine.budgetUsage(
        [budget],
        entries,
        now: DateTime(2026, 1, 20),
      ).single;

      expect(usage.spentCents, 50000, reason: '只算餐饮下的两个子分类');
      expect(usage.remaining.cents, 50000);
      expect(usage.ratio, closeTo(0.5, 1e-9));
      expect(usage.isOverBudget, isFalse);
    });

    test('超支检测', () {
      final entries = [
        expense(cents: 120000, at: jan, categoryId: 'exp_food_meal'),
      ];
      const budget = Budget(
        categoryId: 'exp_food',
        limitCents: 100000,
        period: BudgetPeriod.monthly,
      );
      final usage = ReportEngine.budgetUsage(
        [budget],
        entries,
        now: DateTime(2026, 1, 20),
      ).single;
      expect(usage.isOverBudget, isTrue);
      expect(usage.remaining.cents, -20000);
    });

    test('周期太早不做超支外推', () {
      final entries = [
        expense(
            cents: 20000,
            at: DateTime(2026, 1, 1),
            categoryId: 'exp_food_meal'),
      ];
      const budget = Budget(
        categoryId: 'exp_food',
        limitCents: 100000,
        period: BudgetPeriod.monthly,
      );
      // 1 月 2 日（周期第 1 天，elapsed < 10%）
      final usage = ReportEngine.budgetUsage(
        [budget],
        entries,
        now: DateTime(2026, 1, 2),
      ).single;
      expect(usage.projectedOverspend, isNull, reason: '第 1 天不预测');
    });

    test('每日可花额度', () {
      const budget = Budget(
        categoryId: 'exp_food',
        limitCents: 310000,
        period: BudgetPeriod.monthly,
      );
      final entries = [
        expense(
            cents: 100000,
            at: DateTime(2026, 1, 5),
            categoryId: 'exp_food_meal'),
      ];
      // 1 月共 31 天；asOf 1/10 → 已过 9 天，剩 22 天，剩 2100 元
      final usage = ReportEngine.budgetUsage(
        [budget],
        entries,
        now: DateTime(2026, 1, 10),
      ).single;
      expect(usage.dailyAllowance?.cents, (310000 - 100000) ~/ 22);
    });

    test('超支后排在前面', () {
      final entries = [
        expense(cents: 50000, at: jan, categoryId: 'exp_food_meal')
      ];
      const budgets = [
        Budget(
          categoryId: 'exp_food',
          limitCents: 100000,
          period: BudgetPeriod.monthly,
        ),
        Budget(
          categoryId: 'exp_food_meal',
          limitCents: 10000,
          period: BudgetPeriod.monthly,
        ),
      ];
      final usages = ReportEngine.budgetUsage(
        budgets,
        entries,
        now: DateTime(2026, 1, 20),
      );
      expect(usages.first.isOverBudget, isTrue);
    });
  });

  group('循环账单', () {
    test('月周期在区间内产生正确日期', () {
      const rule = RecurringRule(
        name: '房租',
        type: EntryTypeKind.expense,
        amountCents: 350000,
        frequency: RecurrenceFrequency.monthly,
        anchorDay: 5,
        categoryId: 'exp_housing_rent',
      );
      final occurrences = rule.occurrencesBetween(
        DateTime(2026, 1, 1),
        DateTime(2026, 4, 1),
      );
      expect(occurrences.map((d) => d.month), [1, 2, 3]);
      expect(occurrences.every((d) => d.day == 5), isTrue);
    });

    test('31 号锚定在小月自动落到月末', () {
      const rule = RecurringRule(
        name: '账单',
        type: EntryTypeKind.expense,
        amountCents: 10000,
        frequency: RecurrenceFrequency.monthly,
        anchorDay: 31,
      );
      final occurrences = rule.occurrencesBetween(
        DateTime(2026, 2, 1),
        DateTime(2026, 3, 1),
      );
      expect(occurrences.length, 1);
      expect(occurrences.first.day, 28, reason: '2026 年 2 月 28 天');
    });

    test('年周期使用锚定月', () {
      const rule = RecurringRule(
        name: '车险',
        type: EntryTypeKind.expense,
        amountCents: 500000,
        frequency: RecurrenceFrequency.yearly,
        anchorDay: 15,
        anchorMonth: 7,
      );
      final occurrences = rule.occurrencesBetween(
        DateTime(2026, 1, 1),
        DateTime(2028, 1, 1),
      );
      expect(occurrences.length, 2);
      expect(occurrences.every((d) => d.month == 7 && d.day == 15), isTrue);
    });

    test('停用的规则不产生发生日', () {
      const rule = RecurringRule(
        name: '订阅',
        type: EntryTypeKind.expense,
        amountCents: 2000,
        frequency: RecurrenceFrequency.monthly,
        anchorDay: 1,
        isActive: false,
      );
      expect(
        rule.occurrencesBetween(DateTime(2026, 1, 1), DateTime(2026, 2, 1)),
        isEmpty,
      );
    });

    test('nextOccurrence 与 daysUntilNext', () {
      const rule = RecurringRule(
        name: '房租',
        type: EntryTypeKind.expense,
        amountCents: 350000,
        frequency: RecurrenceFrequency.monthly,
        anchorDay: 5,
      );
      final next = rule.nextOccurrence(DateTime(2026, 1, 2));
      expect(next, DateTime(2026, 1, 5));
      expect(rule.daysUntilNext(DateTime(2026, 1, 2)), 3);
    });

    test('未来 N 天到期的账单排序', () {
      const rules = [
        RecurringRule(
          name: '房租',
          type: EntryTypeKind.expense,
          amountCents: 350000,
          frequency: RecurrenceFrequency.monthly,
          anchorDay: 20,
        ),
        RecurringRule(
          name: '订阅',
          type: EntryTypeKind.expense,
          amountCents: 2000,
          frequency: RecurrenceFrequency.monthly,
          anchorDay: 25,
        ),
      ];
      final upcoming = ReportEngine.upcomingRecurring(
        rules,
        now: DateTime(2026, 1, 18),
        daysAhead: 10,
      );
      expect(upcoming.length, 2);
      expect(upcoming.first.rule.name, '房租');
      expect(upcoming.first.daysUntil, 2);
    });
  });

  group('标签与日聚合', () {
    test('按标签汇总', () {
      final entries = [
        expense(cents: 10000, at: jan, tags: ['出差']),
        expense(cents: 20000, at: jan, tags: ['出差', '上海']),
        expense(cents: 5000, at: jan, tags: ['装修']),
      ];
      final byTag = ReportEngine.byTag(entries, start: jan, end: feb);
      expect(byTag.first.tag, '出差');
      expect(byTag.first.total.cents, 30000);
      expect(byTag.first.count, 2);
    });

    test('按天聚合', () {
      final entries = [
        expense(cents: 10000, at: DateTime(2026, 1, 5, 10)),
        expense(cents: 20000, at: DateTime(2026, 1, 5, 18)),
        expense(cents: 5000, at: DateTime(2026, 1, 6)),
      ];
      final daily = ReportEngine.dailyExpense(entries, start: jan, end: feb);
      expect(daily[DateTime(2026, 1, 5)], 30000);
      expect(daily[DateTime(2026, 1, 6)], 5000);
    });
  });
}
