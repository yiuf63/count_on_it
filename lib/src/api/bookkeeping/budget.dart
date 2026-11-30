/// 预算与循环账单。
///
/// ## 为什么这两件事必须一起做
///
/// 现代人的支出结构里有大量「周期性固定支出」：房租、房贷、会员订阅、
/// 保险、学费、还款。手工记账最容易漏的就是这些——而它们恰恰是
/// 决定现金流的主要部分。
///
/// 反过来，只有「记了账」没有「预算」，记账软件就只是流水账本，
/// 用户看不到「这个月还能花多少」。
///
/// 所以这里把两者放在一起：
/// - [Budget] 管**额度**（按分类、按月/季/年）
/// - [RecurringRule] 管**预期**（固定周期的支出/收入，可自动生成待确认账单）
///
/// 两者都是纯数据 + 纯计算，不碰数据库与 UI，便于单测。
library;

import 'category.dart';
import 'money.dart';

/// 预算周期。
enum BudgetPeriod {
  weekly('周', days: 7, months: 0),
  monthly('月', days: 0, months: 1),
  quarterly('季', days: 0, months: 3),
  yearly('年', days: 0, months: 12);

  const BudgetPeriod(this.label, {required this.days, required this.months});

  final String label;
  final int days;
  final int months;
}

/// 一条预算。
class Budget {
  const Budget({
    this.id,
    required this.categoryId,
    required this.limitCents,
    required this.period,
    this.startsOn,
    this.note,
    this.isActive = true,
  });

  final int? id;

  /// 预算覆盖的分类 id。可以是二级分类（如「餐饮 / 外卖」）。
  ///
  /// 一级分类的预算自动包含其全部子分类支出，见 [BudgetUsage.covering]。
  final String categoryId;

  /// 预算额度。
  final int limitCents;

  final BudgetPeriod period;

  /// 生效起始日；为空表示从一开始。
  final DateTime? startsOn;

  final String? note;
  final bool isActive;

  Money get limit => Money(limitCents);

  /// 本周期区间。
  ///
  /// [now] 落在哪个周期，就返回该周期的起止（含首日、不含末日）。
  ({DateTime start, DateTime end}) periodRange(DateTime now) {
    final day = DateTime(now.year, now.month, now.day);
    switch (period) {
      case BudgetPeriod.weekly:
        // 周一为一周开始
        final start = day.subtract(Duration(days: day.weekday - 1));
        return (start: start, end: start.add(const Duration(days: 7)));
      case BudgetPeriod.monthly:
        final start = DateTime(now.year, now.month, 1);
        return (start: start, end: DateTime(now.year, now.month + 1, 1));
      case BudgetPeriod.quarterly:
        final quarterStartMonth = ((now.month - 1) ~/ 3) * 3 + 1;
        final start = DateTime(now.year, quarterStartMonth, 1);
        return (
          start: start,
          end: DateTime(now.year, quarterStartMonth + 3, 1)
        );
      case BudgetPeriod.yearly:
        return (
          start: DateTime(now.year, 1, 1),
          end: DateTime(now.year + 1, 1, 1)
        );
    }
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (id != null) 'id': id,
        'category_id': categoryId,
        'limit_cents': limitCents,
        'period': period.name,
        if (startsOn != null) 'starts_on': startsOn!.toIso8601String(),
        if (note != null) 'note': note,
        'is_active': isActive,
      };

  factory Budget.fromJson(Map<String, dynamic> json) => Budget(
        id: (json['id'] as num?)?.toInt(),
        categoryId: json['category_id'] as String,
        limitCents: (json['limit_cents'] as num).toInt(),
        period: BudgetPeriod.values.firstWhere(
          (p) => p.name == json['period'],
          orElse: () => BudgetPeriod.monthly,
        ),
        startsOn: json['starts_on'] != null
            ? DateTime.tryParse(json['starts_on'] as String)
            : null,
        note: json['note'] as String?,
        isActive: json['is_active'] as bool? ?? true,
      );
}

/// 预算使用情况。
class BudgetUsage {
  const BudgetUsage({
    required this.budget,
    required this.spentCents,
    required this.rangeStart,
    required this.rangeEnd,
    required this.asOf,
  });

  final Budget budget;
  final int spentCents;
  final DateTime rangeStart;
  final DateTime rangeEnd;
  final DateTime asOf;

  Money get spent => Money(spentCents);
  Money get limit => budget.limit;
  Money get remaining => limit - spent;

