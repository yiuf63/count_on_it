import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:provider/provider.dart';

import 'api/indirect_tax_models.dart';
import 'api/invoice_parser.dart';
import 'api/ocr_parser.dart';
import 'api/policy_model.dart';
import 'educational_center_view.dart';
import 'tax_footprint_view.dart';
import 'vat_view_model.dart';
import 'widgets/invoice_scanner_view.dart';
import 'widgets/ocr_result_dialog.dart';
import 'widgets/ocr_scanner_view.dart';
import 'widgets/pending_queue_view.dart';
import 'widgets/smart_inference_section.dart';
import 'widgets/traditional_vat_section.dart';

class VATCalculatorView extends StatefulWidget {
  const VATCalculatorView({super.key});

  @override
  State<VATCalculatorView> createState() => _VATCalculatorViewState();
}

class _VATCalculatorViewState extends State<VATCalculatorView> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _merchantController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  bool _useSmartInference = true;

  String? get _merchantName {
    final value = _merchantController.text.trim();
    return value.isEmpty ? null : value;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _merchantController.dispose();
    _descriptionController.dispose();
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
            icon: const Icon(Icons.queue_music_outlined),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PendingQueueView()),
              );
            },
            tooltip: '待计算队列',
          ),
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
          if (viewModel.totalAmount != 0 &&
              viewModel.totalAmount.toString() != _amountController.text) {
            _amountController.text = viewModel.totalAmount.toStringAsFixed(2);
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSmartInferenceToggle(context, viewModel),
                const SizedBox(height: 16),
                _useSmartInference
                    ? SmartInferenceSection(
                        amountController: _amountController,
                        merchantController: _merchantController,
                        descriptionController: _descriptionController,
                        merchantName: _merchantName,
                        result: viewModel.indirectTaxResult,
                        isCalculating: viewModel.isCalculating,
                        onAmountChanged: (_) {
                          viewModel.clearIndirectTaxResult();
                          setState(() {});
                        },
                        onMerchantChanged: () {
                          viewModel.clearIndirectTaxResult();
                          setState(() {});
                        },
                        onDescriptionChanged: () {
                          viewModel.clearIndirectTaxResult();
                          setState(() {});
                        },
                        onScanInvoice: () =>
                            _showInvoiceScanDialog(context, viewModel),
                        onScanReceipt: () => _startOCRFlow(context, viewModel),
                        onRunInference: () => _runSmartInference(viewModel),
                        onSave: viewModel.indirectTaxResult == null
                            ? null
                            : () => _saveSmartResult(viewModel),
                      )
                    : TraditionalVATSection(
                        amountController: _amountController,
                        merchantName: _merchantName,
                        result: viewModel.result,
                        rates:
                            viewModel.policyConfig?.rates ?? _fallbackRates(),
                        selectedRate: viewModel.taxRate,
                        onAmountChanged: (value) {
                          viewModel.setTotalAmount(
                            double.tryParse(value) ?? 0.0,
                          );
                        },
                        onRateSelected: viewModel.setTaxRate,
                        onSave: () => _saveTraditionalResult(viewModel),
                        onScanInvoice: () =>
                            _showInvoiceScanDialog(context, viewModel),
                        onScanReceipt: () => _startOCRFlow(context, viewModel),
                      ),
                if (viewModel.pendingQueue.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _buildPendingQueueHint(context, viewModel),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSmartInferenceToggle(
      BuildContext context, VATViewModel viewModel) {
    return Card(
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              _useSmartInference
                  ? Icons.auto_awesome
                  : Icons.calculate_outlined,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _useSmartInference ? '智能推断模式' : '传统手动模式',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  Text(
                    _useSmartInference ? 'AI 自动识别商品类型和税率' : '手动选择税率',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                ],
              ),
            ),
            Switch(
              value: _useSmartInference,
              onChanged: (value) {
                setState(() {
                  _useSmartInference = value;
                });
                if (value) {
                  viewModel.clearIndirectTaxResult();
                } else {
                  viewModel.setTotalAmount(
                    double.tryParse(_amountController.text) ?? 0.0,
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPendingQueueHint(BuildContext context, VATViewModel viewModel) {
    final count = viewModel.pendingQueue.length;

    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const PendingQueueView()),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              Icons.cloud_upload_outlined,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '有 $count 笔消费待计算',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color:
                              Theme.of(context).colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  Text(
                    '点击查看详情',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context)
                          .colorScheme
                          .onPrimaryContainer
                          .withValues(alpha: 0.7),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.arrow_forward_ios,
              size: 16,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _saveTraditionalResult(VATViewModel viewModel) async {
    await viewModel.saveCurrentRecord(merchantName: _merchantName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已保存到纳税足迹'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  Future<void> _saveSmartResult(VATViewModel viewModel) async {
    if (viewModel.indirectTaxResult == null) return;

    await viewModel.saveIndirectTaxRecord(merchantName: _merchantName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已保存到纳税足迹'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  Future<void> _showInvoiceScanDialog(
      BuildContext context, VATViewModel viewModel) async {
    final invoiceData = await Navigator.push<InvoiceData>(
      context,
      MaterialPageRoute(builder: (_) => const InvoiceScannerView()),
    );

    if (invoiceData == null || !context.mounted) return;

    _showLoading(context, '正在计算税额...');

    try {
      final input = ConsumptionInput(
        paidAmount: invoiceData.totalAmount,
        userDescription: '发票扫描 - ${invoiceData.invoiceCode}',
        merchantName: '发票 ${invoiceData.invoiceNumber}',
        timestamp: DateTime.now(),
        source: InputSource.invoiceQR,
      );

      final parser = InvoiceParser();
      final result = parser.createResultFromInvoice(
        invoice: invoiceData,
        input: input,
      );

      if (!context.mounted) {
        Navigator.pop(context);
        return;
      }

      Navigator.pop(context);

      setState(() {
        _useSmartInference = true;
        _merchantController.text = '发票 ${invoiceData.invoiceNumber}';
      });
      viewModel.setTotalAmount(invoiceData.totalAmount);
      viewModel.setIndirectTaxResult(result);

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '已识别发票：${invoiceData.invoiceCode} - ¥${invoiceData.totalAmount.toStringAsFixed(2)}',
          ),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('处理失败：$e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _startOCRFlow(
      BuildContext context, VATViewModel viewModel) async {
    final String? imagePath = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const OCRScannerView()),
    );

    if (imagePath == null) return;

    if (!context.mounted) return;
    _showLoading(context, '正在识别...');

    try {
      final inputImage = InputImage.fromFilePath(imagePath);
      final textRecognizer =
          TextRecognizer(script: TextRecognitionScript.chinese);
      final recognizedText = await textRecognizer.processImage(inputImage);
      await textRecognizer.close();

      final parser = OCRParser();
      final ocrResult = parser.parse(recognizedText.text);

      if (!context.mounted) return;
      Navigator.pop(context);

      if (!context.mounted) return;
      final confirmedResult = await showDialog<OCRDialogResult>(
        context: context,
        builder: (_) => OCRResultDialog(
          result: ocrResult,
          config: viewModel.policyConfig,
        ),
      );

      if (confirmedResult == null || !context.mounted) return;

      setState(() {
        _merchantController.text = confirmedResult.merchantName ?? '';
      });
      viewModel.setTaxRate(confirmedResult.selectedRate);
      viewModel.setTotalAmount(confirmedResult.amount);
      _amountController.text = confirmedResult.amount.toStringAsFixed(2);

      if (_useSmartInference) {
        await viewModel.calculateIndirectTax(
          ConsumptionInput(
            paidAmount: confirmedResult.amount,
            merchantName: confirmedResult.merchantName,
            ocrText: recognizedText.text,
            imagePath: imagePath,
            source: InputSource.ocrScan,
          ),
        );
      }
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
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

  Future<void> _runSmartInference(VATViewModel viewModel) async {
    final amount = double.tryParse(_amountController.text) ?? 0.0;
    if (amount <= 0) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入有效金额')),
      );
      return;
    }

    final description = _descriptionController.text.trim();
    await viewModel.calculateIndirectTax(
      ConsumptionInput(
        paidAmount: amount,
        userDescription: description.isEmpty ? null : description,
        merchantName: _merchantName,
        source: InputSource.manual,
      ),
    );
  }
}

List<VATRate> _fallbackRates() {
  return [
    VATRate(id: 'r13', value: 0.13, description: '标准货物', legalUri: ''),
    VATRate(id: 'r9', value: 0.09, description: '生活物资', legalUri: ''),
    VATRate(id: 'r6', value: 0.06, description: '服务业', legalUri: ''),
  ];
}
