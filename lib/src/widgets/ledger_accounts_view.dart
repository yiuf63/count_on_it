/// 账户管理页：按大类分组、净资产汇总、信用卡额度、增删改与余额重算。
///
/// ## 为什么账户要分「资产 / 负债 / 受限资产」
///
/// 见 [AccountKind] 的注释：把负债当余额记，净资产就是错的。
/// 这里把三类分开陈列，每组给独立小计；顶部只给两个总数——
/// 净资产（含受限）与可动用净资产（不含受限），避免用户把
/// 公积金当成能随手花的钱。
///
/// ## 余额不变量
///
/// 「余额 = 期初余额 + 全部流水」由 [BookkeepingRepository.recalculateBalances]
/// 保证。任何改动（新增、编辑期初、归档）之后都重算一次，
/// 界面上另提供一个手动重算入口，用于修复历史上被手工改过的余额。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/bookkeeping/bookkeeping_repository.dart';
import '../api/bookkeeping/ledger_account.dart';
import '../api/bookkeeping/money.dart';

/// [BookkeepingAccountType.icon] 是字符串（domain 层不依赖 Flutter），
/// 界面在这一层映射成 Material 图标。
IconData accountTypeIcon(BookkeepingAccountType type) => switch (type) {
      BookkeepingAccountType.debitCard => Icons.account_balance,
      BookkeepingAccountType.wallet => Icons.wallet,
      BookkeepingAccountType.cash => Icons.money,
      BookkeepingAccountType.investment => Icons.trending_up,
      BookkeepingAccountType.housingFund => Icons.home_work,
      BookkeepingAccountType.pensionAccount => Icons.savings,
      BookkeepingAccountType.creditCard => Icons.credit_card,
      BookkeepingAccountType.buyNowPayLater => Icons.schedule,
      BookkeepingAccountType.consumerLoan => Icons.account_balance_wallet,
    };

/// 账户管理页。
class LedgerAccountsView extends StatefulWidget {
  const LedgerAccountsView({super.key, this.repository});

  /// 注入仓储（测试用）；为空时自建。
  final BookkeepingRepository? repository;

  @override
  State<LedgerAccountsView> createState() => _LedgerAccountsViewState();
}

class _LedgerAccountsViewState extends State<LedgerAccountsView> {
  late final BookkeepingRepository _repo =
      widget.repository ?? BookkeepingRepository();

  bool _loading = true;
  bool _busy = false;
  String? _loadError;
  List<LedgerAccount> _accounts = const <LedgerAccount>[];

  /// 含归档账户：分组只展示未归档的，归档的折叠在页尾。
  List<LedgerAccount> get _activeAccounts =>
      _accounts.where((a) => !a.isArchived).toList();

  List<LedgerAccount> get _archivedAccounts =>
      _accounts.where((a) => a.isArchived).toList();

  NetWorth get _netWorth => NetWorth.fromAccounts(_accounts);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (showLoading) setState(() => _loading = true);
    try {
      final accounts = await _repo.loadAccounts(includeArchived: true);
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      debugPrint('账户数据加载失败: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '读取账户失败，请稍后重试';
      });
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ===========================================================================
  // 交互
  // ===========================================================================

