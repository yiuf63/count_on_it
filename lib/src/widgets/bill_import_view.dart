import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:universal_io/io.dart';

import '../api/bill_tax_estimator.dart';
import '../app_view_model.dart';

/// 账单导入：支付宝/微信账单 CSV → 估算轨税额。
///
/// 铁律呈现：金额真实（来自账单），税额为知识库估算（带区间与依据），
/// 与发票真值严格分离展示，永不混入"真值"合计。
class BillImportView extends StatefulWidget {
  const BillImportView({super.key});

  @override
  State<BillImportView> createState() => _BillImportViewState();
}

class _BillImportViewState extends State<BillImportView> {
  final _controller = TextEditingController();
  bool _processing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AppViewModel>();
    final summary = vm.billSummary;

    return Scaffold(
      appBar: AppBar(title: const Text('账单估算'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildDisclaimer(context),
          const SizedBox(height: 20),
          _buildInput(context),
          if (_processing) ...[
            const SizedBox(height: 24),
            const Center(child: CircularProgressIndicator()),
          ],
          if (summary != null && !_processing) ...[
            const SizedBox(height: 24),
            _buildSummary(context, summary),
          ],
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildDisclaimer(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline,
              size: 20,
              color: Theme.of(context).colorScheme.onSecondaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '账单金额是真实的，但税额只能按知识库税率估算——'
              '因为账单上没有印税。结果以区间呈现，仅供参考，'
              '不计入"发票真值"统计。想要精确税额，请扫描发票。',
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: Theme.of(context)
                    .colorScheme
                    .onSecondaryContainer
                    .withValues(alpha: 0.9),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInput(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _controller,
          maxLines: 6,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: '粘贴支付宝/微信账单 CSV 内容\n'
                '（账单明细页 → 导出 CSV → 复制内容粘贴到这里）',
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _processing ? null : _importFromText,
                icon: const Icon(Icons.calculate),
                label: const Text('估算税额'),
              ),
            ),
            const SizedBox(width: 12),
            OutlinedButton.icon(
              onPressed: _processing ? null : _importFromFile,
              icon: const Icon(Icons.upload_file),
              label: const Text('选择文件'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _importFromText() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    await _runImport(text);
  }

  Future<void> _importFromFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['csv', 'txt'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      String? text;
      if (file.bytes != null) {
        // Web / 部分平台直接给字节
        text = String.fromCharCodes(file.bytes!);
      } else if (file.path != null) {
        text = await File(file.path!).readAsString();
      }
      if (text == null) return;
      await _runImport(text);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('读取文件失败：$e')),
        );
      }
    }
  }

  Future<void> _runImport(String text) async {
    setState(() => _processing = true);
    try {
      final summary = await context.read<AppViewModel>().importBillText(text);
      if (!mounted) return;
      setState(() => _processing = false);
      if (summary == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未识别到账单记录，请检查 CSV 格式')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _processing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$e')),
      );
    }
  }

  Widget _buildSummary(BuildContext context, BillImportSummary summary) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('估算结果', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          '共 ${summary.totalEntries} 笔支出 · '
          '识别 ${summary.matched.length} 笔 · '
          '覆盖率 ${(summary.coverage * 100).toStringAsFixed(0)}%',
          style: TextStyle(color: scheme.outline, fontSize: 13),
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '这些支出里大约有',
                style: TextStyle(
                  color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '¥${summary.estimatedTaxLow.toStringAsFixed(0)}'
                ' ~ '
                '¥${summary.estimatedTaxHigh.toStringAsFixed(0)}',
                style: TextStyle(
                  color: scheme.onPrimaryContainer,
                  fontSize: 34,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '的隐性税额（估算区间）。'
                '下界按小规模纳税人 3%，上界按匹配品类的法定税率。',
                style: TextStyle(
                  color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text('明细（前 50 笔）', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final est in summary.matched.take(50))
          _buildEstimateRow(context, est),
        if (summary.unmatchedCount > 0) ...[
          const SizedBox(height: 12),
          Text(
            '另有 ${summary.unmatchedCount} 笔无法识别品类，未产生税额估算。',
            style: TextStyle(color: scheme.outline, fontSize: 13),
          ),
        ],
      ],
    );
  }

  Widget _buildEstimateRow(BuildContext context, BillTaxEstimate est) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(
          est.entry.description.isNotEmpty ? est.entry.description : '（无说明）',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${est.fromMeasured ? '实测税率' : (est.category?.name ?? '')} · ¥${est.entry.amount.toStringAsFixed(2)}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '≈ ¥${est.estimatedTax.toStringAsFixed(2)}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            Text(
              '${est.taxRangeLow.toStringAsFixed(1)}~'
              '${est.taxRangeHigh.toStringAsFixed(1)}',
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
