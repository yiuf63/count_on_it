import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/indirect_tax_models.dart';
import 'indirect_tax_breakdown_card.dart';

class SmartInferenceSection extends StatelessWidget {
  const SmartInferenceSection({
    super.key,
    required this.amountController,
    required this.merchantController,
    required this.descriptionController,
    required this.merchantName,
    required this.result,
    required this.isCalculating,
    required this.onAmountChanged,
    required this.onMerchantChanged,
    required this.onDescriptionChanged,
    required this.onScanInvoice,
    required this.onScanReceipt,
    required this.onRunInference,
    required this.onSave,
  });

  final TextEditingController amountController;
  final TextEditingController merchantController;
  final TextEditingController descriptionController;
  final String? merchantName;
  final IndirectTaxResult? result;
  final bool isCalculating;
  final ValueChanged<String> onAmountChanged;
  final VoidCallback onMerchantChanged;
  final VoidCallback onDescriptionChanged;
  final VoidCallback onScanInvoice;
  final VoidCallback onScanReceipt;
  final VoidCallback onRunInference;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final amount = double.tryParse(amountController.text) ?? 0.0;
    final canRun = amount > 0 && !isCalculating;
    final hasResult = result != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SharedAmountInput(
          controller: amountController,
          onChanged: onAmountChanged,
          onScanInvoice: onScanInvoice,
          onScanReceipt: onScanReceipt,
        ),
        const SizedBox(height: 16),
        MerchantInput(
          controller: merchantController,
          onChanged: onMerchantChanged,
        ),
        const SizedBox(height: 16),
        DescriptionInput(
          controller: descriptionController,
          onChanged: onDescriptionChanged,
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: canRun ? onRunInference : null,
          icon: const Icon(Icons.auto_awesome),
          label: Text(hasResult ? '重新智能推断' : '开始智能推断'),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (isCalculating)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: CircularProgressIndicator(),
            ),
          )
        else if (result != null)
          IndirectTaxBreakdownCard(
            result: result!,
            merchantName: merchantName,
            onSave: onSave,
          ),
      ],
    );
  }
}

class SharedAmountInput extends StatelessWidget {
  const SharedAmountInput({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onScanInvoice,
    required this.onScanReceipt,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onScanInvoice;
  final VoidCallback onScanReceipt;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '总金额 (含税)',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.secondary,
                    fontWeight: FontWeight.bold,
                  ),
            ),
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: onScanInvoice,
                  tooltip: '扫描发票',
                ),
                IconButton(
                  icon: const Icon(Icons.camera_alt_outlined),
                  onPressed: onScanReceipt,
                  tooltip: '扫描小票',
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: Theme.of(context).textTheme.displaySmall,
          decoration: const InputDecoration(
            hintText: '0.00',
            prefixText: '¥ ',
            border: InputBorder.none,
          ),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
          ],
          onChanged: onChanged,
        ),
        const Divider(thickness: 2),
      ],
    );
  }
}

class MerchantInput extends StatelessWidget {
  const MerchantInput({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '商户名称（可选）',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.secondary,
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          onChanged: (_) => onChanged(),
          decoration: const InputDecoration(
            hintText: '例：星巴克、海底捞、永辉超市',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.store_outlined),
          ),
        ),
      ],
    );
  }
}

class DescriptionInput extends StatelessWidget {
  const DescriptionInput({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '消费描述（可选）',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.secondary,
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          maxLines: 2,
          maxLength: 100,
          onChanged: (_) => onChanged(),
          decoration: const InputDecoration(
            hintText: '例：在星巴克买了两杯拿铁咖啡',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}
