/// 记账条目编辑页：新增或修改一笔流水（快速录入）。
///
/// 设计要点：
/// - 金额用 [Money]（整数分）解析，输入框旁实时回显格式化结果，
///   绝不经过 double，避免记账软件最常见的「余额差几分」问题；
/// - 分类走 [CategoryCatalog] 的两级树：先选一级，一级下没有二级的
///   （如「教育」「其他支出」）直接选中；
/// - 支持「拆分到多个分类」：分账合计必须等于总额，差额实时显示，
///   不平衡时拒绝保存；
/// - 转账在领域层[`LedgerEntry.validate`]同样要求分类，这里统一挂
///   「转入」这个技术性分类（分类表注释也说明它不属于收入统计）。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/bookkeeping/bookkeeping_repository.dart';
import '../api/bookkeeping/category.dart';
import '../api/bookkeeping/ledger_account.dart';
import '../api/bookkeeping/ledger_entry.dart';
import '../api/bookkeeping/money.dart';
import '../design/app_tokens.dart';
import '../design/ledger_components.dart';

/// 分类图标名 → Material 图标。
///
/// 分类表里的 `icon` 是字符串（domain 层不依赖 Flutter），界面在这里映射。
/// 记账主页也复用这个函数，避免两处各维护一份图标表。
IconData categoryIconFor(String? icon) => switch (icon) {
      'restaurant' => Icons.restaurant,
      'delivery_dining' => Icons.delivery_dining,
      'local_cafe' => Icons.local_cafe,
      'shopping_basket' => Icons.shopping_basket,
      'local_bar' => Icons.local_bar,
      'directions_car' => Icons.directions_car,
      'subway' => Icons.subway,
      'local_taxi' => Icons.local_taxi,
      'local_gas_station' => Icons.local_gas_station,
      'local_parking' => Icons.local_parking,
      'build' => Icons.build,
      'home' => Icons.home,
      'apartment' => Icons.apartment,
      'account_balance' => Icons.account_balance,
      'bolt' => Icons.bolt,
      'domain' => Icons.domain,
      'shopping_bag' => Icons.shopping_bag,
      'local_mall' => Icons.local_mall,
      'checkroom' => Icons.checkroom,
      'devices' => Icons.devices,
      'spa' => Icons.spa,
      'local_hospital' => Icons.local_hospital,
      'medical_services' => Icons.medical_services,
      'fitness_center' => Icons.fitness_center,
      'health_and_safety' => Icons.health_and_safety,
      'school' => Icons.school,
      'movie' => Icons.movie,
      'card_giftcard' => Icons.card_giftcard,
      'redeem' => Icons.redeem,
      'send' => Icons.send,
      'credit_card' => Icons.credit_card,
      'account_balance_wallet' => Icons.account_balance_wallet,
      'gavel' => Icons.gavel,
      'more_horiz' => Icons.more_horiz,
      'payments' => Icons.payments,
      'storefront' => Icons.storefront,
      'work' => Icons.work,
      'menu_book' => Icons.menu_book,
      'trending_up' => Icons.trending_up,
      'home_work' => Icons.home_work,
      'receipt' => Icons.receipt,
      'swap_horiz' => Icons.swap_horiz,
      _ => Icons.receipt_long,
    };

/// 转账条目的技术性分类 id。
///
/// 领域校验要求所有非分账条目都有分类；转账没有「消费分类」，
/// 借分类表里「转入」这条（其注释明确写着「账户内划转，不是收入」）。
const String transferCategoryId = 'inc_transfer_in';

/// 记账条目编辑页。
class EntryEditView extends StatefulWidget {
  const EntryEditView({
    super.key,
    this.entry,
    this.initialType,
    this.repository,
  });

  /// 要编辑的条目；为空表示新增。
  final LedgerEntry? entry;

  /// 新增时的初始类型（默认支出）。
  final EntryType? initialType;

  /// 注入仓储（测试用）；为空时自建。
  ///
  /// 直接把仓储 new 在 widget 里，避免为只读数据去改 AppViewModel。
  final BookkeepingRepository? repository;

  @override
  State<EntryEditView> createState() => _EntryEditViewState();
}