  /// 使用率（可能超过 1）。
  double get ratio =>
      budget.limitCents == 0 ? 0 : spentCents / budget.limitCents;

  /// 是否超支。
  bool get isOverBudget => spentCents > budget.limitCents;

  /// 周期已过比例（用于判断「花得快不快」）。
  double get elapsedRatio {
    final total = rangeEnd.difference(rangeStart).inDays;
    if (total <= 0) return 1;
    final elapsed = asOf.difference(rangeStart).inDays.clamp(0, total);
    return elapsed / total;
  }

  /// 按当前速度到周期末的超支预估。
  ///
  /// 前 10% 时间内数据太少，不做外推（返回 null），避免「第 1 天花了 200 元
  /// 就预估月底花 6000」这种噪音。
  Money? get projectedOverspend {
    final elapsed = elapsedRatio;
    if (elapsed < 0.1) return null;
    final projected = spentCents / elapsed;
    final delta = projected - budget.limitCents;
    return delta > 0 ? Money(delta.round()) : Money.zero;
  }

  /// 建议的每日可花额度（剩余天数均摊剩余额度）。
  Money? get dailyAllowance {
    final total = rangeEnd.difference(rangeStart).inDays;
    final elapsed = asOf.difference(rangeStart).inDays.clamp(0, total);
    final remainingDays = total - elapsed;
    if (remainingDays <= 0) return null;
    final remainingCents = budget.limitCents - spentCents;
    if (remainingCents <= 0) return Money.zero;
    return Money(remainingCents ~/ remainingDays);
  }
}

/// 判断某个分类 id 是否被预算覆盖（含父分类）。
///
/// 「餐饮」的预算要覆盖「餐饮 / 外卖」的支出。
bool categoryCoveredBy(String entryCategoryId, String budgetCategoryId) {
  if (entryCategoryId == budgetCategoryId) return true;
  final category = CategoryCatalog.byId(entryCategoryId);
  if (category == null) return false;
  // 逐级向上找父分类
  var parentId = category.parentId;
  while (parentId != null) {
    if (parentId == budgetCategoryId) return true;
    parentId = CategoryCatalog.byId(parentId)?.parentId;
  }
  return false;
}

/// 循环账单周期。
enum RecurrenceFrequency {
  daily('每天'),
  weekly('每周'),
  monthly('每月'),
  quarterly('每季'),
  yearly('每年');

  const RecurrenceFrequency(this.label);
  final String label;
}

/// 循环账单规则：房租、订阅、还款这类固定周期的收支。
///
/// 它的作用是**提醒 + 一键记账**，不是自动扣款：
/// 软件不该替用户记账，但应该知道「这个月 5 号还要交 3500 房租」。
class RecurringRule {
  const RecurringRule({
    this.id,
    required this.name,
    required this.type,
    required this.amountCents,
    required this.frequency,
    required this.anchorDay,
    this.anchorMonth = 1,
    this.categoryId,
    this.accountId,
    this.startDate,
    this.endDate,
    this.isActive = true,
    this.autoRemind = true,
    this.note,
  });

  final int? id;
  final String name;

  /// 支出 / 收入。
  final EntryTypeKind type;

  final int amountCents;
  final RecurrenceFrequency frequency;

  /// 锚定日（每月几号 / 每周几）。月/季/年周期用它。
  final int anchorDay;

  /// 锚定月（1~12），仅年周期使用。
  ///
  /// 年缴的保险、学费、年费都发生在特定月份，不能假设都是一月。
  final int anchorMonth;

  final String? categoryId;
  final int? accountId;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isActive;
  final bool autoRemind;
  final String? note;

  Money get amount => Money(amountCents);

  bool isDueBetween(DateTime start, DateTime end) {
    if (!isActive) return false;
    final occurrences = occurrencesBetween(start, end);
    return occurrences.isNotEmpty;
  }

