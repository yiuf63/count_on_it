/// 报表计算：分类汇总、趋势、现金流、资产负债。
///
/// 全部是纯函数：输入 [LedgerEntry] 列表，输出可直接渲染的结构。
/// 不碰数据库、不碰 Flutter，便于单测与复用（Web/App 同一套）。
library;

import 'money.dart';
import 'budget.dart';
import 'category.dart';
import 'ledger_account.dart';
import 'ledger_entry.dart';

/// 一个分类的汇总。
class CategoryTotal {
  const CategoryTotal({
    required this.categoryId,
    required this.name,
    required this.pathLabel,
    required this.amountCents,
    required this.count,
    required this.share,
    this.taxHint,
  });

  final String categoryId;
  final String name;
  final String pathLabel;
  final int amountCents;
  final int count;

  /// 占该维度总额的比例 0~1。
  final double share;

  final TaxHint? taxHint;

  Money get amount => Money(amountCents);

  double get sharePercent => share * 100;
}

/// 汇总结果。
class CategoryReport {
  const CategoryReport({
    required this.flow,
    required this.totalCents,
    required this.items,
    required this.rangeStart,
    required this.rangeEnd,
  });

  final CategoryFlow flow;
  final int totalCents;

  /// 按金额降序。
  final List<CategoryTotal> items;

  final DateTime rangeStart;
  final DateTime rangeEnd;

  Money get total => Money(totalCents);

  bool get isEmpty => items.isEmpty;

  /// 前 N 项合计占总额的比例（用于「前 3 类占了 X%」）。
  double topShare(int n) {
    if (totalCents == 0) return 0;
    final top = items.take(n).fold<int>(0, (s, i) => s + i.amountCents);
    return top / totalCents;
  }
}

/// 月度趋势中的一个月。
class MonthlyPoint {
  const MonthlyPoint({
    required this.month,
    required this.expenseCents,
    required this.incomeCents,
  });

  /// 该月首日。
  final DateTime month;
  final int expenseCents;
  final int incomeCents;

  Money get expense => Money(expenseCents);
  Money get income => Money(incomeCents);

  /// 结余 = 收入 − 支出。
  Money get net => Money(incomeCents - expenseCents);
}

/// 现金流汇总。
class CashFlowSummary {
  const CashFlowSummary({
    required this.rangeStart,
    required this.rangeEnd,
    required this.expenseCents,
    required this.incomeCents,
    required this.transferCents,
    required this.pendingReimbursementCents,
  });

  final DateTime rangeStart;
  final DateTime rangeEnd;
  final int expenseCents;
  final int incomeCents;
  final int transferCents;

  /// 待报销的垫付金额（已从支出中扣除，单独展示）。
  final int pendingReimbursementCents;

  Money get expense => Money(expenseCents);
  Money get income => Money(incomeCents);
  Money get transfer => Money(transferCents);
  Money get pendingReimbursement => Money(pendingReimbursementCents);

  /// 结余。
  Money get net => Money(incomeCents - expenseCents);

  /// 储蓄率 = 结余 / 收入。
  double get savingsRate => incomeCents <= 0 ? 0 : net.cents / incomeCents;
}

/// 报表计算器。
class ReportEngine {
  const ReportEngine._();

  /// 按月/季/年等区间筛选条目（含首日、不含末日）。
  static List<LedgerEntry> inRange(
    List<LedgerEntry> entries,
    DateTime start,
    DateTime end,
  ) {
    return entries
        .where(
            (e) => !e.occurredAt.isBefore(start) && e.occurredAt.isBefore(end))
        .toList();
  }

