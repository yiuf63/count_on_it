import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:count_on_it/src/vat_view_model.dart';
import 'package:flutter/services.dart';
import 'package:count_on_it/src/widgets/vat_result_card.dart';
import 'package:count_on_it/src/widgets/ocr_scanner_view.dart';
import 'package:count_on_it/src/widgets/ocr_result_dialog.dart';
import 'package:count_on_it/src/api/ocr_parser.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:count_on_it/src/tax_footprint_view.dart';

import 'package:count_on_it/src/api/policy_model.dart';
import 'package:count_on_it/src/educational_center_view.dart';

class VATCalculatorView extends StatefulWidget {
  const VATCalculatorView({super.key});

  @override
  State<VATCalculatorView> createState() => _VATCalculatorViewState();
}

class _VATCalculatorViewState extends State<VATCalculatorView> {
  final TextEditingController _amountController = TextEditingController();
  String? _currentMerchantName;

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('增值税计算器'),
        centerTitle: true,
        elevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        leading: IconButton(
          icon: const Icon(Icons.school_outlined),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const EducationalCenterView()),
            );
          },
          tooltip: '科普中心',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const TaxFootprintView()),
              );
            },
            tooltip: '纳税足迹',
          ),
        ],
      ),
      body: Consumer<VATViewModel>(
        builder: (context, viewModel, child) {
          // 同步输入框文字（如果 ViewModel 发生变化）
          if (viewModel.totalAmount.toString() != _amountController.text &&
              viewModel.totalAmount != 0) {
            _amountController.text = viewModel.totalAmount.toStringAsFixed(2);
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildAmountInput(context, viewModel),
                const SizedBox(height: 32),
                _buildTaxRateSelector(context, viewModel),
                const SizedBox(height: 48),
                if (viewModel.result != null) ...[
                  VATResultCard(result: viewModel.result!),
                  const SizedBox(height: 24),
                  _buildSaveButton(context, viewModel),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSaveButton(BuildContext context, VATViewModel viewModel) {
    return OutlinedButton.icon(
      onPressed: () async {
        await viewModel.saveCurrentRecord(merchantName: _currentMerchantName);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('已保存到纳税足迹'), duration: Duration(seconds: 1)),
          );
        }
      },
      icon: const Icon(Icons.bookmark_add_outlined),
      label: Text(_currentMerchantName == null ? '保存此计算结果' : '保存来自 $_currentMerchantName 的记录'),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _buildAmountInput(BuildContext context, VATViewModel viewModel) {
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
            IconButton(
              icon: const Icon(Icons.camera_alt_outlined),
              onPressed: () => _startOCRFlow(context, viewModel),
              tooltip: '扫描小票',
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _amountController,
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

  Future<void> _startOCRFlow(BuildContext context, VATViewModel viewModel) async {
    // 1. 打开相机拍摄小票
    final String? imagePath = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const OCRScannerView()),
    );

    if (imagePath == null) return;

    // 2. 执行 OCR 识别
    if (!context.mounted) return;
    _showLoading(context, '正在识别...');

    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final textRecognizer = TextRecognizer(script: TextRecognitionScript.chinese);
      final RecognizedText recognizedText = await textRecognizer.processImage(inputImage);
      await textRecognizer.close();

      // 3. 解析文本提取金额
      final parser = OCRParser();
      final OCRResult ocrResult = parser.parse(recognizedText.text);

      // 4. 关闭加载提示并弹出核对框
      if (!context.mounted) return;
      Navigator.pop(context); // Close loading

      if (!context.mounted) return;
      final OCRDialogResult? confirmedResult = await showDialog<OCRDialogResult>(
        context: context,
        builder: (_) => OCRResultDialog(
          result: ocrResult,
          config: viewModel.policyConfig,
        ),
      );

      if (confirmedResult != null && context.mounted) {
        setState(() {
          _currentMerchantName = confirmedResult.merchantName;
        });
        viewModel.setTaxRate(confirmedResult.selectedRate);
        viewModel.setTotalAmount(confirmedResult.amount);
        _amountController.text = confirmedResult.amount.toStringAsFixed(2);
      }
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context); // Close loading
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('识别失败: $e')),
      );
    }
  }

  void _showLoading(BuildContext context, String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 24),
            Text(message),
          ],
        ),
      ),
    );
  }

  Widget _buildTaxRateSelector(BuildContext context, VATViewModel viewModel) {
    final rates = viewModel.policyConfig?.rates ?? [
      VATRate(id: 'r13', value: 0.13, description: '标准货物', legalUri: ''),
      VATRate(id: 'r9', value: 0.09, description: '生活物资', legalUri: ''),
      VATRate(id: 'r6', value: 0.06, description: '服务业', legalUri: ''),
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
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: rates.map((rate) {
              final isSelected = viewModel.taxRate == rate.value;
              return Padding(
                padding: const EdgeInsets.only(right: 8.0),
                child: InkWell(
                  onTap: () => viewModel.setTaxRate(rate.value),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 100,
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
                          '${(rate.value * 100).toInt()}%',
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: isSelected
                                    ? Theme.of(context).colorScheme.onPrimaryContainer
                                    : Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                        ),
                        Text(
                          rate.description,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: isSelected
                                    ? Theme.of(context).colorScheme.onPrimaryContainer
                                    : Theme.of(context).colorScheme.onSurfaceVariant,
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