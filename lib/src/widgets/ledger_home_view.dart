/// 记账主页：资产、本月收支、预算、循环账单提醒与最近流水。
///
/// 数据全部来自 [BookkeepingRepository]（记账域仓储），报表计算交给
/// [ReportEngine] 的纯函数，界面只负责排版与交互，保证「同一个数字
/// 只有一种算法」。
///
/// 这里直接 new 仓储而不是从 AppViewModel 读：主页是记账域自己的入口，
/// 数据刷新节奏（保存完立刻重载）不必和全局状态机耦合。
library;

import 'package:flutter/material.dart';

import '../api/bookkeeping/bookkeeping_repository.dart';
import '../api/bookkeeping/budget.dart';
import '../api/bookkeeping/category.dart';
import '../api/bookkeeping/ledger_account.dart';
import '../api/bookkeeping/ledger_entry.dart';
import '../api/bookkeeping/money.dart';
import '../api/bookkeeping/report_engine.dart';
import 'entry_edit_view.dart';

/// 记账主页。
class LedgerHomeView extends StatefulWidget {
  const LedgerHomeView({super.key, this.repository});

  /// 注入仓储（测试用）；为空时自建。
  final BookkeepingRepository? repository;

  @override
  State<LedgerHomeView> createState() => _LedgerHomeViewState();
}

class _LedgerHomeViewState extends State<LedgerHomeView> {
  late final BookkeepingRepository _repo =
      widget.repository ?? BookkeepingRepository();

  bool _loading = true;
  String? _loadError;

  List<LedgerAccount> _accounts = const <LedgerAccount>[];
  List<LedgerEntry> _recentEntries = const <LedgerEntry>[];
  List<BudgetUsage> _budgetUsages = const <BudgetUsage>[];
  List<({RecurringRule rule, DateTime dueDate, int daysUntil})>
      _upcomingRecurring = const [];
  CashFlowSummary? _monthCashFlow;

  NetWorth get _netWorth => NetWorth.fromAccounts(_accounts);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final monthEnd = DateTime(now.year, now.month + 1, 1);
    // 预算有周/月/季/年四种周期，所以统计条目要覆盖到年初，
    // 否则「年度预算」只算到当月会少一截。
    final statsStart = DateTime(now.year, 1, 1);

