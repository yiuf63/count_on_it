import 'package:flutter/foundation.dart';

import '../api/bookkeeping/bookkeeping_repository.dart';
import '../api/bookkeeping/budget.dart';
import '../api/bookkeeping/ledger_account.dart';
import '../api/bookkeeping/ledger_entry.dart';
import '../api/bookkeeping/money.dart';

/// 演示数据种子：仅在 `--dart-define=SEED_DEMO=true` 构建时启用。
///
/// 用途：设计评审需要「有真实数据的主状态」截图，而 Flutter Web 的
/// canvas 渲染让 Playwright 难以可靠点击表单。这个入口只写本地
/// IndexedDB，不进生产构建。
Future<void> seedDemoDataIfEnabled(BookkeepingRepository repo) async {
  if (!const bool.fromEnvironment('SEED_DEMO')) return;
  if (kReleaseMode && !const bool.fromEnvironment('SEED_DEMO')) return;

  final existing = await repo.loadAccounts();
  if (existing.isNotEmpty) return;

  final now = DateTime.now();
  final salaryCard = await repo.insertAccount(LedgerAccount(
    name: '招行借记卡',
    type: BookkeepingAccountType.debitCard,
    openingBalanceCents: 2860000,
    createdAt: now,
  ));
  final credit = await repo.insertAccount(LedgerAccount(
    name: '招行信用卡',
    type: BookkeepingAccountType.creditCard,
    creditTerms: const CreditTerms(
      creditLimit: Money(5000000),
      billingDay: 5,
      dueDay: 20,
    ),
    createdAt: now,
  ));
  await repo.insertAccount(LedgerAccount(
    name: '公积金账户',
    type: BookkeepingAccountType.housingFund,
    openingBalanceCents: 1280000,
    createdAt: now,
  ));

  // 一律落在「本月内」，且不晚于今天：月初跑种子数据时也要有内容，
  // 否则本月概览全是 0，看不出设计效果。
  DateTime thisMonth(int dayOfMonth, {int hour = 12}) {
    final lastDay = DateTime(now.year, now.month + 1, 0).day;
    var day = dayOfMonth.clamp(1, lastDay);
    if (day > now.day) day = now.day;
    return DateTime(now.year, now.month, day, hour);
  }

  Future<void> addExpense(int daysAgo, String categoryId, int yuan,
      {String? merchant, int? accountId, List<String> tags = const []}) {
    return repo.insertEntry(LedgerEntry(
      type: EntryType.expense,
      amountCents: yuan * 100,
      occurredAt: thisMonth(now.day - daysAgo),
      accountId: accountId ?? salaryCard,
      categoryId: categoryId,
      merchant: merchant,
      tags: tags,
    ));
  }

  await repo.insertEntry(LedgerEntry(
    type: EntryType.income,
    amountCents: 2380000,
    occurredAt: thisMonth(1),
    accountId: salaryCard,
    categoryId: 'inc_salary',
    merchant: '公司',
  ));

  await addExpense(11, 'exp_housing_rent', 4200, merchant: '房东');
  await addExpense(9, 'exp_food_grocery', 186, merchant: '永辉超市');
  await addExpense(8, 'exp_food_meal', 58, merchant: '兰州拉面');
  await addExpense(7, 'exp_transport_taxi', 34, merchant: '滴滴出行');
  await addExpense(6, 'exp_food_coffee', 32, merchant: 'Manner');
  await addExpense(5, 'exp_health_medical', 268, merchant: '社区医院');
  await addExpense(4, 'exp_transport_fuel', 420, merchant: '中石化');
  await addExpense(3, 'exp_shopping_daily', 139, merchant: '无印良品');
  await addExpense(2, 'exp_food_takeout', 46, merchant: '美团外卖');
  await addExpense(1, 'exp_entertainment', 120, merchant: '万达影城');
  await addExpense(1, 'exp_transport_taxi', 268,
      merchant: '滴滴出行', accountId: credit, tags: const ['出差']);

  await repo.insertBudget(const Budget(
    categoryId: 'exp_food',
    limitCents: 200000,
    period: BudgetPeriod.monthly,
  ));
  await repo.insertBudget(const Budget(
    categoryId: 'exp_shopping',
    limitCents: 80000,
    period: BudgetPeriod.monthly,
  ));

  await repo.insertRecurring(RecurringRule(
    name: '房租',
    type: EntryTypeKind.expense,
    amountCents: 420000,
    frequency: RecurrenceFrequency.monthly,
    anchorDay: 5,
    categoryId: 'exp_housing_rent',
    accountId: salaryCard,
  ));
  await repo.insertRecurring(RecurringRule(
    name: '视频会员',
    type: EntryTypeKind.expense,
    amountCents: 2500,
    frequency: RecurrenceFrequency.monthly,
    anchorDay: 18,
    categoryId: 'exp_entertainment',
    accountId: credit,
  ));
}
