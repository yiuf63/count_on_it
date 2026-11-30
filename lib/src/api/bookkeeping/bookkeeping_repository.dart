/// 记账域仓储：账户、条目、分账、预算、循环账单的持久化。
///
/// 与 [DatabaseService] 分开的原因：那个类已经 900+ 行，混了税率表、
/// 旧记账流、离线队列、会话等五六种关注点。新记账域的读写集中在这里，
/// 便于单测与后续替换存储实现。
///
/// 金额一律以整数分落库；`ledger_entries.tags` 存 JSON 数组字符串。
library;

import 'dart:convert';

import 'package:sqflite/sqflite.dart' hide Transaction;

import '../database_service.dart';
import 'budget.dart';
import 'ledger_account.dart';
import 'ledger_entry.dart';
import 'money.dart';

/// 记账仓储。
class BookkeepingRepository {
  BookkeepingRepository({DatabaseService? database})
      : _db = database ?? DatabaseService();

  final DatabaseService _db;

  Future<Database> get _database async => _db.database;

  // ===========================================================================
  // 账户
  // ===========================================================================

  Future<List<LedgerAccount>> loadAccounts(
      {bool includeArchived = false}) async {
    final db = await _database;
    final rows = await db.query(
      'ledger_accounts',
      where: includeArchived ? null : 'is_archived = 0',
      orderBy: 'is_default DESC, id ASC',
    );
    return rows.map(_accountFromRow).toList();
  }

