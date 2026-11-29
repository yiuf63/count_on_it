import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/direct_tax.dart';
import '../app_view_model.dart';

/// 直接税申报入口：用户自己知道的部分。
///
/// 设计立场见 `api/direct_tax.dart` 的文件头：
/// 只有车辆购置税提供公式推算，其余税种只做申报录入，
/// 因为它们的实际税额取决于地方税率与具体情形，猜出来的是假数字。
class DirectTaxView extends StatefulWidget {
  const DirectTaxView({super.key});

  @override
  State<DirectTaxView> createState() => _DirectTaxViewState();
}

class _DirectTaxViewState extends State<DirectTaxView> {
  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AppViewModel>();
    final entries = vm.directTaxEntries;
    final summary = vm.directTaxSummaryFor();

    return Scaffold(
      appBar: AppBar(title: const Text('直接税申报'), centerTitle: true),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddSheet(context, vm),
        icon: const Icon(Icons.add),
        label: const Text('申报一笔'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildSummaryCard(context, summary),
          const SizedBox(height: 16),
          if (entries.isEmpty)
            _buildEmpty(context)
          else
            ...entries.asMap().entries.map(
                  (e) => _buildEntryTile(context, vm, e.key, e.value),
                ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(BuildContext context, DirectTaxSummary summary) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${DateTime.now().year} 年已申报的直接税',
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onTertiaryContainer,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '¥${summary.totalYuanText}',
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            '共 ${summary.count} 笔。直接税无法转嫁，是你自己承担的税。',
            style: const TextStyle(fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(Icons.description_outlined,
                size: 40, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 12),
            const Text('还没有申报记录'),
            const SizedBox(height: 4),
            Text(
              '房产税、车辆购置税、契税、车船税等，\n从完税凭证上照抄真实税额即可',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntryTile(
    BuildContext context,
    AppViewModel vm,
    int index,
    DirectTaxEntry entry,
  ) {
    return Card(
      child: ListTile(
        leading: Icon(
          entry.kind == DirectTaxKind.vehiclePurchaseTax
              ? Icons.directions_car_outlined
              : Icons.receipt_outlined,
        ),
        title: Text(entry.note?.isNotEmpty == true
            ? '${entry.kind.label} · ${entry.note}'
            : entry.kind.label),
        subtitle: Text(
          '${entry.paidAt.year}-'
          '${entry.paidAt.month.toString().padLeft(2, '0')}-'
          '${entry.paidAt.day.toString().padLeft(2, '0')}'
          '${entry.sourceUrl != null ? ' · 有依据' : ''}',
          style: const TextStyle(fontSize: 11),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '¥${entry.amountYuanText}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: () => vm.removeDirectTaxEntry(index),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddSheet(BuildContext context, AppViewModel vm) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _AddDirectTaxSheet(vm: vm),
    );
  }
}

/// 新增申报的表单。
class _AddDirectTaxSheet extends StatefulWidget {
  const _AddDirectTaxSheet({required this.vm});

  final AppViewModel vm;

  @override
  State<_AddDirectTaxSheet> createState() => _AddDirectTaxSheetState();
}

class _AddDirectTaxSheetState extends State<_AddDirectTaxSheet> {
  DirectTaxKind _kind = DirectTaxKind.propertyTax;
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  final _priceController = TextEditingController();
  bool _vehicleMode = false;

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    _priceController.dispose();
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
            Text('申报直接税', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            DropdownButtonFormField<DirectTaxKind>(
              initialValue: _kind,
              decoration: const InputDecoration(labelText: '税种'),
              items: DirectTaxKind.values
                  .map((k) => DropdownMenuItem(value: k, child: Text(k.label)))
                  .toList(),
              onChanged: (k) {
                if (k == null) return;
                setState(() {
                  _kind = k;
                  _vehicleMode = k == DirectTaxKind.vehiclePurchaseTax;
                });
              },
            ),
            const SizedBox(height: 8),
            Text(
              _kind.basis,
              style: TextStyle(
                fontSize: 11,
                height: 1.4,
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
            const SizedBox(height: 16),
            if (_vehicleMode) ...[
              TextField(
                controller: _priceController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '含税车价（元）',
                  helperText: '按车辆购置税法第十条，计税价格不含增值税，故 ÷1.13',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              _buildVehiclePreview(),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: '实缴税额（元）',
                helperText:
                    _vehicleMode ? '可留空：点"用公式填入"自动算出（不含减免）' : '从完税凭证或缴纳记录上照抄',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteController,
              decoration: const InputDecoration(
                labelText: '备注（可选）',
                helperText: '例如车型、房号、合同类型',
              ),
            ),
            const SizedBox(height: 20),
            if (_vehicleMode)
              OutlinedButton(
                onPressed: _fillVehicleTax,
                child: const Text('用公式填入'),
              ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _submit,
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVehiclePreview() {
    final cents = _parseYuanToCents(_priceController.text);
    if (cents == null || cents <= 0) return const SizedBox.shrink();
    final breakdown = DirectTaxCalculator.vehiclePurchaseTaxBreakdown(
      priceIncludingVatCents: cents,
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: breakdown.derivation
            .map((line) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(line, style: const TextStyle(fontSize: 11)),
                ))
            .toList(),
      ),
    );
  }

  void _fillVehicleTax() {
    final cents = _parseYuanToCents(_priceController.text);
    if (cents == null || cents <= 0) return;
    final tax =
        DirectTaxCalculator.vehiclePurchaseTax(priceIncludingVatCents: cents);
    setState(() {
      _amountController.text = (tax / 100).toStringAsFixed(2);
    });
  }

  Future<void> _submit() async {
    final cents = _parseYuanToCents(_amountController.text);
    if (cents == null || cents <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写有效的实缴税额')),
      );
      return;
    }
    final note = _noteController.text.trim();
    await widget.vm.addDirectTaxEntry(
      DirectTaxEntry(
        kind: _kind,
        amountCents: cents,
        paidAt: DateTime.now(),
        note: note.isEmpty ? null : note,
        sourceUrl: _kind == DirectTaxKind.vehiclePurchaseTax
            ? DirectTaxCalculator.vehiclePurchaseTaxLawUrl
            : null,
      ),
    );
    if (!mounted) return;
    Navigator.pop(context);
  }

  /// 元文本 → 整数分。允许 "12,345.67" 这类带千分位与空格的输入。
  static int? _parseYuanToCents(String raw) {
    final cleaned = raw.replaceAll(',', '').replaceAll(' ', '').trim();
    if (cleaned.isEmpty) return null;
    final value = double.tryParse(cleaned);
    if (value == null || value <= 0) return null;
    return (value * 100).round();
  }
}