    try {
      final accounts = await _repo.loadAccounts();
      final statsEntries =
          await _repo.loadEntries(start: statsStart, end: monthEnd);
      final recent = await _repo.loadEntries(limit: 20);
      final budgets = await _repo.loadBudgets();
      final recurring = await _repo.loadRecurring();

      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _recentEntries = recent;
        _budgetUsages = ReportEngine.budgetUsage(
          budgets,
          statsEntries,
          now: now,
        );
        _upcomingRecurring = ReportEngine.upcomingRecurring(
          recurring,
          now: now,
          daysAhead: 7,
        );
        _monthCashFlow = ReportEngine.cashFlow(
          statsEntries,
          start: monthStart,
          end: monthEnd,
        );
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      debugPrint('记账主页数据加载失败: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '读取记账数据失败，请稍后重试';
      });
    }
  }

  Future<void> _openEditor({LedgerEntry? entry}) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => EntryEditView(
          entry: entry,
          initialType: entry == null ? EntryType.expense : null,
          repository: _repo,
        ),
      ),
    );
    if (!mounted || saved != true) return;
    await _load();
  }

  Future<void> _addAccount() async {
    final draft = await showDialog<LedgerAccount>(
      context: context,
      builder: (_) => const _AddAccountDialog(),
    );
    if (draft == null || !mounted) return;
    try {
      await _repo.insertAccount(draft);
      // 余额不变量：余额 = 期初 + 全部流水
      await _repo.recalculateBalances();
    } catch (error) {
      debugPrint('添加账户失败: $error');
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('添加账户失败，请稍后重试')),
      );
      return;
    }
    if (!mounted) return;
    await _load();
  }

  // ===========================================================================
  // 构建
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('记账'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: '添加账户',
            onPressed: _addAccount,
            icon: const Icon(Icons.add_card_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('快速记账'),
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _loadError;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 40,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  setState(() => _loading = true);
                  _load();
                },
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
        children: [
          if (_accounts.isEmpty) ...[
            _buildEmptyAccountGuide(context),
            const SizedBox(height: 20),
          ],
          _buildAssetCard(context),
          const SizedBox(height: 16),
          _buildMonthOverview(context),
          if (_budgetUsages.isNotEmpty) ...[
            const SizedBox(height: 24),
            _buildSectionTitle(context, '预算'),
            const SizedBox(height: 8),
            _buildBudgetSection(context),
          ],
          if (_upcomingRecurring.isNotEmpty) ...[
            const SizedBox(height: 24),
            _buildSectionTitle(context, '近期循环账单（7 天内）'),
            const SizedBox(height: 8),
            _buildRecurringSection(context),
          ],
          const SizedBox(height: 24),
          _buildSectionTitle(
            context,
            '最近流水',
            trailing:
                _recentEntries.isEmpty ? null : '共 ${_recentEntries.length} 条',
          ),
          const SizedBox(height: 8),
          if (_recentEntries.isEmpty)
            _buildEmptyEntryHint(context)
          else
            ..._recentEntries.map(_buildEntryTile),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title,
      {String? trailing}) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        if (trailing != null)
          Text(
            trailing,
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  Widget _buildEmptyAccountGuide(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.account_balance_wallet_outlined,
                color: theme.colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 8),
              Text(
                '先添加第一个账户',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '记账需要至少一个账户（借记卡、钱包、信用卡都行）。'
            '有了账户，净资产、负债和每日流水才有归属。',
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _addAccount,
            icon: const Icon(Icons.add),
            label: const Text('添加账户'),
          ),
        ],
      ),
    );
  }

  /// 顶部资产卡片：净资产 / 可动用净资产 / 负债 / 本月结余。
  Widget _buildAssetCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final netWorth = _netWorth;
    final liabilityColor = _liabilityColor(theme);
    final monthNet = _monthCashFlow?.net;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '净资产',
            style: TextStyle(
              fontSize: 13,
              color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              netWorth.netWorth.display,
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildAssetMetric(
                context,
                label: '可动用净资产',
                value: netWorth.liquidNetWorth.display,
                icon: Icons.savings_outlined,
              ),
              // 负债用琥珀色强调而不是错误红：欠款是正常的财务状态，
              // 不该和「操作失败」共用同一种视觉告警。
              _buildAssetMetric(
                context,
                label: '负债合计',
                value: netWorth.liabilities.display,
                icon: Icons.credit_card,
                valueColor: liabilityColor,
              ),
              _buildAssetMetric(
                context,
                label: '本月结余',
                value: monthNet == null ? '—' : monthNet.display,
                icon: Icons.balance,
                valueColor:
                    monthNet == null ? null : _amountColor(context, monthNet),
              ),
            ],
          ),
          if (netWorth.restricted.isPositive) ...[
            const SizedBox(height: 12),
            Text(
              '另有受限资产（公积金/养老金）${netWorth.restricted.display}，'
              '已计入净资产但不可随时动用',
              style: TextStyle(
                fontSize: 11,
                height: 1.4,
                color: scheme.onPrimaryContainer.withValues(alpha: 0.75),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAssetMetric(
    BuildContext context, {
    required String label,
    required String value,
    required IconData icon,
    Color? valueColor,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final color = scheme.onPrimaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.onPrimaryContainer.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color.withValues(alpha: 0.85)),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: color.withValues(alpha: 0.75),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: valueColor ?? color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 本月概览：支出 / 收入 / 结余 / 储蓄率。
  Widget _buildMonthOverview(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final flow = _monthCashFlow;
    if (flow == null) return const SizedBox.shrink();

    final savingsRate =
        flow.incomeCents <= 0 ? null : (flow.savingsRate * 100).round();
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '本月概览',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  '${flow.rangeStart.month}月1日 — 今天',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _buildOverviewCell(
                    context,
                    label: '支出',
                    value: flow.expense.display,
                    color: _expenseColor(theme),
                  ),
                ),
                Expanded(
                  child: _buildOverviewCell(
                    context,
                    label: '收入',
                    value: flow.income.display,
                    color: _incomeColor(theme),
                  ),
                ),
                Expanded(
                  child: _buildOverviewCell(
                    context,
                    label: '结余',
                    value: flow.net.display,
                    color: _amountColor(context, flow.net),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(
                  Icons.percent,
                  size: 14,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    savingsRate == null
                        ? '本月还没有收入，储蓄率暂不可算'
                        : '储蓄率 $savingsRate%（结余 ÷ 收入）',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            if (flow.pendingReimbursement.isPositive) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(
                    Icons.receipt_long_outlined,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      '另有待报销垫付 ${flow.pendingReimbursement.display}，未计入支出',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildOverviewCell(
    BuildContext context, {
    required String label,
    required String value,
    required Color color,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBudgetSection(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        for (final usage in _budgetUsages)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: usage.isOverBudget
                  ? scheme.errorContainer.withValues(alpha: 0.5)
                  : scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        CategoryCatalog.pathLabel(usage.budget.categoryId),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${usage.spent.display} / ${usage.limit.display}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: usage.isOverBudget
                            ? scheme.error
                            : scheme.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: usage.ratio.clamp(0.0, 1.0),
                    minHeight: 6,
                    backgroundColor: scheme.surfaceContainer,
                    color: usage.isOverBudget
                        ? scheme.error
                        : usage.ratio >= 0.8
                            ? _liabilityColor(theme)
                            : scheme.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _budgetHintText(usage),
                        style: TextStyle(
                          fontSize: 12,
                          color: usage.isOverBudget
                              ? scheme.error
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Text(
                      '${(usage.ratio * 100).round()}%',
                      style: TextStyle(
                        fontSize: 12,
                        color: usage.isOverBudget
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  String _budgetHintText(BudgetUsage usage) {
    if (usage.isOverBudget) {
      final over = Money(usage.spentCents - usage.budget.limitCents);
      return '已超支 ${over.display}';
    }
    final remainingDays = usage.rangeEnd.difference(usage.asOf).inDays;
    final allowance = usage.dailyAllowance;
    if (allowance == null || remainingDays <= 0) {
      return '本期剩余 ${usage.remaining.display}';
    }
    return '剩余 $remainingDays 天，每天约可花 ${allowance.display}';
  }

  Widget _buildRecurringSection(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Column(
        children: [
          for (var i = 0; i < _upcomingRecurring.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            ListTile(
              leading: Icon(
                Icons.event_repeat,
                color: _liabilityColor(theme),
              ),
              title: Text(_upcomingRecurring[i].rule.name),
              subtitle: Text(
                '${_recurringDueLabel(_upcomingRecurring[i].daysUntil)}到期'
                ' · ${_upcomingRecurring[i].rule.frequency.label}',
              ),
              trailing: Text(
                _upcomingRecurring[i].rule.amount.display,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _recurringDueLabel(int daysUntil) {
    if (daysUntil <= 0) return '今天';
    if (daysUntil == 1) return '明天';
    return '$daysUntil 天后';
  }

  Widget _buildEmptyEntryHint(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
      decoration: BoxDecoration(
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Icon(Icons.receipt_long_outlined, size: 32, color: scheme.outline),
          const SizedBox(height: 8),
          const Text('还没有流水'),
          const SizedBox(height: 4),
          Text(
            '点右下角「快速记账」记下第一笔',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  /// 一条流水：分类路径、金额（支出红/收入绿）、商户、日期、标签。
  Widget _buildEntryTile(LedgerEntry entry) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final categoryIcon = entry.isSplit
        ? Icons.call_split
        : categoryIconFor(
            entry.categoryId == null
                ? null
                : CategoryCatalog.byId(entry.categoryId!)?.icon,
          );

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openEditor(entry: entry),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: scheme.surfaceContainerHighest,
              child: Icon(categoryIcon, size: 18, color: scheme.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _entryTitle(entry),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _signedAmountText(entry),
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: _amountColor(context, entry.amount, entry),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _entrySubtitle(entry),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (entry.tags.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      entry.tags.map((tag) => '#$tag').join(' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.tertiary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _entryTitle(LedgerEntry entry) {
    if (entry.type == EntryType.transfer) return '转账';
    if (entry.type == EntryType.adjustment) return '余额调整';
    if (entry.isSplit) {
      final first = entry.splits.first;
      final rest = entry.splits.length - 1;
      final label = CategoryCatalog.pathLabel(first.categoryId);
      return rest == 0 ? label : '$label 等 ${entry.splits.length} 项';
    }
    final categoryId = entry.categoryId;
    if (categoryId == null) return '未分类';
    return CategoryCatalog.pathLabel(categoryId);
  }

  String _signedAmountText(LedgerEntry entry) {
    switch (entry.type) {
      case EntryType.expense:
        final amount = entry.selfPaidAmount;
        if (amount.isZero) return '已报销';
        return '-${amount.display}';
      case EntryType.income:
        return '+${entry.amount.display}';
      case EntryType.transfer:
      case EntryType.adjustment:
        return entry.amount.display;
    }
  }

  String _entrySubtitle(LedgerEntry entry) {
    final parts = <String>[];
    final date = _entryDateLabel(entry.occurredAt);
    if (entry.type == EntryType.transfer) {
      final from = _accountName(entry.accountId);
      final to = _accountName(entry.toAccountId);
      if (from != null || to != null) {
        parts.add('${from ?? '账户'} → ${to ?? '账户'}');
      }
    }
    final merchant = entry.merchant?.trim();
    if (merchant != null && merchant.isNotEmpty) parts.add(merchant);
    parts.add(date);
    return parts.join(' · ');
  }

  /// 日期文案：今天/昨天带时分，其余按年补全。
  String _entryDateLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(date.year, date.month, date.day);
    final diff = today.difference(day).inDays;
    final time = '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';
    if (diff == 0) return '今天 $time';
    if (diff == 1) return '昨天 $time';
    if (date.year == now.year) return '${date.month}月${date.day}日';
    return '${date.year}年${date.month}月${date.day}日';
  }

  String? _accountName(int? id) {
    if (id == null) return null;
    for (final account in _accounts) {
      if (account.id == id) return account.name;
    }
    return null;
  }

  // ===========================================================================
  // 配色
  // ===========================================================================

  /// 支出红：浅色下用深红保证对比度，深色下提亮。
  Color _expenseColor(ThemeData theme) => theme.brightness == Brightness.dark
      ? const Color(0xFFFF8A80)
      : const Color(0xFFC62828);

  /// 收入绿。
  Color _incomeColor(ThemeData theme) => theme.brightness == Brightness.dark
      ? const Color(0xFF81C784)
      : const Color(0xFF2E7D32);

  /// 负债/提醒琥珀色（不用错误红）。
  Color _liabilityColor(ThemeData theme) => theme.brightness == Brightness.dark
      ? const Color(0xFFFFC069)
      : const Color(0xFF8A5300);

  Color _amountColor(BuildContext context, Money amount, [LedgerEntry? entry]) {
    final theme = Theme.of(context);
    final type = entry?.type;
    if (type == null) {
      if (amount.isNegative) return _expenseColor(theme);
      if (amount.isPositive) return _incomeColor(theme);
      return theme.colorScheme.onSurface;
    }
    switch (type) {
      case EntryType.expense:
        return amount.isZero
            ? theme.colorScheme.onSurfaceVariant
            : _expenseColor(theme);
      case EntryType.income:
        return _incomeColor(theme);
      case EntryType.transfer:
      case EntryType.adjustment:
        return theme.colorScheme.onSurfaceVariant;
    }
  }
}

/// 新建账户对话框：只收记账域必需的字段。
///
/// 账户管理页（旧记账流）不服务于 ledger_* 表，所以这里提供最小入口，
/// 不新增文件也不改 AppViewModel。
class _AddAccountDialog extends StatefulWidget {
  const _AddAccountDialog();

  @override
  State<_AddAccountDialog> createState() => _AddAccountDialogState();
}

class _AddAccountDialogState extends State<_AddAccountDialog> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _balanceController = TextEditingController();
  BookkeepingAccountType _type = BookkeepingAccountType.debitCard;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请填写账户名称');
      return;
    }
    final rawBalance = _balanceController.text.trim();
    Money balance = Money.zero;
    if (rawBalance.isNotEmpty) {
      final parsed = Money.tryParseYuan(rawBalance);
      if (parsed == null) {
        setState(() => _error = '余额格式不正确（最多两位小数）');
        return;
      }
      balance = parsed.abs();
    }
    Navigator.of(context).pop(
      LedgerAccount(
        name: name,
        type: _type,
        openingBalanceCents: balance.cents,
        currentBalanceCents: balance.cents,
        createdAt: DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加账户'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '账户名称',
              hintText: '例如 招行借记卡',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<BookkeepingAccountType>(
            initialValue: _type,
            decoration: const InputDecoration(
              labelText: '账户类型',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final type in BookkeepingAccountType.values)
                DropdownMenuItem<BookkeepingAccountType>(
                  value: type,
                  child: Text('${type.label}（${type.kind.label}）'),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() => _type = value);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _balanceController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: _type.isLiability ? '当前欠款' : '当前余额',
              hintText: '0.00',
              prefixText: '¥ ',
              border: const OutlineInputBorder(),
              helperText: '填现在的数字即可，之后由流水自动重算',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