  Future<LedgerAccount?> loadAccount(int id) async {
    final db = await _database;
    final rows =
        await db.query('ledger_accounts', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return _accountFromRow(rows.first);
  }

  Future<int> insertAccount(LedgerAccount account) async {
    final db = await _database;
    return db.insert('ledger_accounts', _accountToRow(account));
  }

  Future<void> updateAccount(LedgerAccount account) async {
    final db = await _database;
    final id = account.id;
    if (id == null) throw ArgumentError('更新账户需要 id');
    await db.update('ledger_accounts', _accountToRow(account),
        where: 'id = ?', whereArgs: [id]);
  }

  /// 归档账户（软删除）。
  ///
  /// 不物理删除：账户被删后历史条目就失去归属，报表会断。
  Future<void> archiveAccount(int id) async {
    final db = await _database;
    await db.update('ledger_accounts', {'is_archived': 1},
        where: 'id = ?', whereArgs: [id]);
  }

  /// 把指定账户设为默认（其余取消）。
  Future<void> setDefaultAccount(int id) async {
    final db = await _database;
    await db.transaction((txn) async {
      await txn.update('ledger_accounts', {'is_default': 0},
          where: 'is_default = ?', whereArgs: [1]);
      await txn.update('ledger_accounts', {'is_default': 1},
          where: 'id = ?', whereArgs: [id]);
    });
  }

  /// 依据全部条目重算账户余额。
  ///
  /// 记账软件的核心不变量：**余额 = 期初 + 所有流水**。
  /// 任何时候余额对不上，都应该是这个函数没跑或者跑错了，
  /// 而不是靠手工改余额。
  Future<void> recalculateBalances() async {
    final db = await _database;
    final accounts = await loadAccounts(includeArchived: true);
    final entries = await loadEntries();

    final balances = <int, int>{
      for (final a in accounts) a.id!: a.openingBalanceCents,
    };

    /// 账户余额方向。
    ///
    /// 这是记账里最容易搞错的一点：**负债账户的余额是"欠款"**，
    /// 消费让欠款变多（+），还款让欠款变少（−）；
    /// 资产账户正好相反。所以金额必须按账户类型取反，
    /// 不能简单地对所有账户做加减。
    bool isLiability(int accountId) {
      final account = accounts.firstWhere(
        (a) => a.id == accountId,
        orElse: () => accounts.first,
      );
      return account.kind == AccountKind.liability;
    }

    /// 资产：支出为负、收入为正；负债：支出为正（欠款增加）、收入为负（还款）。
    void applyAmount(int accountId, int cents, {required bool isDebit}) {
      // isDebit=true 表示"这笔钱从该账户流出"（支出、转出）
      final liability = isLiability(accountId);
      final signed = isDebit == liability ? cents : -cents;
      balances.update(accountId, (v) => v + signed, ifAbsent: () => signed);
    }

    for (final entry in entries) {
      switch (entry.type) {
        case EntryType.expense:
          final accountId = entry.accountId;
          if (accountId != null) {
            applyAmount(accountId, entry.amountCents, isDebit: true);
          }
        case EntryType.income:
          final accountId = entry.accountId;
          if (accountId != null) {
            applyAmount(accountId, entry.amountCents, isDebit: false);
          }
        case EntryType.transfer:
          final from = entry.accountId;
          final to = entry.toAccountId;
          if (from != null) {
            applyAmount(from, entry.amountCents, isDebit: true);
          }
          if (to != null) {
            applyAmount(to, entry.amountCents, isDebit: false);
          }
        case EntryType.adjustment:
          final accountId = entry.accountId;
          if (accountId != null) {
            applyAmount(accountId, entry.amountCents, isDebit: false);
          }
      }
    }

    await db.transaction((txn) async {
      for (final account in accounts) {
        final newBalance = balances[account.id] ?? account.openingBalanceCents;
        if (newBalance == account.currentBalanceCents) continue;
        await txn.update(
          'ledger_accounts',
          {'current_balance_cents': newBalance},
          where: 'id = ?',
          whereArgs: [account.id],
        );
      }
    });
  }

  // ===========================================================================
  // 条目
  // ===========================================================================

  Future<List<LedgerEntry>> loadEntries({
    DateTime? start,
    DateTime? end,
    int? limit,
    EntryType? type,
  }) async {
    final db = await _database;
    final whereParts = <String>[];
    final args = <Object?>[];
    if (start != null) {
      whereParts.add('occurred_at >= ?');
      args.add(start.toIso8601String());
    }
    if (end != null) {
      whereParts.add('occurred_at < ?');
      args.add(end.toIso8601String());
    }
    if (type != null) {
      whereParts.add('type = ?');
      args.add(type.name);
    }

    final rows = await db.query(
      'ledger_entries',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'occurred_at DESC, id DESC',
      limit: limit,
    );

    return _attachSplits(rows);
  }

  Future<LedgerEntry?> loadEntry(int id) async {
    final db = await _database;
    final rows =
        await db.query('ledger_entries', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    final withSplits = await _attachSplits(rows);
    return withSplits.first;
  }

  /// 插入条目（含分账），在同一事务内完成并重算余额。
  Future<int> insertEntry(LedgerEntry entry) async {
    final problems = entry.validate();
    if (problems.isNotEmpty) {
      throw ArgumentError('条目校验失败: ${problems.join('；')}');
    }

    final db = await _database;
    final id = await db.transaction<int>((txn) async {
      final entryId = await txn.insert('ledger_entries', _entryToRow(entry));
      for (final split in entry.splits) {
        await txn.insert('ledger_entry_splits', {
          'entry_id': entryId,
          'category_id': split.categoryId,
          'amount_cents': split.amountCents,
          'note': split.note,
        });
      }
      return entryId;
    });

    await recalculateBalances();
    return id;
  }

  /// 更新条目（先删旧分账再重写）。
  Future<void> updateEntry(LedgerEntry entry) async {
    final problems = entry.validate();
    if (problems.isNotEmpty) {
      throw ArgumentError('条目校验失败: ${problems.join('；')}');
    }
    final id = entry.id;
    if (id == null) throw ArgumentError('更新条目需要 id');

    final db = await _database;
    await db.transaction((txn) async {
      await txn.update('ledger_entries', _entryToRow(entry),
          where: 'id = ?', whereArgs: [id]);
      await txn.delete('ledger_entry_splits',
          where: 'entry_id = ?', whereArgs: [id]);
      for (final split in entry.splits) {
        await txn.insert('ledger_entry_splits', {
          'entry_id': id,
          'category_id': split.categoryId,
          'amount_cents': split.amountCents,
          'note': split.note,
        });
      }
    });

    await recalculateBalances();
  }

  Future<void> deleteEntry(int id) async {
    final db = await _database;
    await db.delete('ledger_entries', where: 'id = ?', whereArgs: [id]);
    await recalculateBalances();
  }

  /// 批量导入（账单 CSV 等），单事务完成。
  Future<int> insertEntries(List<LedgerEntry> entries) async {
    if (entries.isEmpty) return 0;
    final db = await _database;
    var count = 0;
    await db.transaction((txn) async {
      for (final entry in entries) {
        if (entry.validate().isNotEmpty) continue;
        final entryId = await txn.insert('ledger_entries', _entryToRow(entry));
        for (final split in entry.splits) {
          await txn.insert('ledger_entry_splits', {
            'entry_id': entryId,
            'category_id': split.categoryId,
            'amount_cents': split.amountCents,
            'note': split.note,
          });
        }
        count++;
      }
    });
    await recalculateBalances();
    return count;
  }

  // ===========================================================================
  // 预算
  // ===========================================================================

  Future<List<Budget>> loadBudgets({bool activeOnly = true}) async {
    final db = await _database;
    final rows = await db.query(
      'ledger_budgets',
      where: activeOnly ? 'is_active = 1' : null,
      orderBy: 'id ASC',
    );
    return rows.map(_budgetFromRow).toList();
  }

  Future<int> insertBudget(Budget budget) async {
    final db = await _database;
    return db.insert('ledger_budgets', _budgetToRow(budget));
  }

  Future<void> updateBudget(Budget budget) async {
    final db = await _database;
    final id = budget.id;
    if (id == null) throw ArgumentError('更新预算需要 id');
    await db.update('ledger_budgets', _budgetToRow(budget),
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteBudget(int id) async {
    final db = await _database;
    await db.delete('ledger_budgets', where: 'id = ?', whereArgs: [id]);
  }

  // ===========================================================================
  // 循环账单
  // ===========================================================================

  Future<List<RecurringRule>> loadRecurring({bool activeOnly = true}) async {
    final db = await _database;
    final rows = await db.query(
      'ledger_recurring',
      where: activeOnly ? 'is_active = 1' : null,
      orderBy: 'id ASC',
    );
    return rows.map(_recurringFromRow).toList();
  }

  Future<int> insertRecurring(RecurringRule rule) async {
    final db = await _database;
    return db.insert('ledger_recurring', _recurringToRow(rule));
  }

  Future<void> updateRecurring(RecurringRule rule) async {
    final db = await _database;
    final id = rule.id;
    if (id == null) throw ArgumentError('更新循环账单需要 id');
    await db.update('ledger_recurring', _recurringToRow(rule),
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteRecurring(int id) async {
    final db = await _database;
    await db.delete('ledger_recurring', where: 'id = ?', whereArgs: [id]);
  }

  // ===========================================================================
  // 行映射
  // ===========================================================================

  Future<List<LedgerEntry>> _attachSplits(
      List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) return const [];
    final db = await _database;
    final ids = rows.map((r) => r['id'] as int).toList();
    final placeholders = List.filled(ids.length, '?').join(',');
    final splitRows = await db.query(
      'ledger_entry_splits',
      where: 'entry_id IN ($placeholders)',
      whereArgs: ids,
      orderBy: 'id ASC',
    );

    final byEntry = <int, List<EntrySplit>>{};
    for (final row in splitRows) {
      final entryId = row['entry_id'] as int;
      byEntry.putIfAbsent(entryId, () => []).add(EntrySplit(
            categoryId: row['category_id'] as String,
            amountCents: row['amount_cents'] as int,
            note: row['note'] as String?,
          ));
    }

    return rows.map((row) {
      final entry = _entryFromRow(row);
      final splits = byEntry[entry.id];
      return splits == null ? entry : entry.copyWith(splits: splits);
    }).toList();
  }

  LedgerAccount _accountFromRow(Map<String, Object?> row) {
    final type = BookkeepingAccountType.fromName(row['type'] as String?) ??
        BookkeepingAccountType.debitCard;
    final creditLimit = row['credit_limit_cents'] as int?;
    final billingDay = row['billing_day'] as int?;
    final dueDay = row['due_day'] as int?;
    return LedgerAccount(
      id: row['id'] as int?,
      name: row['name'] as String,
      type: type,
      openingBalanceCents: (row['opening_balance_cents'] as int?) ?? 0,
      currentBalanceCents: (row['current_balance_cents'] as int?) ?? 0,
      creditTerms: creditLimit != null && billingDay != null && dueDay != null
          ? CreditTerms(
              creditLimit: Money(creditLimit),
              billingDay: billingDay,
              dueDay: dueDay,
              minimumPaymentRate:
                  (row['minimum_payment_rate'] as num?)?.toDouble() ?? 0.10,
            )
          : null,
      note: row['note'] as String?,
      isArchived: (row['is_archived'] as int? ?? 0) != 0,
      isDefault: (row['is_default'] as int? ?? 0) != 0,
      createdAt: row['created_at'] != null
          ? DateTime.tryParse(row['created_at'] as String)
          : null,
    );
  }

  Map<String, Object?> _accountToRow(LedgerAccount account) =>
      <String, Object?>{
        if (account.id != null) 'id': account.id,
        'name': account.name,
        'type': account.type.name,
        'kind': account.kind.name,
        'opening_balance_cents': account.openingBalanceCents,
        'current_balance_cents': account.currentBalanceCents,
        'credit_limit_cents': account.creditTerms?.creditLimit.cents,
        'billing_day': account.creditTerms?.billingDay,
        'due_day': account.creditTerms?.dueDay,
        'minimum_payment_rate': account.creditTerms?.minimumPaymentRate,
        'note': account.note,
        'is_archived': account.isArchived ? 1 : 0,
        'is_default': account.isDefault ? 1 : 0,
        'created_at': (account.createdAt ?? DateTime.now()).toIso8601String(),
      };

  LedgerEntry _entryFromRow(Map<String, Object?> row) {
    final tagsRaw = row['tags'] as String?;
    var tags = const <String>[];
    if (tagsRaw != null && tagsRaw.isNotEmpty) {
      try {
        tags = (jsonDecode(tagsRaw) as List).cast<String>();
      } catch (_) {
        tags = const [];
      }
    }
    return LedgerEntry(
      id: row['id'] as int?,
      type: EntryType.values.firstWhere(
        (t) => t.name == row['type'],
        orElse: () => EntryType.expense,
      ),
      amountCents: row['amount_cents'] as int,
      occurredAt: DateTime.parse(row['occurred_at'] as String),
      accountId: row['account_id'] as int?,
      toAccountId: row['to_account_id'] as int?,
      categoryId: row['category_id'] as String?,
      merchant: row['merchant'] as String?,
      note: row['note'] as String?,
      tags: tags,
      reimbursement: ReimbursementStatus.values.firstWhere(
        (s) => s.name == row['reimbursement'],
        orElse: () => ReimbursementStatus.notApplicable,
      ),
      taxRecordId: row['tax_record_id'] as int?,
      sourceLabel: row['source_label'] as String?,
      createdAt: row['created_at'] != null
          ? DateTime.tryParse(row['created_at'] as String)
          : null,
      updatedAt: row['updated_at'] != null
          ? DateTime.tryParse(row['updated_at'] as String)
          : null,
    );
  }

  Map<String, Object?> _entryToRow(LedgerEntry entry) => <String, Object?>{
        if (entry.id != null) 'id': entry.id,
        'type': entry.type.name,
        'amount_cents': entry.amountCents,
        'occurred_at': entry.occurredAt.toIso8601String(),
        'account_id': entry.accountId,
        'to_account_id': entry.toAccountId,
        'category_id': entry.categoryId,
        'merchant': entry.merchant,
        'note': entry.note,
        'tags': entry.tags.isEmpty ? null : jsonEncode(entry.tags),
        'reimbursement': entry.reimbursement.name,
        'tax_record_id': entry.taxRecordId,
        'source_label': entry.sourceLabel,
        'created_at': (entry.createdAt ?? DateTime.now()).toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      };

  Budget _budgetFromRow(Map<String, Object?> row) => Budget(
        id: row['id'] as int?,
        categoryId: row['category_id'] as String,
        limitCents: row['limit_cents'] as int,
        period: BudgetPeriod.values.firstWhere(
          (p) => p.name == row['period'],
          orElse: () => BudgetPeriod.monthly,
        ),
        startsOn: row['starts_on'] != null
            ? DateTime.tryParse(row['starts_on'] as String)
            : null,
        note: row['note'] as String?,
        isActive: (row['is_active'] as int? ?? 1) != 0,
      );

  Map<String, Object?> _budgetToRow(Budget budget) => <String, Object?>{
        if (budget.id != null) 'id': budget.id,
        'category_id': budget.categoryId,
        'limit_cents': budget.limitCents,
        'period': budget.period.name,
        'starts_on': budget.startsOn?.toIso8601String(),
        'note': budget.note,
        'is_active': budget.isActive ? 1 : 0,
      };

  RecurringRule _recurringFromRow(Map<String, Object?> row) => RecurringRule(
        id: row['id'] as int?,
        name: row['name'] as String,
        type: EntryTypeKind.values.firstWhere(
          (t) => t.name == row['type'],
          orElse: () => EntryTypeKind.expense,
        ),
        amountCents: row['amount_cents'] as int,
        frequency: RecurrenceFrequency.values.firstWhere(
          (f) => f.name == row['frequency'],
          orElse: () => RecurrenceFrequency.monthly,
        ),
        anchorDay: row['anchor_day'] as int,
        anchorMonth: (row['anchor_month'] as int?) ?? 1,
        categoryId: row['category_id'] as String?,
        accountId: row['account_id'] as int?,
        startDate: row['start_date'] != null
            ? DateTime.tryParse(row['start_date'] as String)
            : null,
        endDate: row['end_date'] != null
            ? DateTime.tryParse(row['end_date'] as String)
            : null,
        isActive: (row['is_active'] as int? ?? 1) != 0,
        autoRemind: (row['auto_remind'] as int? ?? 1) != 0,
        note: row['note'] as String?,
      );

  Map<String, Object?> _recurringToRow(RecurringRule rule) => <String, Object?>{
        if (rule.id != null) 'id': rule.id,
        'name': rule.name,
        'type': rule.type.name,
        'amount_cents': rule.amountCents,
        'frequency': rule.frequency.name,
        'anchor_day': rule.anchorDay,
        'anchor_month': rule.anchorMonth,
        'category_id': rule.categoryId,
        'account_id': rule.accountId,
        'start_date': rule.startDate?.toIso8601String(),
        'end_date': rule.endDate?.toIso8601String(),
        'is_active': rule.isActive ? 1 : 0,
        'auto_remind': rule.autoRemind ? 1 : 0,
        'note': rule.note,
      };
}
