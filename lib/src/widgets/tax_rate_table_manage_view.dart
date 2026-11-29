import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/tax_rate_table_record.dart';
import '../app_view_model.dart';

/// 税率表版本管理：查看已安装版本、切换生效版本、热更新。
///
/// 税率表存在本地数据库里（`tax_rate_tables` 表），而不是资产文件：
/// 资产随包发布、装到设备上就改不了，换口径仍需发版。
/// 入库之后可以做三件事，本页就是这三件事的界面：
///
/// 1. **查看**已安装的所有版本与各自生效日期；
/// 2. **切换**生效版本（出问题时能立刻回滚）；
/// 3. **热更新**——把新的税率表 JSON 粘进来，校验通过后写库并立即生效。
class TaxRateTableManageView extends StatefulWidget {
  const TaxRateTableManageView({super.key});

  @override
  State<TaxRateTableManageView> createState() => _TaxRateTableManageViewState();
}

class _TaxRateTableManageViewState extends State<TaxRateTableManageView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<AppViewModel>().loadTaxRateVersions();
    });
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AppViewModel>();

    return Scaffold(
      appBar: AppBar(title: const Text('税率表版本'), centerTitle: true),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showInstallSheet(context, vm),
        icon: const Icon(Icons.system_update_alt),
        label: const Text('更新税率表'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildCurrentCard(context, vm),
          const SizedBox(height: 24),
          Text('已安装版本', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            '切换后立即生效；已落库的历史记录不会被追溯重算。',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
          const SizedBox(height: 12),
          if (vm.taxRateVersions.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('还没有已安装的版本', style: TextStyle(fontSize: 13)),
              ),
            )
          else
            for (final record in vm.taxRateVersions)
              _buildVersionTile(context, vm, record),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildCurrentCard(BuildContext context, AppViewModel vm) {
    final error = vm.taxRateLoadError;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: error == null
            ? Theme.of(context).colorScheme.primaryContainer
            : Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('当前生效', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Text(
            vm.taxRateVersion,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(vm.taxRateCaliber, style: const TextStyle(fontSize: 12)),
          if (error != null) ...[
            const SizedBox(height: 8),
            Text('⚠ $error', style: const TextStyle(fontSize: 11)),
          ],
        ],
      ),
    );
  }

  Widget _buildVersionTile(
      BuildContext context, AppViewModel vm, TaxRateTableRecord record) {
    final isActive = record.version == vm.taxRateVersion;
    final effective = record.effectiveFrom;
    final date = '${effective.year}-'
        '${effective.month.toString().padLeft(2, '0')}-'
        '${effective.day.toString().padLeft(2, '0')}';

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          isActive ? Icons.check_circle : Icons.circle_outlined,
          size: 20,
        ),
        title: Text(record.version),
        subtitle: Text(
          '生效自 $date · 安装于 ${record.installedAt.year}-'
          '${record.installedAt.month.toString().padLeft(2, '0')}-'
          '${record.installedAt.day.toString().padLeft(2, '0')}'
          '${record.legalBasis != null ? '\n${record.legalBasis}' : ''}',
          style: const TextStyle(fontSize: 11, height: 1.4),
        ),
        isThreeLine: record.legalBasis != null,
        trailing: isActive
            ? const Text('使用中', style: TextStyle(fontSize: 12))
            : TextButton(
                onPressed: () async {
                  final ok = await vm.activateTaxRateVersion(record.version);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(ok
                          ? '已切换到 ${record.version}'
                          : '切换失败：${vm.taxRateLoadError ?? '未知原因'}'),
                    ),
                  );
                },
                child: const Text('切换'),
              ),
      ),
    );
  }

  Future<void> _showInstallSheet(BuildContext context, AppViewModel vm) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _InstallRateTableSheet(vm: vm),
    );
  }
}

/// 粘贴新的税率表 JSON 做热更新。
class _InstallRateTableSheet extends StatefulWidget {
  const _InstallRateTableSheet({required this.vm});

  final AppViewModel vm;

  @override
  State<_InstallRateTableSheet> createState() => _InstallRateTableSheetState();
}

class _InstallRateTableSheetState extends State<_InstallRateTableSheet> {
  final _jsonController = TextEditingController();
  final _sourceController = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _jsonController.dispose();
    _sourceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('更新税率表', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              '粘贴税率表 JSON。会先校验档位与法规依据，'
              '通过后写入本地数据库并立即生效；校验失败保留原版本。',
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _sourceController,
              decoration: const InputDecoration(
                labelText: '来源链接（可选）',
                border: OutlineInputBorder(),
                helperText: '例如财政部公告原文地址',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _jsonController,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: '税率表 JSON',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? '处理中…' : '校验并安装'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final raw = _jsonController.text.trim();
    if (raw.isEmpty) {
      setState(() => _error = '请粘贴税率表 JSON');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });

    final ok = await widget.vm.installTaxRateTable(
      raw,
      sourceUrl: _sourceController.text.trim().isEmpty
          ? null
          : _sourceController.text.trim(),
      legalBasis: '用户手动更新',
    );

    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已更新到 ${widget.vm.taxRateVersion}')),
      );
    } else {
      setState(() => _error = widget.vm.taxRateLoadError ?? '更新失败');
    }
  }
}