class _EntryEditViewState extends State<EntryEditView> {
  late final BookkeepingRepository _repo =
      widget.repository ?? BookkeepingRepository();

  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _merchantController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _tagController = TextEditingController();

  final List<_SplitDraft> _splits = <_SplitDraft>[];

  late EntryType _type;
  late DateTime _occurredAt;
  late ReimbursementStatus _reimbursement;
  late List<String> _tags;
  String? _categoryId;
  int? _accountId;
  int? _toAccountId;
  bool _splitMode = false;
  bool _accountsLoaded = false;
  bool _saving = false;
  bool _deleting = false;
  bool _submitAttempted = false;
  String? _saveError;
  List<LedgerAccount> _accounts = const <LedgerAccount>[];

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _type = entry?.type ?? widget.initialType ?? EntryType.expense;
    _occurredAt = entry?.occurredAt ?? DateTime.now();
    _reimbursement = entry?.reimbursement ?? ReimbursementStatus.notApplicable;
    _tags = List<String>.of(entry?.tags ?? const <String>[]);
    _splitMode = entry?.isSplit ?? false;
    _categoryId = entry == null || entry.isSplit ? null : entry.categoryId;
    _accountId = entry?.accountId;
    _toAccountId = entry?.toAccountId;
    if (entry != null) {
      _amountController.text = entry.amount.toString();
      _merchantController.text = entry.merchant ?? '';
      _noteController.text = entry.note ?? '';
      for (final split in entry.splits) {
        _splits.add(_SplitDraft(
          categoryId: split.categoryId,
          amountText: Money(split.amountCents).toString(),
        ));
      }
    }
    if (_splitMode && _splits.isEmpty) {
      _splits.add(_SplitDraft(categoryId: _categoryId));
    }
    _loadAccounts();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _merchantController.dispose();
    _noteController.dispose();
    _tagController.dispose();
    for (final draft in _splits) {
      draft.dispose();
    }
    super.dispose();
  }

  // ===========================================================================
  // 数据
  // ===========================================================================

  Future<void> _loadAccounts() async {
    List<LedgerAccount> accounts;
    try {
      accounts = await _repo.loadAccounts();
    } catch (error) {
      // 数据库未就绪时不让整个页面炸掉：退化为「无账户可选」的录入。
      debugPrint('加载记账账户失败: $error');
      accounts = const <LedgerAccount>[];
    }
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _accountsLoaded = true;
      if (_accountId == null && accounts.isNotEmpty) {
        _accountId = accounts
            .firstWhere((a) => a.isDefault, orElse: () => accounts.first)
            .id;
      }
    });
  }

  bool get _isEditing => widget.entry?.id != null;

  Money? get _amountValue => Money.tryParseYuan(_amountController.text);

  int get _splitsTotalCents =>
      _splits.fold<int>(0, (sum, draft) => sum + (draft.amount?.cents ?? 0));

  CategoryFlow get _flow =>
      _type == EntryType.income ? CategoryFlow.income : CategoryFlow.expense;

  /// 实际落库的分类 id。
  String? get _resolvedCategoryId {
    if (_type == EntryType.transfer) return transferCategoryId;
    return _splitMode ? null : _categoryId;
  }

  // ===========================================================================
  // 校验
  // ===========================================================================

  List<String> get _problems {
    final problems = <String>[];
    final amount = _amountValue;
    if (_amountController.text.trim().isEmpty) {
      problems.add('请输入金额');
    } else if (amount == null) {
      problems.add('金额格式不正确（最多两位小数）');
    } else if (!amount.isPositive) {
      problems.add('金额必须大于 0');
    }

    if (_type == EntryType.transfer) {
      if (_accountId == null) problems.add('请选择转出账户');
      if (_toAccountId == null) problems.add('请选择转入账户');
      if (_accountId != null && _accountId == _toAccountId) {
        problems.add('转出与转入账户不能相同');
      }
      return problems;
    }

    if (_splitMode) {
      if (_splits.isEmpty) {
        problems.add('请至少添加一行分账');
      }
      for (var i = 0; i < _splits.length; i++) {
        final draft = _splits[i];
        if (draft.categoryId == null) {
          problems.add('第 ${i + 1} 行未选择分类');
        }
        final splitAmount = draft.amount;
        if (splitAmount == null || !splitAmount.isPositive) {
          problems.add('第 ${i + 1} 行金额无效');
        }
      }
      if (amount != null && amount.isPositive) {
        final diff = amount.cents - _splitsTotalCents;
        if (diff != 0) {
          problems.add('分账合计与总额相差 ${Money(diff).abs().display}');
        }
      }
    } else if (_categoryId == null) {
      problems.add('请选择分类');
    }
    return problems;
  }

  // ===========================================================================
  // 交互
  // ===========================================================================

  void _onTypeChanged(Set<EntryType> selection) {
    if (selection.isEmpty) return;
    final type = selection.first;
    if (type == _type) return;
    setState(() {
      _type = type;
      if (type == EntryType.transfer) {
        // 转账没有消费分类，也不参与分账与报销
        _splitMode = false;
        _categoryId = null;
        _reimbursement = ReimbursementStatus.notApplicable;
      }
    });
  }

  Future<void> _pickCategory() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => _CategoryPickerDialog(
        flow: _flow,
        initialCategoryId: _categoryId,
      ),
    );
    if (!mounted || picked == null) return;
    setState(() => _categoryId = picked);
  }

  Future<void> _pickSplitCategory(_SplitDraft draft) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (_) => _CategoryPickerDialog(
        flow: _flow,
        initialCategoryId: draft.categoryId,
      ),
    );
    if (!mounted || picked == null) return;
    setState(() => draft.categoryId = picked);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _occurredAt,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5, 12, 31),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _occurredAt = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _occurredAt.hour,
        _occurredAt.minute,
      );
    });
  }

  void _toggleSplitMode(bool enabled) {
    setState(() {
      _splitMode = enabled;
      if (enabled && _splits.isEmpty) {
        _splits.add(_SplitDraft(categoryId: _categoryId));
      }
    });
  }

  void _addSplitRow() {
    setState(() => _splits.add(_SplitDraft()));
  }

  void _removeSplitRow(int index) {
    if (_splits.length <= 1) return;
    setState(() => _splits.removeAt(index).dispose());
  }

  /// 按总额均分到各行；余数由 [Money.splitPart] 精确分配，不会丢分。
  void _distributeEvenly() {
    final amount = _amountValue;
    if (amount == null || !amount.isPositive || _splits.length < 2) return;
    setState(() {
      for (var i = 0; i < _splits.length; i++) {
        _splits[i].amountController.text =
            Money(amount.splitPart(i, _splits.length)).toString();
      }
    });
  }

  void _addTag() {
    final raw = _tagController.text.trim();
    if (raw.isEmpty) return;
    if (_tags.contains(raw)) {
      _tagController.clear();
      return;
    }
    setState(() {
      _tags = <String>[..._tags, raw];
      _tagController.clear();
    });
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  // ===========================================================================
  // 保存 / 删除
  // ===========================================================================

  LedgerEntry _buildEntry() {
    final amount = _amountValue!;
    final splits = _splitMode
        ? <EntrySplit>[
            for (final draft in _splits)
              EntrySplit(
                categoryId: draft.categoryId!,
                amountCents: draft.amount!.cents,
              ),
          ]
        : const <EntrySplit>[];
    return LedgerEntry(
      id: widget.entry?.id,
      type: _type,
      amountCents: amount.cents,
      occurredAt: _occurredAt,
      accountId: _accountId,
      toAccountId: _type == EntryType.transfer ? _toAccountId : null,
      categoryId: _resolvedCategoryId,
      splits: splits,
      merchant: _trimmedOrNull(_merchantController.text),
      note: _trimmedOrNull(_noteController.text),
      tags: _tags,
      reimbursement: _type == EntryType.expense
          ? _reimbursement
          : ReimbursementStatus.notApplicable,
      taxRecordId: widget.entry?.taxRecordId,
      sourceLabel: widget.entry?.sourceLabel ?? '手动录入',
      createdAt: widget.entry?.createdAt,
    );
  }

  Future<void> _save() async {
    final problems = _problems;
    if (problems.isNotEmpty) {
      setState(() => _submitAttempted = true);
      _showMessage(problems.first);
      return;
    }
    final entry = _buildEntry();
    final domainProblems = entry.validate();
    if (domainProblems.isNotEmpty) {
      setState(() {
        _submitAttempted = true;
        _saveError = domainProblems.join('；');
      });
      _showMessage(domainProblems.first);
      return;
    }

    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      if (_isEditing) {
        await _repo.updateEntry(entry);
      } else {
        await _repo.insertEntry(entry);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on ArgumentError catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitAttempted = true;
        _saveError = '${error.message}';
      });
      _showMessage('保存失败：${error.message}');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = '保存失败：$error';
      });
      _showMessage('保存失败，请稍后重试');
    }
  }

  Future<void> _confirmDelete() async {
    final id = widget.entry?.id;
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除这笔记账？'),
        content: const Text('删除后无法恢复，相关账户余额会重新计算。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      await _repo.deleteEntry(id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _saveError = '删除失败：$error';
      });
      _showMessage('删除失败，请稍后重试');
    }
  }

  static String? _trimmedOrNull(String raw) {
    final text = raw.trim();
    return text.isEmpty ? null : text;
  }

  // ===========================================================================
  // 构建
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    final problems = _problems;
    final busy = _saving || _deleting;
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑记账' : '新增记账'),
        centerTitle: true,
      ),
      // 表单必须限宽：宽屏下让输入框横跨 1440px 极难使用。
      body: ResponsiveListView(
        maxWidth: 640,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.pageGutter,
          AppSpacing.sm,
          AppSpacing.pageGutter,
          AppSpacing.xl,
        ),
        children: [
          _buildTypeSelector(),
          const SizedBox(height: AppSpacing.lg),
          _buildAmountField(context),
          if (_type != EntryType.transfer) ...[
            const SizedBox(height: AppSpacing.lg),
            _buildCategorySection(context),
            const SizedBox(height: AppSpacing.xs),
            _buildSplitSwitch(context),
            if (_splitMode) ...[
              const SizedBox(height: AppSpacing.xs),
              _buildSplitEditor(context),
            ],
          ],
          const SizedBox(height: AppSpacing.lg),
          _buildAccountsSection(context),
          const SizedBox(height: AppSpacing.xs),
          _buildDateTile(context),
          const SizedBox(height: AppSpacing.xs),
          _buildMerchantField(),
          const SizedBox(height: AppSpacing.md),
          _buildNoteField(),
          const SizedBox(height: AppSpacing.lg),
          _buildTagsSection(context),
          if (_type == EntryType.expense) ...[
            const SizedBox(height: AppSpacing.lg),
            _buildReimbursementField(),
          ],
          if (_submitAttempted && problems.isNotEmpty) ...[
            const SizedBox(height: 20),
            _buildProblemsCard(context, problems),
          ],
          if (_saveError != null) ...[
            const SizedBox(height: 12),
            _buildSaveErrorText(context, _saveError!),
          ],
        ],
      ),
      bottomNavigationBar: _buildBottomBar(context, busy),
    );
  }

  Widget _buildTypeSelector() {
    // 调整（adjustment）类条目由迁移产生，界面不提供新增入口；
    // 编辑这类历史条目时按支出展示，避免分段控件拿不到匹配项。
    final selectedType =
        _type == EntryType.adjustment ? EntryType.expense : _type;
    return SegmentedButton<EntryType>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment<EntryType>(
          value: EntryType.expense,
          label: Text('支出'),
          icon: Icon(Icons.remove_circle_outline),
        ),
        ButtonSegment<EntryType>(
          value: EntryType.income,
          label: Text('收入'),
          icon: Icon(Icons.add_circle_outline),
        ),
        ButtonSegment<EntryType>(
          value: EntryType.transfer,
          label: Text('转账'),
          icon: Icon(Icons.swap_horiz),
        ),
      ],
      selected: <EntryType>{selectedType},
      onSelectionChanged: _onTypeChanged,
    );
  }

  Widget _buildAmountField(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final amount = _amountValue;
    final text = _amountController.text.trim();
    String? errorText;
    if (text.isNotEmpty) {
      if (amount == null) {
        errorText = '金额格式不正确';
      } else if (!amount.isPositive) {
        errorText = '金额必须大于 0';
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _amountController,
          autofocus: !_isEditing,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
          decoration: InputDecoration(
            labelText: '金额',
            prefixText: '¥ ',
            hintText: '0.00',
            border: const OutlineInputBorder(),
            errorText: errorText,
            helperText: amount != null && amount.isPositive
                ? '＝ ${amount.display}'
                : '按元输入，最多两位小数',
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (amount != null && amount.isPositive)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 2),
            child: Text(
              _type == EntryType.transfer
                  ? '转账金额 ${amount.display}，不计入收支统计'
                  : '将记为${_type.label} ${amount.display}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  Widget _buildCategorySection(BuildContext context) {
    final theme = Theme.of(context);
    final category =
        _categoryId == null ? null : CategoryCatalog.byId(_categoryId!);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        categoryIconFor(category?.icon),
        color: theme.colorScheme.primary,
      ),
      title: const Text('分类'),
      subtitle: Text(
        category == null
            ? '未选择${_flow.label}分类'
            : CategoryCatalog.pathLabel(category.id),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: _pickCategory,
    );
  }

  Widget _buildSplitSwitch(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: _splitMode,
      onChanged: _toggleSplitMode,
      title: const Text('拆分到多个分类'),
      subtitle: const Text('超市小票这类一笔支出可以拆到餐饮、日用等分类'),
    );
  }

  Widget _buildSplitEditor(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = _amountValue;
    final splitsTotal = Money(_splitsTotalCents);
    final diff = total == null ? null : total - splitsTotal;
    final balanced = diff != null && diff.isZero;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < _splits.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _buildSplitRow(context, i),
          ),
        Row(
          children: [
            TextButton.icon(
              onPressed: _addSplitRow,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('添加一行'),
            ),
            if (_splits.length > 1)
              TextButton(
                onPressed: _distributeEvenly,
                child: const Text('均分'),
              ),
          ],
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: balanced
                ? scheme.secondaryContainer
                : scheme.errorContainer.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(
                balanced ? Icons.check_circle_outline : Icons.error_outline,
                size: 18,
                color: balanced
                    ? scheme.onSecondaryContainer
                    : scheme.onErrorContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '分账合计 ${splitsTotal.display}',
                  style: TextStyle(
                    fontSize: 13,
                    color: balanced
                        ? scheme.onSecondaryContainer
                        : scheme.onErrorContainer,
                  ),
                ),
              ),
              Text(
                diff == null
                    ? '待填金额'
                    : balanced
                        ? '已平衡'
                        : '差额 ${diff.abs().display}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: balanced
                      ? scheme.onSecondaryContainer
                      : scheme.onErrorContainer,
                ),
              ),
            ],
          ),
        ),
        if (!balanced)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 2),
            child: Text(
              '分账必须与总额完全一致才能保存',
              style: TextStyle(fontSize: 12, color: scheme.error),
            ),
          ),
      ],
    );
  }

  Widget _buildSplitRow(BuildContext context, int index) {
    final draft = _splits[index];
    final category = draft.categoryId == null
        ? null
        : CategoryCatalog.byId(draft.categoryId!);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _pickSplitCategory(draft),
            icon: Icon(categoryIconFor(category?.icon), size: 18),
            label: Text(
              category == null
                  ? '第 ${index + 1} 行分类'
                  : CategoryCatalog.pathLabel(category.id),
              overflow: TextOverflow.ellipsis,
            ),
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              minimumSize: const Size.fromHeight(48),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 108,
          child: TextField(
            controller: draft.amountController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            textAlign: TextAlign.end,
            decoration: const InputDecoration(
              hintText: '0.00',
              prefixText: '¥',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        IconButton(
          tooltip: '删除这一行',
          onPressed: _splits.length <= 1 ? null : () => _removeSplitRow(index),
          icon: const Icon(Icons.remove_circle_outline),
        ),
      ],
    );
  }

  Widget _buildAccountsSection(BuildContext context) {
    final accountItems = <DropdownMenuItem<int>>[
      for (final account in _accounts)
        if (account.id != null)
          DropdownMenuItem<int>(
            value: account.id,
            child: Text(
              '${account.name}（${account.type.label}）',
              overflow: TextOverflow.ellipsis,
            ),
          ),
    ];
    if (!_accountsLoaded) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }
    if (accountItems.isEmpty) {
      return const ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.account_balance_wallet_outlined),
        title: Text('账户'),
        subtitle: Text('还没有账户，这笔记账暂时不归属账户；可先在记账主页添加账户'),
      );
    }

    bool contains(int? id) => accountItems.any((item) => item.value == id);

    if (_type == EntryType.transfer) {
      return Column(
        children: [
          DropdownButtonFormField<int>(
            initialValue: contains(_accountId) ? _accountId : null,
            decoration: const InputDecoration(
              labelText: '转出账户',
              border: OutlineInputBorder(),
            ),
            items: accountItems,
            onChanged: (value) => setState(() => _accountId = value),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: contains(_toAccountId) ? _toAccountId : null,
            decoration: const InputDecoration(
              labelText: '转入账户',
              border: OutlineInputBorder(),
            ),
            items: accountItems,
            onChanged: (value) => setState(() => _toAccountId = value),
          ),
        ],
      );
    }

    return DropdownButtonFormField<int>(
      initialValue: contains(_accountId) ? _accountId : null,
      decoration: const InputDecoration(
        labelText: '账户',
        border: OutlineInputBorder(),
      ),
      items: accountItems,
      onChanged: (value) => setState(() => _accountId = value),
    );
  }

  Widget _buildDateTile(BuildContext context) {
    final now = DateTime.now();
    final sameYear = _occurredAt.year == now.year;
    final label = sameYear
        ? '${_occurredAt.month}月${_occurredAt.day}日'
        : '${_occurredAt.year}年${_occurredAt.month}月${_occurredAt.day}日';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        Icons.event_outlined,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: const Text('日期'),
      subtitle: Text('$label ${_occurredAt.hour.toString().padLeft(2, '0')}:'
          '${_occurredAt.minute.toString().padLeft(2, '0')}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: _pickDate,
    );
  }

  Widget _buildMerchantField() {
    return TextField(
      controller: _merchantController,
      textInputAction: TextInputAction.next,
      decoration: const InputDecoration(
        labelText: '商户',
        hintText: '例如 星巴克（可选）',
        border: OutlineInputBorder(),
        prefixIcon: Icon(Icons.storefront_outlined),
      ),
    );
  }

  Widget _buildNoteField() {
    return TextField(
      controller: _noteController,
      minLines: 1,
      maxLines: 3,
      decoration: const InputDecoration(
        labelText: '备注',
        hintText: '写点什么（可选）',
        border: OutlineInputBorder(),
        prefixIcon: Icon(Icons.notes_outlined),
      ),
    );
  }

  Widget _buildTagsSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('标签', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        if (_tags.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final tag in _tags)
                InputChip(
                  label: Text(tag),
                  onDeleted: () => setState(() => _tags.remove(tag)),
                ),
            ],
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _tagController,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addTag(),
                decoration: const InputDecoration(
                  hintText: '例如 出差、装修',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: '添加标签',
              onPressed: _addTag,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildReimbursementField() {
    return DropdownButtonFormField<ReimbursementStatus>(
      initialValue: _reimbursement,
      decoration: const InputDecoration(
        labelText: '报销状态',
        border: OutlineInputBorder(),
        helperText: '已报销的支出不计入实际花费',
      ),
      items: [
        for (final status in ReimbursementStatus.values)
          DropdownMenuItem<ReimbursementStatus>(
            value: status,
            child: Text(status.label),
          ),
      ],
      onChanged: (value) {
        if (value == null) return;
        setState(() => _reimbursement = value);
      },
    );
  }

  Widget _buildProblemsCard(BuildContext context, List<String> problems) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.error_outline,
                size: 18,
                color: scheme.onErrorContainer,
              ),
              const SizedBox(width: 6),
              Text(
                '还有 ${problems.length} 处需要修正',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: scheme.onErrorContainer,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final problem in problems)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '· $problem',
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSaveErrorText(BuildContext context, String message) {
    return Text(
      message,
      style: TextStyle(
        fontSize: 12,
        color: Theme.of(context).colorScheme.error,
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context, bool busy) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Row(
        children: [
          if (_isEditing) ...[
            OutlinedButton.icon(
              onPressed: busy ? null : _confirmDelete,
              icon: Icon(Icons.delete_outline, color: scheme.error),
              label: Text('删除', style: TextStyle(color: scheme.error)),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                side: BorderSide(color: scheme.error.withValues(alpha: 0.6)),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: FilledButton.icon(
              onPressed: busy ? null : _save,
              icon: busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(_saving ? '保存中…' : '保存'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 分账行草稿：分类 + 金额输入框。
class _SplitDraft {
  _SplitDraft({this.categoryId, String amountText = ''})
      : amountController = TextEditingController(text: amountText);

  String? categoryId;
  final TextEditingController amountController;

  Money? get amount => Money.tryParseYuan(amountController.text);

  void dispose() => amountController.dispose();
}

/// 两级分类选择器：先选一级，再选二级；一级没有下级时直接返回。
class _CategoryPickerDialog extends StatefulWidget {
  const _CategoryPickerDialog({required this.flow, this.initialCategoryId});

  final CategoryFlow flow;
  final String? initialCategoryId;

  @override
  State<_CategoryPickerDialog> createState() => _CategoryPickerDialogState();
}

class _CategoryPickerDialogState extends State<_CategoryPickerDialog> {
  String? _parentId;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialCategoryId;
    if (initial == null) return;
    final category = CategoryCatalog.byId(initial);
    _parentId = category?.parentId;
  }

  List<Category> get _children {
    final parentId = _parentId;
    return parentId == null
        ? const <Category>[]
        : CategoryCatalog.childrenOf(parentId);
  }

  void _onTopLevelSelected(Category category) {
    if (CategoryCatalog.childrenOf(category.id).isEmpty) {
      Navigator.of(context).pop(category.id);
      return;
    }
    setState(() => _parentId = category.id);
  }

  @override
  Widget build(BuildContext context) {
    final parentId = _parentId;
    final parent = parentId == null ? null : CategoryCatalog.byId(parentId);
    return AlertDialog(
      title: Text(
        parent == null ? '选择${widget.flow.label}分类' : parent.name,
      ),
      contentPadding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      content: SizedBox(
        width: 360,
        height: 400,
        child: parent == null ? _buildTopLevelList() : _buildChildList(),
      ),
      actions: [
        if (parent != null)
          TextButton(
            onPressed: () => setState(() => _parentId = null),
            child: const Text('返回一级'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    );
  }

  Widget _buildTopLevelList() {
    return ListView(
      shrinkWrap: true,
      children: [
        for (final category in CategoryCatalog.topLevel(widget.flow))
          ListTile(
            leading: Icon(categoryIconFor(category.icon)),
            title: Text(category.name),
            subtitle: category.taxHint == null
                ? null
                : Text(
                    '常见增值税 ${category.taxHint!.rangeLabel}',
                    style: const TextStyle(fontSize: 11),
                  ),
            trailing: CategoryCatalog.childrenOf(category.id).isEmpty
                ? null
                : const Icon(Icons.chevron_right),
            onTap: () => _onTopLevelSelected(category),
          ),
      ],
    );
  }

  Widget _buildChildList() {
    final children = _children;
    if (children.isEmpty) {
      return const Center(child: Text('该分类下暂无子分类'));
    }
    return ListView(
      shrinkWrap: true,
      children: [
        for (final category in children)
          ListTile(
            leading: Icon(categoryIconFor(category.icon)),
            title: Text(category.name),
            subtitle: category.taxHint == null
                ? null
                : Text(
                    '常见增值税 ${category.taxHint!.rangeLabel}',
                    style: const TextStyle(fontSize: 11),
                  ),
            onTap: () => Navigator.of(context).pop(category.id),
          ),
      ],
    );
  }
}