  /// 新增或编辑账户。
  Future<void> _openEditor({LedgerAccount? account}) async {
    final draft = await showDialog<LedgerAccount>(
      context: context,
      builder: (_) => _AccountEditorDialog(account: account),
    );
    if (draft == null || !mounted) return;

    setState(() => _busy = true);
    try {
      if (account?.id == null) {
        await _repo.insertAccount(draft);
        // 新账户余额先等于期初；再走一次重算把已存在的流水并进来。
        await _repo.recalculateBalances();
        if (!mounted) return;
        _showSnack('已添加账户「${draft.name}」');
      } else {
        await _repo.updateAccount(draft);
        // 期初余额改了，当前余额必须跟着重算，否则余额会和流水对不上。
        await _repo.recalculateBalances();
        if (!mounted) return;
        _showSnack('已保存「${draft.name}」');
      }
      await _load(showLoading: false);
    } catch (error) {
      debugPrint('保存账户失败: $error');
      if (!mounted) return;
      setState(() => _busy = false);
      _showSnack('保存失败，请稍后重试');
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  /// 归档（软删除）。二次确认后执行。
  Future<void> _archiveAccount(LedgerAccount account) async {
    final id = account.id;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('归档账户'),
        content: Text(
          '归档「${account.name}」后，它将不再出现在账户列表、也不计入净资产，'
          '但历史流水会完整保留。\n\n'
          '不物理删除的原因：账户被删掉后，历史条目就失去归属，报表会断。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认归档'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      await _repo.archiveAccount(id);
      await _repo.recalculateBalances();
      if (!mounted) return;
      _showSnack('已归档「${account.name}」');
      await _load(showLoading: false);
    } catch (error) {
      debugPrint('归档账户失败: $error');
      if (!mounted) return;
      _showSnack('归档失败，请稍后重试');
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  /// 设为默认账户。
  Future<void> _setDefault(LedgerAccount account) async {
    final id = account.id;
    if (id == null) return;
    setState(() => _busy = true);
    try {
      await _repo.setDefaultAccount(id);
      if (!mounted) return;
      _showSnack('「${account.name}」已设为默认账户');
      await _load(showLoading: false);
    } catch (error) {
      debugPrint('设置默认账户失败: $error');
      if (!mounted) return;
      _showSnack('设置默认账户失败，请稍后重试');
    }
    if (!mounted) return;
    setState(() => _busy = false);
  }

  /// 重算余额：把每个账户的余额重置为「期初 + 全部流水」。
  Future<void> _recalculate() async {
    final before = <int?, int>{
      for (final account in _accounts) account.id: account.currentBalanceCents,
    };
    setState(() => _busy = true);
    try {
      await _repo.recalculateBalances();
      final accounts = await _repo.loadAccounts(includeArchived: true);
      if (!mounted) return;
      final changed = accounts
          .where((account) => before[account.id] != account.currentBalanceCents)
          .toList();
      setState(() {
        _accounts = accounts;
        _busy = false;
      });
      _showSnack(
        changed.isEmpty
            ? '重算完成：${accounts.length} 个账户余额与「期初 + 流水」一致'
            : '重算完成：${changed.length} 个账户余额已修正，其余一致',
      );
    } catch (error) {
      debugPrint('重算余额失败: $error');
      if (!mounted) return;
      setState(() => _busy = false);
      _showSnack('重算失败，请稍后重试');
    }
  }

  // ===========================================================================
  // 构建
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('账户管理'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: '重算余额',
            onPressed: _busy || _loading ? null : _recalculate,
            icon: const Icon(Icons.calculate_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy || _loading ? null : () => _openEditor(),
        icon: const Icon(Icons.add),
        label: const Text('新增账户'),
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
                onPressed: () => _load(),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    if (_accounts.isEmpty) {
      return _buildEmptyGuide(context);
    }

    final active = _activeAccounts;
    final archived = _archivedAccounts;

    return RefreshIndicator(
      onRefresh: () => _load(showLoading: false),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
        children: [
          _buildNetWorthCard(context),
          const SizedBox(height: 16),
          for (final kind in AccountKind.values)
            ..._buildKindSection(
              context,
              kind: kind,
              accounts: active.where((a) => a.kind == kind).toList(),
            ),
          const SizedBox(height: 24),
          _buildRecalculateCard(context),
          if (archived.isNotEmpty) ...[
            const SizedBox(height: 24),
            _buildArchivedSection(context, archived),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyGuide(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.account_balance_wallet_outlined,
              size: 56,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text(
              '还没有账户',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              '先添加一个账户（借记卡、电子钱包、信用卡都行）。'
              '账户决定流水归属，也是净资产和负债统计的基准。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add),
              label: const Text('添加账户'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 净资产汇总
  // ---------------------------------------------------------------------------

  Widget _buildNetWorthCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final netWorth = _netWorth;
    final onContainer = scheme.onPrimaryContainer;
    final debtPercent = (netWorth.debtRatio * 100);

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
              color: onContainer.withValues(alpha: 0.8),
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
                color: onContainer,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '净资产 = 资产 + 受限资产 − 负债',
            style: TextStyle(
              fontSize: 11,
              color: onContainer.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _buildSummaryMetric(
                context,
                label: '可动用净资产',
                value: netWorth.liquidNetWorth.display,
                icon: Icons.savings_outlined,
              ),
              _buildSummaryMetric(
                context,
                label: '资产',
                value: netWorth.assets.display,
                icon: Icons.account_balance_outlined,
              ),
              _buildSummaryMetric(
                context,
                label: '负债',
                value: netWorth.liabilities.display,
                icon: Icons.credit_card,
              ),
              if (netWorth.restricted.isPositive)
                _buildSummaryMetric(
                  context,
                  label: '受限资产',
                  value: netWorth.restricted.display,
                  icon: Icons.lock_outline,
                ),
            ],
          ),
          if (netWorth.restricted.isPositive) ...[
            const SizedBox(height: 12),
            Text(
              '受限资产（公积金、养老金个人账户等）已计入净资产，'
              '但平时不能随时支取；可动用净资产 = 资产 − 负债。',
              style: TextStyle(
                fontSize: 11,
                height: 1.5,
                color: onContainer.withValues(alpha: 0.75),
              ),
            ),
          ],
          if (netWorth.liabilities.isPositive) ...[
            const SizedBox(height: 8),
            Text(
              '负债率 ${debtPercent.toStringAsFixed(1)}%（负债 ÷ 总资产，含受限）',
              style: TextStyle(
                fontSize: 11,
                color: onContainer.withValues(alpha: 0.75),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryMetric(
    BuildContext context, {
    required String label,
    required String value,
    required IconData icon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final color = scheme.onPrimaryContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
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
                  color: color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 分组
  // ---------------------------------------------------------------------------

  List<Widget> _buildKindSection(
    BuildContext context, {
    required AccountKind kind,
    required List<LedgerAccount> accounts,
  }) {
    if (accounts.isEmpty) return const <Widget>[];

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final subtotal = accounts
        .map((account) => account.currentBalanceCents)
        .fold<int>(0, (sum, cents) => sum + cents);
    final restricted = kind == AccountKind.restricted;

    return [
      const SizedBox(height: 20),
      Row(
        children: [
          Expanded(
            child: Text(
              kind.label,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            '${accounts.length} 个 · ${Money(subtotal).display}',
            style: TextStyle(
              fontSize: 12,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      if (restricted) ...[
        const SizedBox(height: 4),
        Text(
          '可看不可随手花，已计入净资产',
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
      ],
      const SizedBox(height: 8),
      for (final account in accounts) _buildAccountCard(context, account),
    ];
  }

  Widget _buildAccountCard(BuildContext context, LedgerAccount account) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLiability = account.kind == AccountKind.liability;
    final terms = account.creditTerms;
    final utilization = account.utilization;
    final daysUntilDue = terms?.daysUntilDue(DateTime.now());

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: CircleAvatar(
                  radius: 18,
                  backgroundColor: scheme.surfaceContainerHighest,
                  child: Icon(
                    accountTypeIcon(account.type),
                    size: 18,
                    color: isLiability ? _warningColor(theme) : scheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            account.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        if (account.isDefault) ...[
                          const SizedBox(width: 6),
                          _buildTag(context, '默认', scheme.primary),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      account.type.label,
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      isLiability
                          ? '欠款 ${account.balance.display}'
                          : account.balance.display,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: isLiability ? _warningColor(theme) : null,
                      ),
                    ),
                    Text(
                      isLiability ? '已用额度' : '当前余额',
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<_AccountAction>(
                tooltip: '更多操作',
                enabled: !_busy,
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (action) {
                  switch (action) {
                    case _AccountAction.edit:
                      _openEditor(account: account);
                    case _AccountAction.setDefault:
                      _setDefault(account);
                    case _AccountAction.archive:
                      _archiveAccount(account);
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem(
                    value: _AccountAction.edit,
                    child: Text('编辑'),
                  ),
                  if (!account.isDefault)
                    const PopupMenuItem(
                      value: _AccountAction.setDefault,
                      child: Text('设为默认'),
                    ),
                  const PopupMenuItem(
                    value: _AccountAction.archive,
                    child: Text('归档账户'),
                  ),
                ],
              ),
            ],
          ),
          if (terms != null && utilization != null) ...[
            const SizedBox(height: 10),
            _buildCreditTerms(
                context, account, terms, utilization, daysUntilDue ?? 0),
          ] else if (isLiability) ...[
            const SizedBox(height: 8),
            Text(
              '未填写额度/账单日，点右上角菜单补齐可显示额度使用率',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
          if (account.note != null && account.note!.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              account.note!.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCreditTerms(
    BuildContext context,
    LedgerAccount account,
    CreditTerms terms,
    double utilization,
    int daysUntilDue,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final overLimit = utilization > 0.8;
    final barColor = overLimit ? _warningColor(theme) : scheme.primary;
    final available = account.availableCredit ?? Money.zero;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: overLimit
            ? _warningColor(theme).withValues(alpha: 0.08)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '额度使用率 ${(utilization * 100).toStringAsFixed(1)}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: overLimit ? _warningColor(theme) : null,
                  ),
                ),
              ),
              Text(
                '可用 ${available.display}',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: utilization.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: scheme.surfaceContainerHighest,
              color: barColor,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              Text(
                '额度 ${terms.creditLimit.display}',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              Text(
                '账单日 ${terms.billingDay} 日 · 还款日 ${terms.dueDay} 日',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              Text(
                _dueLabel(daysUntilDue),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: daysUntilDue <= 3
                      ? _warningColor(theme)
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          if (overLimit) ...[
            const SizedBox(height: 6),
            Text(
              '已用额度超过 80%，注意还款压力',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: _warningColor(theme),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _dueLabel(int daysUntilDue) {
    if (daysUntilDue <= 0) return '今天到期';
    if (daysUntilDue == 1) return '明天到期';
    return '距还款日 $daysUntilDue 天';
  }

  Widget _buildTag(BuildContext context, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, color: color),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 重算余额 / 归档账户
  // ---------------------------------------------------------------------------

  Widget _buildRecalculateCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '重算余额',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            '账户余额应该始终等于「期初余额 + 全部流水」。'
            '如果余额和流水对不上（比如旧版本手工改过余额、'
            '导入数据后没重算），点下面这个按钮修复。'
            '不要手工去改余额——改了下次重算又会被覆盖。',
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              onPressed: _busy ? null : _recalculate,
              icon: const Icon(Icons.calculate_outlined, size: 18),
              label: const Text('重算余额'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildArchivedSection(
    BuildContext context,
    List<LedgerAccount> archived,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Theme(
      // 归档区默认收起，避免干扰主列表
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        leading: Icon(Icons.inventory_2_outlined, color: scheme.outline),
        title: Text(
          '已归档账户（${archived.length}）',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '不计入净资产，历史流水保留',
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
        children: [
          for (final account in archived)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                accountTypeIcon(account.type),
                size: 20,
                color: scheme.outline,
              ),
              title: Text(
                account.name,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              subtitle: Text(
                '${account.type.label} · 归档前余额 ${account.balance.display}',
                style: TextStyle(fontSize: 11, color: scheme.outline),
              ),
            ),
        ],
      ),
    );
  }

  /// 负债/警示色：用琥珀而不是错误红——欠款是正常财务状态。
  Color _warningColor(ThemeData theme) => theme.brightness == Brightness.dark
      ? const Color(0xFFFFC069)
      : const Color(0xFF8A5300);
}

/// 账户卡片右上角菜单的动作。
enum _AccountAction { edit, setDefault, archive }

// =============================================================================
// 新增 / 编辑账户对话框
// =============================================================================

/// 新增或编辑账户。
///
/// 同一个对话框两用：编辑时传入 [account]，字段预填；保存后返回一个
/// 完整的 [LedgerAccount] 由调用方落库。这里不直接写库，保持界面与
/// 仓储解耦，也方便测试。
class _AccountEditorDialog extends StatefulWidget {
  const _AccountEditorDialog({this.account});

  final LedgerAccount? account;

  @override
  State<_AccountEditorDialog> createState() => _AccountEditorDialogState();
}

class _AccountEditorDialogState extends State<_AccountEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _openingController;
  late final TextEditingController _limitController;
  late final TextEditingController _billingDayController;
  late final TextEditingController _dueDayController;

  late BookkeepingAccountType _type;

  bool get _isEditing => widget.account?.id != null;
  bool get _isLiability => _type.isLiability;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _type = account?.type ?? BookkeepingAccountType.debitCard;
    _nameController = TextEditingController(text: account?.name ?? '');
    _openingController = TextEditingController(
      text: account == null ? '' : account.openingBalance.toString(),
    );
    final terms = account?.creditTerms;
    _limitController = TextEditingController(
      text: terms == null ? '' : terms.creditLimit.toString(),
    );
    _billingDayController = TextEditingController(
      text: terms == null ? '' : terms.billingDay.toString(),
    );
    _dueDayController = TextEditingController(
      text: terms == null ? '' : terms.dueDay.toString(),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _openingController.dispose();
    _limitController.dispose();
    _billingDayController.dispose();
    _dueDayController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final name = _nameController.text.trim();
    final openingCents =
        Money.tryParseYuan(_openingController.text)?.cents ?? 0;
    final creditTerms = _isLiability ? _buildCreditTerms() : null;
    final existing = widget.account;

    final account = existing == null
        ? LedgerAccount(
            name: name,
            type: _type,
            openingBalanceCents: openingCents,
            // 新账户还没有流水，余额先等于期初；
            // 调用方随后会跑一次重算保证不变量。
            currentBalanceCents: openingCents,
            creditTerms: creditTerms,
            createdAt: DateTime.now(),
          )
        // 不用 copyWith：它无法把 creditTerms 改回 null，
        // 从信用卡改成借记卡时旧额度会残留。
        : LedgerAccount(
            id: existing.id,
            name: name,
            type: _type,
            openingBalanceCents: openingCents,
            currentBalanceCents: existing.currentBalanceCents,
            creditTerms: creditTerms,
            note: existing.note,
            isArchived: existing.isArchived,
            isDefault: existing.isDefault,
            createdAt: existing.createdAt,
          );

    Navigator.of(context).pop(account);
  }

  CreditTerms? _buildCreditTerms() {
    final limit = Money.tryParseYuan(_limitController.text);
    final billingDay = int.tryParse(_billingDayController.text.trim());
    final dueDay = int.tryParse(_dueDayController.text.trim());
    if (limit == null || billingDay == null || dueDay == null) return null;
    return CreditTerms(
      creditLimit: limit,
      billingDay: billingDay,
      dueDay: dueDay,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      title: Text(_isEditing ? '编辑账户' : '新增账户'),
      content: SizedBox(
        width: 380,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _nameController,
                  autofocus: !_isEditing,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: '账户名称',
                    hintText: '例如：招行储蓄卡、花呗',
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) return '请填写账户名称';
                    if (text.length > 30) return '账户名称最长 30 字';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<BookkeepingAccountType>(
                  initialValue: _type,
                  decoration: const InputDecoration(labelText: '账户类型'),
                  items: [
                    for (final type in BookkeepingAccountType.values)
                      DropdownMenuItem(
                        value: type,
                        child: Row(
                          children: [
                            Icon(accountTypeIcon(type), size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${type.label}（${type.kind.label}）',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() => _type = value);
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _openingController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: false,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  decoration: InputDecoration(
                    labelText: '期初余额',
                    prefixText: '¥ ',
                    helperText: _isLiability
                        ? '欠款填正数，例如信用卡已欠 2000 元就填 2000'
                        : '开户时账户里的钱，没有流水就填 0',
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) return null;
                    final parsed = Money.tryParseYuan(text);
                    if (parsed == null) return '金额格式不对，最多两位小数';
                    if (parsed.isNegative) return '请填正数';
                    return null;
                  },
                ),
                if (_isEditing) ...[
                  const SizedBox(height: 6),
                  Text(
                    _isLiability
                        ? '当前欠款 ${widget.account!.balance.display}'
                        : '当前余额 ${widget.account!.balance.display}',
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '改期初余额后，当前余额会按「期初 + 流水」自动重算',
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (_isLiability) ...[
                  const SizedBox(height: 16),
                  Text(
                    '信贷条款',
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _limitController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                    ],
                    decoration: const InputDecoration(
                      labelText: '授信额度',
                      prefixText: '¥ ',
                      helperText: '用于计算额度使用率与可用额度',
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return '负债账户请填写授信额度';
                      final parsed = Money.tryParseYuan(text);
                      if (parsed == null) return '金额格式不对';
                      if (!parsed.isPositive) return '额度必须大于 0';
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _billingDayController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(2),
                          ],
                          decoration: const InputDecoration(
                            labelText: '账单日',
                            suffixText: '日',
                          ),
                          validator: _validateDay,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _dueDayController,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(2),
                          ],
                          decoration: const InputDecoration(
                            labelText: '还款日',
                            suffixText: '日',
                          ),
                          validator: _validateDay,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '账单日与还款日填 1~28 日（每月都有这两天）',
                    style: TextStyle(
                      fontSize: 11,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(_isEditing ? '保存' : '添加'),
        ),
      ],
    );
  }

  String? _validateDay(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return '必填';
    final day = int.tryParse(text);
    if (day == null || day < 1 || day > 28) return '填 1~28';
    return null;
  }
}
