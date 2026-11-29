import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/receipt_ocr_parser.dart';
import '../api/receipt_tax_estimator.dart';
import '../app_view_model.dart';

/// 小票估算入口（文本路径，App 与 Web 通用）。
///
/// 设计立场：
/// - 小票不印税额时，税额只能**推算**，永远是估算，不能冒充票面真值；
/// - 推算结果只在内存与页面上展示，**不写入 TaxRecord**（那是真值表）；
/// - 推算逻辑本身在 [ReceiptTaxEstimator] 里，本页只负责收集输入与展示证据。
///
/// App 端的 OCR 路径（拍照 → ML Kit → [ReceiptOcrParser]）之后再接；
/// 先把「文本 → 结构化 → 概率估算」这条链跑通并验证，
/// 避免 OCR 的不确定性掩盖估算本身的问题。
class ReceiptEstimateView extends StatefulWidget {
  const ReceiptEstimateView({super.key});

  @override
  State<ReceiptEstimateView> createState() => _ReceiptEstimateViewState();
}

class _ReceiptEstimateViewState extends State<ReceiptEstimateView> {
  final _textController = TextEditingController();
  final _merchantController = TextEditingController();
  ParsedReceipt? _parsed;
  ReceiptEstimate? _estimate;

  @override
  void dispose() {
    _textController.dispose();
    _merchantController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('小票估算'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildExplainCard(context),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _merchantController,
                    decoration: const InputDecoration(
                      labelText: '商户名（可选）',
                      border: OutlineInputBorder(),
                      helperText: '你扫过这家店的发票时，会用实测税率优先',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _textController,
                    maxLines: 8,
                    decoration: const InputDecoration(
                      labelText: '小票内容',
                      border: OutlineInputBorder(),
                      alignLabelWithHint: true,
                      helperText: '按行粘贴，例如「农夫山泉 3.50」',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: _run,
                        icon: const Icon(Icons.calculate_outlined),
                        label: const Text('估算'),
                      ),
                      const SizedBox(width: 12),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _textController.clear();
                            _merchantController.clear();
                            _parsed = null;
                            _estimate = null;
                          });
                        },
                        child: const Text('清空'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_parsed != null) ...[
            const SizedBox(height: 20),
            _buildParsedSection(context, _parsed!),
          ],
          if (_estimate != null) ...[
            const SizedBox(height: 20),
            _buildEstimateSection(context, _estimate!),
          ],
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildExplainCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline, size: 18),
              const SizedBox(width: 8),
              Text('这是估算，不是票面真值',
                  style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            '小票大多不印税额，只能按「买了什么 → 适用税率」推算。\n'
            '推算结果为概率区间：能确定时给单值，不确定时给区间，'
            '证据不足时不出数字。\n'
            '结果不会写入你的发票真值记录。',
            style: TextStyle(fontSize: 12, height: 1.6),
          ),
        ],
      ),
    );
  }

  Widget _buildParsedSection(BuildContext context, ParsedReceipt parsed) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('识别出的行项', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            if (parsed.merchantName != null)
              Text('商户：${parsed.merchantName}',
                  style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            for (final line in parsed.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                        child: Text(line.name,
                            style: const TextStyle(fontSize: 13))),
                    Text('¥${_yuan(line.amountCents)}',
                        style: const TextStyle(fontSize: 13)),
                  ],
                ),
              ),
            const Divider(height: 20),
            Row(
              children: [
                const Expanded(
                    child: Text('行项合计', style: TextStyle(fontSize: 13))),
                Text('¥${_yuan(parsed.linesTotalCents)}',
                    style: const TextStyle(fontSize: 13)),
              ],
            ),
            if (parsed.printedTotalCents != null)
              Row(
                children: [
                  const Expanded(
                      child: Text('票面合计', style: TextStyle(fontSize: 13))),
                  Text('¥${_yuan(parsed.printedTotalCents!)}',
                      style: const TextStyle(fontSize: 13)),
                ],
              ),
            if (!parsed.reconciled)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '⚠ 行项之和与票面合计差 '
                  '¥${_yuan(parsed.reconciliationGapCents!.abs())}',
                  style: TextStyle(
                      fontSize: 12, color: Theme.of(context).colorScheme.error),
                ),
              ),
            for (final warning in parsed.warnings)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('· $warning',
                    style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.outline)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEstimateSection(BuildContext context, ReceiptEstimate estimate) {
    if (estimate.insufficient) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('证据不足，不估算税额', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              for (final note in estimate.notes)
                Text('· $note',
                    style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.outline)),
            ],
          ),
        ),
      );
    }

    final precise = estimate.isPrecise;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(precise ? Icons.verified_outlined : Icons.help_outline,
                    size: 18),
                const SizedBox(width: 8),
                Text(precise ? '推定税额' : '估算税额',
                    style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                Text(
                  '证据：${estimate.strongestEvidence.label}',
                  style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.outline),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '¥${_yuan(estimate.totalTaxCents)}',
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
            ),
            if (!precise) ...[
              const SizedBox(height: 4),
              Text(
                '95% 区间 ¥${_yuan(estimate.intervalLowCents)} ~ '
                '¥${_yuan(estimate.intervalHighCents)}',
                style: const TextStyle(fontSize: 13),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              '置信度 ${(estimate.confidence * 100).toStringAsFixed(0)}%'
              '${estimate.partial ? ' · 含从量消费税，只算了从价部分' : ''}',
              style: TextStyle(
                  fontSize: 11, color: Theme.of(context).colorScheme.outline),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Text('逐行依据', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            for (final line in estimate.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                            child: Text(line.line.name,
                                style: const TextStyle(fontSize: 13))),
                        Text('¥${_yuan(line.expectedTaxCents)}',
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                      ],
                    ),
                    Text(
                      line.basis,
                      style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.outline),
                    ),
                  ],
                ),
              ),
            if (estimate.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('推理说明', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 4),
              for (final note in estimate.notes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text('· $note',
                      style: TextStyle(
                          fontSize: 11,
                          height: 1.4,
                          color: Theme.of(context).colorScheme.outline)),
                ),
            ],
          ],
        ),
      ),
    );
  }

  void _run() {
    final text = _textController.text;
    if (text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先粘贴小票内容')),
      );
      return;
    }

    final parsed = const ReceiptOcrParser().parseText(text);
    final merchant = _merchantController.text.trim();

    // 商户实测证据：来自本机已标注的发票真值
    final vm = context.read<AppViewModel>();
    MerchantRateEvidence? evidence;
    if (merchant.isNotEmpty) {
      final recordLike = vm.taxRecords
          .where((r) =>
              r.merchantName != null && r.merchantName!.contains(merchant))
          .toList();
      if (recordLike.isNotEmpty) {
        evidence = MerchantRateEvidence(
          merchantName: merchant,
          invoices: [
            for (final r in recordLike)
              MerchantInvoice(
                totalCents: (r.totalAmount * 100).round(),
                taxCents: (r.vatAmount * 100).round(),
              ),
          ],
        );
      }
    }

    final input = ReceiptInput(
      lines: [
        for (final line in parsed.lines)
          ReceiptLine(name: line.name, amountCents: line.amountCents),
      ],
      printedTotalCents: parsed.printedTotalCents,
      printedTaxCents: parsed.printedTaxCents,
      printedNetCents: parsed.printedNetCents,
      printedVatRate: parsed.printedVatRate,
      merchantName: merchant.isEmpty ? parsed.merchantName : merchant,
      merchantEvidence: evidence,
    );

    final estimate = ReceiptTaxEstimator().estimate(input);
    setState(() {
      _parsed = parsed;
      _estimate = estimate;
    });
  }

  static String _yuan(int cents) {
    final sign = cents < 0 ? '-' : '';
    final abs = cents.abs();
    return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }
}
