import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:count_on_it/src/api/bookkeeping/bookkeeping_repository.dart';
import 'package:count_on_it/src/api/bookkeeping/budget.dart';
import 'package:count_on_it/src/api/bookkeeping/category.dart';
import 'package:count_on_it/src/api/bookkeeping/ledger_account.dart';
import 'package:count_on_it/src/api/bookkeeping/ledger_entry.dart';
import 'package:count_on_it/src/api/bookkeeping/money.dart';
import 'package:count_on_it/src/api/bookkeeping/report_engine.dart';
import 'package:count_on_it/src/api/database_service.dart';

/// 端到端场景：一个月的真实记账流程，验证报表数字与余额一致。
///
/// 这不是组件测试，而是「数据 -> 存储 -> 报表」的完整链路验证。
/// 记账软件最容易出错的地方就是：页面显示的数字和数据库里的钱对不上。
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseService.useTestDatabase('bookkeeping_e2e_test.db');
  });

  late BookkeepingRepository repo;

  setUp(() async {
    repo = BookkeepingRepository();
    final db = await DatabaseService().database;
    await db.delete('ledger_entry_splits');
    await db.delete('ledger_entries');
    await db.delete('ledger_accounts');
    await db.delete('ledger_budgets');
    await db.delete('ledger_recurring');
  });

  test('完整月度流程：收支、分账、报销、预算、余额全部自洽', () async {
    // ---- 建账户 ----
    final salaryCard = await repo.insertAccount(LedgerAccount(
      name: '工资卡',
      type: BookkeepingAccountType.debitCard,
      openingBalanceCents: 500000, // 5000 元
      createdAt: DateTime(2026, 1, 1),
    ));
    final creditCard = await repo.insertAccount(LedgerAccount(
      name: '信用卡',
      type: BookkeepingAccountType.creditCard,
      creditTerms: const CreditTerms(
        creditLimit: Money(2000000),
        billingDay: 5,
        dueDay: 20,
      ),
      createdAt: DateTime(2026, 1, 1),
    ));

    // ---- 1 月流水 ----
    // 工资收入 20000
    await repo.insertEntry(LedgerEntry(
      type: EntryType.income,
      amountCents: 2000000,
      occurredAt: DateTime(2026, 1, 10),
      accountId: salaryCard,
      categoryId: 'inc_salary',
    ));

    // 房租 3500
    await repo.insertEntry(LedgerEntry(
      type: EntryType.expense,
      amountCents: 350000,
      occurredAt: DateTime(2026, 1, 5),
      accountId: salaryCard,
      categoryId: 'exp_housing_rent',
    ));

    // 超市小票 120 元，分账：食品 80 + 日用品 40
    await repo.insertEntry(LedgerEntry(
      type: EntryType.expense,
      amountCents: 12000,
      occurredAt: DateTime(2026, 1, 8),
      accountId: salaryCard,
      merchant: '永辉超市',
      splits: const [
        EntrySplit(categoryId: 'exp_food_grocery', amountCents: 8000),
        EntrySplit(categoryId: 'exp_shopping_daily', amountCents: 4000),
      ],
    ));

    // 出差打车 300，待报销
    await repo.insertEntry(LedgerEntry(
      type: EntryType.expense,
      amountCents: 30000,
      occurredAt: DateTime(2026, 1, 12),
      accountId: creditCard,
      categoryId: 'exp_transport_taxi',
      reimbursement: ReimbursementStatus.submitted,
      tags: const ['出差'],
    ));

    // 信用卡还款 300 → 转账（不是支出）
    await repo.insertEntry(LedgerEntry(
      type: EntryType.transfer,
      amountCents: 30000,
      occurredAt: DateTime(2026, 1, 18),
      accountId: salaryCard,
      toAccountId: creditCard,
    ));

    // ---- 验余额 ----
    final accounts = await repo.loadAccounts();
    final salary = accounts.firstWhere((a) => a.id == salaryCard);
    final credit = accounts.firstWhere((a) => a.id == creditCard);

    // 工资卡：5000 + 20000 − 3500 − 120 − 300(还款) = 21080
    expect(salary.balance.cents, 2108000);
    // 信用卡：支出 300（欠款），还款 300 抵消 → 0
    expect(credit.balance.cents, 0);

    // ---- 验报表 ----
    final entries = await repo.loadEntries();
    final flow = ReportEngine.cashFlow(
      entries,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 2, 1),
    );

    // 支出：3500 + 120 + 300 = 3920（转账不计）
    expect(flow.expenseCents, 392000);
    expect(flow.incomeCents, 2000000);
    expect(flow.transferCents, 30000);
    expect(flow.pendingReimbursementCents, 30000);

    // 分类汇总（一级）：住房 3500 + 餐饮 80 + 购物 40 + 交通 300
    final byCategory = ReportEngine.byCategory(
      entries,
      flow: CategoryFlow.expense,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 2, 1),
    );
    expect(byCategory.totalCents, 392000);
    final housing =
        byCategory.items.firstWhere((i) => i.categoryId == 'exp_housing');
    expect(housing.amountCents, 350000);

    // ---- 验预算 ----
    await repo.insertBudget(const Budget(
      categoryId: 'exp_food',
      limitCents: 100000,
      period: BudgetPeriod.monthly,
    ));
    final budgets = await repo.loadBudgets();
    final usage = ReportEngine.budgetUsage(
      budgets,
      entries,
      now: DateTime(2026, 1, 15),
    ).single;
    expect(usage.spentCents, 8000, reason: '餐饮只包含分账里的食品 80 元');
    expect(usage.isOverBudget, isFalse);

    // ---- 验净资产 ----
    final worth = NetWorth.fromAccounts(accounts, asOf: DateTime(2026, 1, 31));
    // 资产 21080 + 负债 0
    expect(worth.netWorth.cents, 2108000);
  });

  test('删除一笔支出后，余额与报表同步回滚', () async {
    final account = await repo.insertAccount(LedgerAccount(
      name: '卡',
      type: BookkeepingAccountType.debitCard,
      openingBalanceCents: 100000,
      createdAt: DateTime(2026, 1, 1),
    ));

    final id = await repo.insertEntry(LedgerEntry(
      type: EntryType.expense,
      amountCents: 25000,
      occurredAt: DateTime(2026, 1, 5),
      accountId: account,
      categoryId: 'exp_food_meal',
    ));

    expect((await repo.loadAccount(account))!.balance.cents, 75000);

    await repo.deleteEntry(id);

    expect((await repo.loadAccount(account))!.balance.cents, 100000);
    final report = ReportEngine.byCategory(
      await repo.loadEntries(),
      flow: CategoryFlow.expense,
      start: DateTime(2026, 1, 1),
      end: DateTime(2026, 2, 1),
    );
    expect(report.totalCents, 0);
  });

  test('信用卡额度使用率随消费变化', () async {
    final card = await repo.insertAccount(LedgerAccount(
      name: '信用卡',
      type: BookkeepingAccountType.creditCard,
      creditTerms: const CreditTerms(
        creditLimit: Money(1000000),
        billingDay: 5,
        dueDay: 20,
      ),
      createdAt: DateTime(2026, 1, 1),
    ));

    await repo.insertEntry(LedgerEntry(
      type: EntryType.expense,
      amountCents: 850000, // 用掉 85% 额度
      occurredAt: DateTime(2026, 1, 5),
      accountId: card,
      categoryId: 'exp_shopping_digital',
    ));

    final loaded = (await repo.loadAccount(card))!;
    expect(loaded.utilization, closeTo(0.85, 1e-9));
    expect(loaded.availableCredit!.cents, 150000);
    expect(loaded.utilization! > 0.8, isTrue, reason: '是否触发警示阈值');
  });
}