  /// 分类汇总。
  ///
  /// [level] 为 1 时按一级分类归并（把二级分类的支出记到父分类），
  /// 为 2 时按二级分类明细展示。
  ///
  /// 分账条目的每个分账分别计入各自分类，不会重复计总额。
  static CategoryReport byCategory(
    List<LedgerEntry> entries, {
    required CategoryFlow flow,
    required DateTime start,
    required DateTime end,
    int level = 1,
  }) {
    final relevantType =
        flow == CategoryFlow.expense ? EntryType.expense : EntryType.income;

    final totals = <String, int>{};
    final counts = <String, int>{};

    for (final entry in entries) {
      if (entry.type != relevantType) continue;
      if (entry.occurredAt.isBefore(start) || !entry.occurredAt.isBefore(end)) {
        continue;
      }

      if (entry.isSplit) {
        for (final split in entry.splits) {
          final key = _resolveCategoryKey(split.categoryId, level);
          totals.update(key, (v) => v + split.amountCents,
              ifAbsent: () => split.amountCents);
          counts.update(key, (v) => v + 1, ifAbsent: () => 1);
        }
      } else {
        final categoryId = entry.categoryId;
        if (categoryId == null) continue;
        final key = _resolveCategoryKey(categoryId, level);
        // 已报销的支出不计入实际花费
        final amount = entry.selfPaidAmount.cents;
        if (amount == 0) continue;
        totals.update(key, (v) => v + amount, ifAbsent: () => amount);
        counts.update(key, (v) => v + 1, ifAbsent: () => 1);
      }
    }

    final totalCents = totals.values.fold<int>(0, (s, v) => s + v);
    final items = <CategoryTotal>[];
    for (final entry in totals.entries) {
      final category = CategoryCatalog.byId(entry.key);
      items.add(CategoryTotal(
        categoryId: entry.key,
        name: category?.name ?? '未分类',
        pathLabel: CategoryCatalog.pathLabel(entry.key),
        amountCents: entry.value,
        count: counts[entry.key] ?? 0,
        share: totalCents == 0 ? 0 : entry.value / totalCents,
        taxHint: category?.taxHint,
      ));
    }
    items.sort((a, b) => b.amountCents.compareTo(a.amountCents));

    return CategoryReport(
      flow: flow,
      totalCents: totalCents,
      items: items,
      rangeStart: start,
      rangeEnd: end,
    );
  }

  static String _resolveCategoryKey(String categoryId, int level) {
    if (level <= 1) {
      final category = CategoryCatalog.byId(categoryId);
      if (category?.parentId != null) return category!.parentId!;
    }
    return categoryId;
  }

  /// 最近 [months] 个月的收支趋势（含当月）。
  static List<MonthlyPoint> monthlyTrend(
    List<LedgerEntry> entries, {
    DateTime? now,
    int months = 6,
  }) {
    final today = now ?? DateTime.now();
    final result = <MonthlyPoint>[];

    for (var i = months - 1; i >= 0; i--) {
      final monthStart = DateTime(today.year, today.month - i, 1);
      final monthEnd = DateTime(monthStart.year, monthStart.month + 1, 1);

      var expense = 0;
      var income = 0;
      for (final entry in entries) {
        if (entry.occurredAt.isBefore(monthStart) ||
            !entry.occurredAt.isBefore(monthEnd)) {
          continue;
        }
        switch (entry.type) {
          case EntryType.expense:
            expense += entry.selfPaidAmount.cents;
          case EntryType.income:
            income += entry.amountCents;
          case EntryType.transfer:
          case EntryType.adjustment:
            break;
        }
      }
      result.add(MonthlyPoint(
        month: monthStart,
        expenseCents: expense,
        incomeCents: income,
      ));
    }
    return result;
  }

  /// 现金流汇总。
  static CashFlowSummary cashFlow(
    List<LedgerEntry> entries, {
    required DateTime start,
    required DateTime end,
  }) {
    var expense = 0;
    var income = 0;
    var transfer = 0;
    var pendingReimburse = 0;

    for (final entry in entries) {
      if (entry.occurredAt.isBefore(start) || !entry.occurredAt.isBefore(end)) {
        continue;
      }
      switch (entry.type) {
        case EntryType.expense:
          expense += entry.selfPaidAmount.cents;
          if (entry.reimbursement == ReimbursementStatus.pending ||
              entry.reimbursement == ReimbursementStatus.submitted) {
            pendingReimburse += entry.amountCents;
          }
        case EntryType.income:
          income += entry.amountCents;
        case EntryType.transfer:
          transfer += entry.amountCents;
        case EntryType.adjustment:
          // 调整不影响收支统计
          break;
      }
    }

    return CashFlowSummary(
      rangeStart: start,
      rangeEnd: end,
      expenseCents: expense,
      incomeCents: income,
      transferCents: transfer,
      pendingReimbursementCents: pendingReimburse,
    );
  }

