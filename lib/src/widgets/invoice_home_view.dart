import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design/app_tokens.dart';
import '../design/ledger_components.dart';
import 'package:provider/provider.dart';

import '../api/database_service.dart';
import '../api/invoice_parser.dart';
import '../api/merchant_rate_library.dart';
import '../app_view_model.dart';
import 'bill_import_view.dart';
import 'invoice_scanner_view.dart';
import 'receipt_estimate_view.dart';

/// 发票页：看见真税的唯一入口。
///
/// 发票上印着真实的税额——这是唯一零估算的数据来源。
/// 所有平台均可实时扫码（mobile_scanner 6.x 自带 Web 实现，
/// 浏览器内通过 getUserMedia + zxing-js 解码）；粘贴发票文本作为兜底入口。
class InvoiceHomeView extends StatelessWidget {
  const InvoiceHomeView({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AppViewModel>();
    final profiles = vm.merchantRateProfiles;

    return Scaffold(
      appBar: AppBar(title: const Text('看见真税'), centerTitle: true),
      body: ReadableWidth(
        maxWidth: AppLayout.readableMax,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            _buildPhilosophyCard(context),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () => _openScanner(context),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('扫描发票二维码'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _openTextEntry(context),
              icon: const Icon(Icons.paste_outlined),
              label: const Text('粘贴电子发票内容'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ReceiptEstimateView()),
              ),
              icon: const Icon(Icons.receipt_outlined),
              label: const Text('小票估算（粘贴小票内容）'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
            const SizedBox(height: 24),
            Card(
              child: ListTile(
                leading: const Icon(Icons.receipt_long),
                title: const Text('账单估算'),
                subtitle: const Text(
                  '导入支付宝/微信账单 CSV，按知识库估算税额区间（非真值）',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const BillImportView()),
                ),
              ),
            ),
            if (profiles.isNotEmpty) ...[
              const SizedBox(height: 24),
              _buildRateProfiles(context, profiles),
            ],
            if (kIsWeb) ...[
              const SizedBox(height: 8),
              Text(
                '网页版扫码需要摄像头权限；若无摄像头，可使用粘贴入口。',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 24),
            _buildTip(context),
          ],
        ),
      ),
    );
  }

