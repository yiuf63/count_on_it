/// 记账主页：资产、本月收支、预算、循环账单提醒与最近流水。
///
/// 数据全部来自 [BookkeepingRepository]（记账域仓储），报表计算交给
/// [ReportEngine] 的纯函数，界面只负责排版与交互，保证「同一个数字
/// 只有一种算法」。
///
/// 这里直接 new 仓储而不是从 AppViewModel 读：主页是记账域自己的入口，
/// 数据刷新节奏（保存完立刻重载）不必和全局状态机耦合。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/bookkeeping/bookkeeping_repository.dart';
import '../design/app_tokens.dart';
import '../app_view_model.dart';
import '../dev/demo_seed.dart';
import '../design/ledger_components.dart';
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
    // 设计评审用：--dart-define=SEED_DEMO=true 时先灌一份演示数据，
    // 便于截图「有真实数据的主状态」。生产构建不触发。
    _seedIfNeeded();
  }

  Future<void> _seedIfNeeded() async {
    await seedDemoDataIfEnabled(_repo);
    if (mounted) await _load();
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
      // 同步刷新 AppViewModel 的记账缓存。
      //
      // 设置页的「账户管理 / 净资产」读的是 AppViewModel.ledgerAccounts，
      // 而本页直接用自己的仓储。不同步的话，在这里新增账户后
      // 设置页仍显示旧数字（实测：主页 3 个账户、设置页 0 个）。
      unawaited(context.read<AppViewModel>().refreshBookkeeping());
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
          if (_accounts.isNotEmpty && !_loading)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: FilledButton.tonalIcon(
                onPressed: () => _openEditor(),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('记账'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
        ],
      ),
      // 没有账户时不给记账入口：记账必须先归属到一个账户，
      // 让用户点进去再报错是最差的交互（skill: 只保留当前真正可用的主操作）。
      // 记账入口放在 AppBar，而不是悬浮在内容上。
      //
      // 原来用 extended FAB 悬浮：截图里它压住了「近期账单」的金额行，
      // 加大底部内边距只能保证最后一条不被遮，滚到中途依然会盖住内容。
      // 记账是高频主操作，放 AppBar 右上角既稳定不遮挡，
      // 也和「添加账户」图标形成一组明确的账户/记账动作。
      floatingActionButton: null,
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      // 骨架屏：保持最终布局，避免内容到位时跳动
      return const _HomeSkeleton();
    }
    final error = _loadError;
    if (error != null) {
      final colors = AppColors.of(context);
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                error,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.inkMuted),
              ),
              const SizedBox(height: AppSpacing.md),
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
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pageGutter,
          AppSpacing.sm,
          AppSpacing.pageGutter,
          AppSpacing.scrollBottomInset,
        ),
        children: [
          // 首次使用：整屏只讲一件事——添加账户。此时展示净资产 ¥0.00
          // 之类的零值指标没有任何信息量（skill 明确点名的
          // "repeated zero metrics"），反而让人以为软件坏了。
          if (_accounts.isEmpty) ...[
            _buildFirstRun(context),
          ] else ...[
            _buildLedgerBand(context),
            _buildMonthSection(context),
          ],
          if (_budgetUsages.isNotEmpty)
            LedgerSection(
              title: '预算',
              child: _buildBudgetSection(context),
            ),
          if (_upcomingRecurring.isNotEmpty)
            LedgerSection(
              title: '近期账单',
              trailing: Text(
                '7 天内',
                style: Theme.of(context).textTheme.labelSmall,
              ),
              child: _buildRecurringSection(context),
            ),
          if (_accounts.isNotEmpty)
            LedgerSection(
              title: '最近流水',
              trailing: _recentEntries.isEmpty
                  ? null
                  : Text(
                      '${_recentEntries.length} 条',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
              child: _recentEntries.isEmpty
                  ? _buildEmptyEntryHint(context)
                  : Column(children: _buildEntryRows(context)),
            ),
        ],
      ),
    );
  }

  /// 首次使用：整屏一个任务，一个主操作。
  ///
  /// `states-and-feedback` 要求空状态「解释原因 + 提供一个相关下一步」，
  /// 而不是把一堆零值指标铺满屏幕。这里先说明能做什么，
  /// 再给出唯一动作。
  Widget _buildFirstRun(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.xxl),
        Text('开始记账', style: theme.textTheme.displaySmall),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '先建一个账户，你的净资产、负债和每日流水才有归属。',
          style: TextStyle(
            fontSize: 13,
            height: 1.55,
            color: colors.inkMuted,
          ),
        ),
        const SizedBox(height: AppSpacing.xl),
        FilledButton.icon(
          onPressed: _addAccount,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('添加第一个账户'),
        ),
        const SizedBox(height: AppSpacing.xxl),
        // 说明这个账本能做什么——用清单形式，不是插画
        Text('这个账本能做什么', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.sm),
        for (final item in const [
          (Icons.receipt_long_outlined, '记账', '支出、收入、转账；一笔可拆到多个分类'),
          (Icons.credit_card, '管负债', '信用卡额度、账单日、还款日；净资产自动扣负债'),
          (Icons.savings_outlined, '看预算', '按分类设额度；父分类自动含子分类'),
          (Icons.event_repeat, '盯固定支出', '房租、订阅、保险到期前提醒'),
          (Icons.receipt_outlined, '连回税负', '分类带增值税区间；小票能推算税额'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(item.$1, size: 16, color: colors.brand),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.$2, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 1),
                      Text(
                        item.$3,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: colors.inkFaint,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// 摘要面：整屏唯一有"面"的区块。
  ///
  /// 改造前这里是「净资产卡 + 本月概览卡」两块同样重的圆角容器，
  /// 且都是零值时视觉上没有任何信息。现在合成一个摘要：
  /// 净资产是唯一的重心，本月收支作为其下的指标行。
  Widget _buildLedgerBand(BuildContext context) {
    final colors = AppColors.of(context);
    final netWorth = _netWorth;
    final flow = _monthCashFlow;
    final monthNet = flow?.net;

    return LedgerBand(
      label: '净资产',
      amount: netWorth.netWorth.display,
      caption: netWorth.restricted.isPositive
          ? '含受限资产 ${netWorth.restricted.display}（公积金/养老金，不可随时动用）'
          : (netWorth.liabilities.isPositive
              ? '已扣除负债 ${netWorth.liabilities.display}'
              : '资产 − 负债'),
      metrics: [
        MetricTile(
          label: '可动用',
          value: netWorth.liquidNetWorth.display,
          icon: Icons.savings_outlined,
        ),
        MetricTile(
          label: '负债',
          value: netWorth.liabilities.display,
          icon: Icons.credit_card,
          valueColor: netWorth.liabilities.isPositive ? colors.liability : null,
        ),
        MetricTile(
          label: '本月结余',
          value: monthNet == null ? '—' : monthNet.display,
          icon: Icons.balance,
          valueColor: monthNet == null
              ? null
              : (_amountTone(monthNet, null) == MoneyTone.expense
                  ? colors.expense
                  : colors.onLedgerBand),
        ),
      ],
    );
  }

  /// 本月收支：细线分隔的三列读数，不用卡片。
  Widget _buildMonthSection(BuildContext context) {
    final colors = AppColors.of(context);
    final flow = _monthCashFlow;
    if (flow == null) return const SizedBox.shrink();

    final savingsRate =
        flow.incomeCents <= 0 ? null : (flow.savingsRate * 100).round();

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${flow.rangeStart.month} 月',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                '1 日 — 今天',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildMonthCell(
                  context,
                  label: '支出',
                  amount: flow.expense.display,
                  tone: MoneyTone.expense,
                ),
              ),
              Expanded(
                child: _buildMonthCell(
                  context,
                  label: '收入',
                  amount: flow.income.display,
                  tone: MoneyTone.income,
                ),
              ),
              Expanded(
                child: _buildMonthCell(
                  context,
                  label: '结余',
                  amount: flow.net.display,
                  tone: _amountTone(flow.net, null),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            savingsRate == null ? '本月还没有收入，储蓄率暂不可算' : '储蓄率 $savingsRate%',
            style: TextStyle(fontSize: 11.5, color: colors.inkFaint),
          ),
          if (flow.pendingReimbursement.isPositive) ...[
            const SizedBox(height: 3),
            Text(
              '另有待报销垫付 ${flow.pendingReimbursement.display}，未计入支出',
              style: TextStyle(fontSize: 11.5, color: colors.inkFaint),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMonthCell(
    BuildContext context, {
    required String label,
    required String amount,
    required MoneyTone tone,
  }) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11.5, color: colors.inkFaint),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: MoneyText(amount, tone: tone, bold: true),
        ),
      ],
    );
  }

  Widget _buildBudgetSection(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      children: [
        for (final usage in _budgetUsages)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        CategoryCatalog.pathLabel(usage.budget.categoryId),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    MoneyText(
                      '${usage.spent.display} / ${usage.limit.display}',
                      tone: usage.isOverBudget
                          ? MoneyTone.expense
                          : MoneyTone.neutral,
                      size: MoneySize.caption,
                      bold: true,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                  child: LinearProgressIndicator(
                    value: usage.ratio.clamp(0.0, 1.0),
                    minHeight: 5,
                    backgroundColor: colors.surfaceMuted,
                    color: usage.isOverBudget
                        ? colors.expense
                        : (usage.ratio >= 0.8
                            ? colors.liability
                            : colors.brand),
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _budgetHintText(usage),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: usage.isOverBudget
                              ? colors.expense
                              : colors.inkFaint,
                        ),
                      ),
                    ),
                    Text(
                      '${(usage.ratio * 100).round()}%',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.inkFaint,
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

  /// 循环账单：细线分行的列表，不是卡片。
  Widget _buildRecurringSection(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      children: [
        for (var i = 0; i < _upcomingRecurring.length; i++) ...[
          if (i > 0) Divider(color: colors.hairline, height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _upcomingRecurring[i].rule.name,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 1),
                      Text(
                        '${_recurringDueLabel(_upcomingRecurring[i].daysUntil)}'
                        '到期 · ${_upcomingRecurring[i].rule.frequency.label}',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.inkFaint,
                        ),
                      ),
                    ],
                  ),
                ),
                MoneyText(
                  _upcomingRecurring[i].rule.amount.display,
                  tone: MoneyTone.neutral,
                  size: MoneySize.caption,
                  bold: true,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _recurringDueLabel(int daysUntil) {
    if (daysUntil <= 0) return '今天';
    if (daysUntil == 1) return '明天';
    return '$daysUntil 天后';
  }

  Widget _buildEmptyEntryHint(BuildContext context) {
    return const LedgerEmptyState(
      icon: Icons.receipt_long_outlined,
      title: '还没有流水',
      message: '点右下角「快速记账」记下第一笔',
    );
  }

  /// 流水行：用细线分隔的列表，不用逐行卡片。
  List<Widget> _buildEntryRows(BuildContext context) {
    final colors = AppColors.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < _recentEntries.length; i++) {
      if (i > 0) rows.add(Divider(color: colors.hairline, height: 1));
      rows.add(_buildEntryTile(_recentEntries[i]));
    }
    return rows;
  }

  Widget _buildEntryTile(LedgerEntry entry) {
    final colors = AppColors.of(context);
    final categoryIcon = entry.isSplit
        ? Icons.call_split
        : categoryIconFor(
            entry.categoryId == null
                ? null
                : CategoryCatalog.byId(entry.categoryId!)?.icon,
          );

    return InkWell(
      onTap: () => _openEditor(entry: entry),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(categoryIcon, size: 18, color: colors.inkFaint),
            ),
            const SizedBox(width: AppSpacing.sm),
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
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      MoneyText(
                        _signedAmountText(entry),
                        tone: _amountTone(entry.amount, entry),
                        bold: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 1),
                  Text(
                    _entrySubtitle(entry),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: colors.inkFaint),
                  ),
                  if (entry.tags.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      entry.tags.map((tag) => '#$tag').join(' '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: colors.brand),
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

  /// 金额 → 语义色。
  ///
  /// 改造前「支出」在主页是深红 `0xFFC62828`、在报表是橙 `0xFFEF6C00`。
  /// 现在统一由 token 决定，且语义只在金额本身上着色，
  /// 不给整块背景上色。
  MoneyTone _amountTone(Money amount, LedgerEntry? entry) {
    switch (entry?.type) {
      case EntryType.expense:
        return amount.isZero ? MoneyTone.neutral : MoneyTone.expense;
      case EntryType.income:
        return MoneyTone.income;
      case EntryType.transfer:
      case EntryType.adjustment:
        return MoneyTone.neutral;
      case null:
        if (amount.isNegative) return MoneyTone.expense;
        if (amount.isPositive) return MoneyTone.income;
        return MoneyTone.neutral;
    }
  }
}

/// 加载骨架：保持最终布局，避免转圈后的跳动。
///
/// `states-and-feedback` 要求「保持预期布局，让内容不必要地跳动」——
/// 改造前是一个居中 spinner，加载完成后整屏重排。
class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    Widget bar({required double width, double height = 14}) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: colors.surfaceMuted,
            borderRadius: BorderRadius.circular(4),
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pageGutter,
        AppSpacing.sm,
        AppSpacing.pageGutter,
        AppSpacing.scrollBottomInset,
      ),
      children: [
        Container(
          height: 208,
          decoration: BoxDecoration(
            color: colors.surfaceMuted,
            borderRadius: BorderRadius.circular(AppRadius.summary),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        bar(width: 80),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            bar(width: 62),
            const SizedBox(width: AppSpacing.xl),
            bar(width: 62),
            const SizedBox(width: AppSpacing.xl),
            bar(width: 62),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        bar(width: 60),
        const SizedBox(height: AppSpacing.sm),
        bar(width: double.infinity, height: 44),
        const SizedBox(height: AppSpacing.xs),
        bar(width: double.infinity, height: 44),
      ],
    );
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
