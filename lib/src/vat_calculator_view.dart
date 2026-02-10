import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:count_on_it/src/vat_view_model.dart';
import 'package:flutter/services.dart';
import 'package:count_on_it/src/widgets/vat_result_card.dart';

class VATCalculatorView extends StatelessWidget {
  const VATCalculatorView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('增值税计算器'),
        centerTitle: true,
        elevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
      ),
      body: Consumer<VATViewModel>(
        builder: (context, viewModel, child) {
          return Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildAmountInput(context, viewModel),
                const SizedBox(height: 32),
                _buildTaxRateSelector(context, viewModel),
                const SizedBox(height: 48),
                if (viewModel.result != null) VATResultCard(result: viewModel.result!),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildAmountInput(BuildContext context, VATViewModel viewModel) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '总金额 (含税)',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.secondary,
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 8),
        TextField(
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
          onChanged: (value) {
            final amount = double.tryParse(value) ?? 0.0;
            viewModel.setTotalAmount(amount);
          },
        ),
        const Divider(thickness: 2),
      ],
    );
  }

  Widget _buildTaxRateSelector(BuildContext context, VATViewModel viewModel) {
    final rates = [
      {'label': '13%', 'value': 0.13, 'desc': '标准货物'},
      {'label': '9%', 'value': 0.09, 'desc': '生活物资'},
      {'label': '6%', 'value': 0.06, 'desc': '服务业'},
    ];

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
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: rates.map((rate) {
            final isSelected = viewModel.taxRate == rate['value'];
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4.0),
                child: InkWell(
                  onTap: () => viewModel.setTaxRate(rate['value'] as double),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? Theme.of(context).colorScheme.primaryContainer
                          : Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                      border: isSelected
                          ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2)
                          : null,
                    ),
                    child: Column(
                      children: [
                        Text(
                          rate['label'] as String,
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: isSelected
                                    ? Theme.of(context).colorScheme.onPrimaryContainer
                                    : Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                        ),
                        Text(
                          rate['desc'] as String,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: isSelected
                                    ? Theme.of(context).colorScheme.onPrimaryContainer
                                    : Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}