  /// 商户实测税率档案：本机发票真值聚合出的"商户→税率"
  Widget _buildRateProfiles(
      BuildContext context, List<MerchantRateProfile> profiles) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('商户税率档案', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          '来自你标注过的发票真值；满 ${MerchantRateLibrary.measuredThreshold} 张即为"实测"，'
          '账单估算会优先使用',
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
        const SizedBox(height: 8),
        for (final p in profiles.take(10))
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(p.merchantName),
              subtitle: Text(
                '${p.invoiceCount} 张发票 · '
                '税额合计 ¥${p.totalTax.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 12),
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${(p.effectiveRate * 100).toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  Text(
                    p.isMeasured ? '实测' : '积累中',
                    style: TextStyle(
                      fontSize: 10,
                      color: p.isMeasured
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.outline,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPhilosophyCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '为什么从发票开始？',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '发票是少数印着真实税额的地方。扫一张发票，'
            '就能看见这笔消费里真实的税——不用估算，不用假设。',
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: Theme.of(context)
                  .colorScheme
                  .onPrimaryContainer
                  .withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTip(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_outline,
              size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '下次消费时，试着索要一张发票。'
              '每一张被看见的发票，都是纳税人意识的一次累积。',
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openScanner(BuildContext context) async {
    final invoiceData = await Navigator.push<InvoiceData?>(
      context,
      MaterialPageRoute(builder: (_) => const InvoiceScannerView()),
    );
    if (invoiceData == null || !context.mounted) return;

    // 由结构化数据重建标准二维码字符串，走统一的解析落库路径
    final qr = invoiceData.rawContent ??
        '01,${invoiceData.invoiceCode},${invoiceData.invoiceNumber},'
            '${invoiceData.amountExcludingTax},${invoiceData.taxAmount},'
            '${invoiceData.date},${invoiceData.checksum}';

    final record = await context.read<AppViewModel>().addInvoiceFromQR(qr);
    if (!context.mounted) return;
    if (record != null) {
      _showResult(context, record);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无法识别该二维码，请确认是增值税发票')),
      );
    }
  }

  void _openTextEntry(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _InvoiceTextEntry(showAsSheet: true),
    );
  }

  void _showResult(BuildContext context, TaxRecord record) {
    showDialog<void>(
      context: context,
      builder: (_) => _InvoiceResultDialog(record: record),
    );
  }
}

/// 扫码结果弹窗：展示票面真值 + 可选商户标注。
class _InvoiceResultDialog extends StatefulWidget {
  final TaxRecord record;

  const _InvoiceResultDialog({required this.record});

  @override
  State<_InvoiceResultDialog> createState() => _InvoiceResultDialogState();
}

class _InvoiceResultDialogState extends State<_InvoiceResultDialog> {
  late final TextEditingController _merchantController;

  @override
  void initState() {
    super.initState();
    _merchantController =
        TextEditingController(text: widget.record.merchantName ?? '');
  }

  @override
  void dispose() {
    _merchantController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    // 二维码不含商户信息，此时允许补录（V2 众包税率库的数据源）
    final canAnnotate = record.id != null && record.merchantName == null;

    return AlertDialog(
      title: const Text('这笔消费里的税'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '¥${record.indirectTaxTotal.toStringAsFixed(2)}',
            style: TextStyle(
              fontSize: 36,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text('价税合计：¥${record.totalAmount.toStringAsFixed(2)}'),
          Text('不含税金额：¥${record.netAmount.toStringAsFixed(2)}'),
          const SizedBox(height: 12),
          Text(
            '这个数字直接来自票面，是真实的税额。',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
          if (canAnnotate) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _merchantController,
              decoration: const InputDecoration(
                labelText: '商户或品类（可选）',
                hintText: '例如：海底捞 / 餐饮服务',
                border: OutlineInputBorder(),
                helperText: '帮助建立商户实测税率库，不会上传发票原文',
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(canAnnotate ? '跳过' : '记下了'),
        ),
        if (canAnnotate)
          FilledButton(
            onPressed: () async {
              final name = _merchantController.text.trim();
              if (name.isNotEmpty) {
                await context
                    .read<AppViewModel>()
                    .annotateInvoiceMerchant(record.id!, name);
              }
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('保存标注'),
          ),
      ],
    );
  }
}

/// 粘贴电子发票文本（Web 常驻 / 移动端底部弹窗）
class _InvoiceTextEntry extends StatefulWidget {
  final bool showAsSheet;

  const _InvoiceTextEntry({this.showAsSheet = false});

  @override
  State<_InvoiceTextEntry> createState() => _InvoiceTextEntryState();
}

class _InvoiceTextEntryState extends State<_InvoiceTextEntry> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: widget.showAsSheet ? 20 : 0,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: widget.showAsSheet ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showAsSheet) ...[
            Text('粘贴电子发票内容', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: _controller,
            maxLines: 8,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: '粘贴发票上的文字，例如：\n'
                  '增值税电子普通发票\n'
                  '金额: 100.00\n'
                  '税额: 6.00\n'
                  '价税合计: 106.00',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _parse,
            child: const Text('解析税额'),
          ),
        ],
      ),
    );
  }

  void _parse() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    final messenger = ScaffoldMessenger.of(context);
    final record = await context.read<AppViewModel>().addInvoiceFromText(text);
    if (!mounted) return;

    if (record != null) {
      if (widget.showAsSheet) Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
              '已记录：税额 ¥${record.indirectTaxTotal.toStringAsFixed(2)}（价税合计 ¥${record.totalAmount.toStringAsFixed(2)}）'),
        ),
      );
    } else {
      messenger.showSnackBar(
        const SnackBar(content: Text('无法解析，请确认文本中包含"金额/税额"等发票信息')),
      );
    }
  }
}
