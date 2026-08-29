import 'package:flutter/material.dart';

import '../api/policy_model.dart';
import '../api/vat_calculator.dart';
import 'smart_inference_section.dart';
import 'vat_result_card.dart';

class TraditionalVATSection extends StatelessWidget {
  const TraditionalVATSection({
    super.key,
    required this.amountController,
    required this.merchantName,
    required this.result,
    required this.rates,
    required this.selectedRate,
    required this.onAmountChanged,
    required this.onRateSelected,
    required this.onSave,
    required this.onScanInvoice,
    required this.onScanReceipt,
  });

  final TextEditingController amountController;
  final String? merchantName;
  final VATResult? result;
  final List<VATRate> rates;
  final double selectedRate;
  final ValueChanged<String> onAmountChanged;
  final ValueChanged<double> onRateSelected;
  final VoidCallback onSave;
  final VoidCallback onScanInvoice;
  final VoidCallback onScanReceipt;

  @override
  Widget build(BuildContext context) {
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
        TraditionalRateSelector(
          rates: rates,
          selectedRate: selectedRate,
          onSelected: onRateSelected,
        ),
        const SizedBox(height: 32),
        if (result != null) ...[
          VATResultCard(result: result!),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: onSave,
            icon: const Icon(Icons.bookmark_add_outlined),
            label: Text(
              merchantName == null ? '保存此计算结果' : '保存来自 $merchantName 的记录',
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class TraditionalRateSelector extends StatelessWidget {
  const TraditionalRateSelector({
    super.key,
    required this.rates,
    required this.selectedRate,
    required this.onSelected,
  });

  final List<VATRate> rates;
  final double selectedRate;
  final ValueChanged<double> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '适用税率',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.secondary,
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 16),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: rates.map((rate) {
              final isSelected = selectedRate == rate.value;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: InkWell(
                  onTap: () => onSelected(rate.value),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 100,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                      border: isSelected
                          ? Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 2,
                            )
                          : null,
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${(rate.value * 100).toInt()}%',
                          style:
                              Theme.of(context).textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: isSelected
                                        ? Theme.of(context)
                                            .colorScheme
                                            .onPrimaryContainer
                                        : Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                  ),
                        ),
                        Text(
                          rate.description,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: isSelected
                                        ? Theme.of(context)
                                            .colorScheme
                                            .onPrimaryContainer
                                        : Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                  ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}