  /// 按天聚合（用于日历热力或日支出曲线）。
  static Map<DateTime, int> dailyExpense(
    List<LedgerEntry> entries, {
    required DateTime start,
    required DateTime end,
  }) {
    final result = <DateTime, int>{};
    for (final entry in entries) {
      if (entry.type != EntryType.expense) continue;
      if (entry.occurredAt.isBefore(start) || !entry.occurredAt.isBefore(end)) {
        continue;
      }
      final day = DateTime(
          entry.occurredAt.year, entry.occurredAt.month, entry.occurredAt.day);
      final amount = entry.selfPaidAmount.cents;
      if (amount == 0) continue;
      result.update(day, (v) => v + amount, ifAbsent: () => amount);
    }
    return result;
  }

  /// 按标签汇总。
  static List<({String tag, Money total, int count})> byTag(
    List<LedgerEntry> entries, {
    required DateTime start,
    required DateTime end,
  }) {
    final totals = <String, int>{};
    final counts = <String, int>{};
    for (final entry in entries) {
      if (entry.type != EntryType.expense) continue;
      if (entry.occurredAt.isBefore(start) || !entry.occurredAt.isBefore(end)) {
        continue;
      }
      final amount = entry.selfPaidAmount.cents;
      if (amount == 0) continue;
      for (final tag in entry.tags) {
        final key = tag.trim();
        if (key.isEmpty) continue;
        totals.update(key, (v) => v + amount, ifAbsent: () => amount);
        counts.update(key, (v) => v + 1, ifAbsent: () => 1);
      }
    }
    final list = totals.entries
        .map((e) => (
              tag: e.key,
              total: Money(e.value),
              count: counts[e.key] ?? 0,
            ))
        .toList();
    list.sort((a, b) => b.total.compareTo(a.total));
    return list;
  }

  /// 计算预算使用情况。
  ///
  /// 预算覆盖子分类：`exp_food` 的预算包含 `exp_food_takeout` 的支出。
  static List<BudgetUsage> budgetUsage(
    List<Budget> budgets,
    List<LedgerEntry> entries, {
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final result = <BudgetUsage>[];

    for (final budget in budgets) {
      if (!budget.isActive) continue;
      final range = budget.periodRange(today);
      if (budget.startsOn != null && budget.startsOn!.isAfter(range.end)) {
        continue;
      }

      var spent = 0;
      for (final entry in entries) {
        if (entry.type != EntryType.expense) continue;
        if (entry.occurredAt.isBefore(range.start) ||
            !entry.occurredAt.isBefore(range.end)) {
          continue;
        }
        if (entry.isSplit) {
          for (final split in entry.splits) {
            if (categoryCoveredBy(split.categoryId, budget.categoryId)) {
              spent += split.amountCents;
            }
          }
        } else {
          final categoryId = entry.categoryId;
          if (categoryId == null) continue;
          if (categoryCoveredBy(categoryId, budget.categoryId)) {
            spent += entry.selfPaidAmount.cents;
          }
        }
      }

      result.add(BudgetUsage(
        budget: budget,
        spentCents: spent,
        rangeStart: range.start,
        rangeEnd: range.end,
        asOf: today,
      ));
    }

    // 超支的排前面，其次按使用率降序
    result.sort((a, b) {
      if (a.isOverBudget != b.isOverBudget) return a.isOverBudget ? -1 : 1;
      return b.ratio.compareTo(a.ratio);
    });
    return result;
  }

  /// 净资产。
  static NetWorth netWorth(List<LedgerAccount> accounts, {DateTime? asOf}) =>
      NetWorth.fromAccounts(accounts, asOf: asOf);

  /// 待处理的循环账单（[daysAhead] 天内到期）。
  static List<({RecurringRule rule, DateTime dueDate, int daysUntil})>
      upcomingRecurring(
    List<RecurringRule> rules, {
    DateTime? now,
    int daysAhead = 7,
  }) {
    final today = now ?? DateTime.now();
    final horizon = DateTime(today.year, today.month, today.day)
        .add(Duration(days: daysAhead));
    final result = <({RecurringRule rule, DateTime dueDate, int daysUntil})>[];

    for (final rule in rules) {
      if (!rule.isActive) continue;
      final occurrences = rule.occurrencesBetween(
          DateTime(today.year, today.month, today.day), horizon);
      if (occurrences.isEmpty) continue;
      for (final due in occurrences) {
        final days =
            due.difference(DateTime(today.year, today.month, today.day)).inDays;
        result.add((rule: rule, dueDate: due, daysUntil: days));
      }
    }
    result.sort((a, b) => a.daysUntil.compareTo(b.daysUntil));
    return result;
  }
}