  /// 区间内的所有发生日期。
  List<DateTime> occurrencesBetween(DateTime start, DateTime end) {
    if (!isActive) return const [];
    final results = <DateTime>[];
    final from =
        startDate != null && startDate!.isAfter(start) ? startDate! : start;

    void addIfInRange(DateTime d) {
      if (d.isBefore(start) || !d.isBefore(end)) return;
      if (endDate != null && d.isAfter(endDate!)) return;
      if (d.isBefore(from)) return;
      results.add(DateTime(d.year, d.month, d.day));
    }

    switch (frequency) {
      case RecurrenceFrequency.daily:
        var cursor = DateTime(from.year, from.month, from.day);
        while (cursor.isBefore(end)) {
          addIfInRange(cursor);
          cursor = cursor.add(const Duration(days: 1));
        }
      case RecurrenceFrequency.weekly:
        // anchorDay: 1=周一 … 7=周日
        var cursor = DateTime(from.year, from.month, from.day);
        while (cursor.isBefore(end)) {
          if (cursor.weekday == anchorDay.clamp(1, 7)) addIfInRange(cursor);
          cursor = cursor.add(const Duration(days: 1));
        }
      case RecurrenceFrequency.monthly:
        var cursor = DateTime(from.year, from.month, 1);
        while (cursor.isBefore(end)) {
          final day =
              anchorDay.clamp(1, _daysInMonth(cursor.year, cursor.month));
          addIfInRange(DateTime(cursor.year, cursor.month, day));
          cursor = DateTime(cursor.year, cursor.month + 1, 1);
        }
      case RecurrenceFrequency.quarterly:
        var cursor = DateTime(from.year, from.month, 1);
        while (cursor.isBefore(end)) {
          final day =
              anchorDay.clamp(1, _daysInMonth(cursor.year, cursor.month));
          addIfInRange(DateTime(cursor.year, cursor.month, day));
          cursor = DateTime(cursor.year, cursor.month + 3, 1);
        }
      case RecurrenceFrequency.yearly:
        final month = anchorMonth.clamp(1, 12);
        var cursor = DateTime(from.year, 1, 1);
        while (cursor.isBefore(end)) {
          final day = anchorDay.clamp(1, _daysInMonth(cursor.year, month));
          addIfInRange(DateTime(cursor.year, month, day));
          cursor = DateTime(cursor.year + 1, 1, 1);
        }
    }
    results.sort();
    return results;
  }

  /// 下一次发生日期（含今天）。
  DateTime? nextOccurrence(DateTime now) {
    final horizon = DateTime(now.year, now.month + 1, now.day)
        .add(const Duration(days: 370));
    final list =
        occurrencesBetween(DateTime(now.year, now.month, now.day), horizon);
    return list.isEmpty ? null : list.first;
  }

  /// 距下次发生的天数。
  int? daysUntilNext(DateTime now) {
    final next = nextOccurrence(now);
    if (next == null) return null;
    final today = DateTime(now.year, now.month, now.day);
    return next.difference(today).inDays;
  }

  static int _daysInMonth(int year, int month) =>
      DateTime(year, month + 1, 0).day;

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (id != null) 'id': id,
        'name': name,
        'type': type.name,
        'amount_cents': amountCents,
        'frequency': frequency.name,
        'anchor_day': anchorDay,
        'anchor_month': anchorMonth,
        if (categoryId != null) 'category_id': categoryId,
        if (accountId != null) 'account_id': accountId,
        if (startDate != null) 'start_date': startDate!.toIso8601String(),
        if (endDate != null) 'end_date': endDate!.toIso8601String(),
        'is_active': isActive,
        'auto_remind': autoRemind,
        if (note != null) 'note': note,
      };

  factory RecurringRule.fromJson(Map<String, dynamic> json) => RecurringRule(
        id: (json['id'] as num?)?.toInt(),
        name: json['name'] as String,
        type: EntryTypeKind.values.firstWhere(
          (t) => t.name == json['type'],
          orElse: () => EntryTypeKind.expense,
        ),
        amountCents: (json['amount_cents'] as num).toInt(),
        frequency: RecurrenceFrequency.values.firstWhere(
          (f) => f.name == json['frequency'],
          orElse: () => RecurrenceFrequency.monthly,
        ),
        anchorDay: (json['anchor_day'] as num).toInt(),
        anchorMonth: (json['anchor_month'] as num?)?.toInt() ?? 1,
        categoryId: json['category_id'] as String?,
        accountId: (json['account_id'] as num?)?.toInt(),
        startDate: json['start_date'] != null
            ? DateTime.tryParse(json['start_date'] as String)
            : null,
        endDate: json['end_date'] != null
            ? DateTime.tryParse(json['end_date'] as String)
            : null,
        isActive: json['is_active'] as bool? ?? true,
        autoRemind: json['auto_remind'] as bool? ?? true,
        note: json['note'] as String?,
      );
}

/// 循环账单允许的收支方向（转账不参与循环）。
enum EntryTypeKind {
  expense('支出'),
  income('收入');

  const EntryTypeKind(this.label);
  final String label;
}
