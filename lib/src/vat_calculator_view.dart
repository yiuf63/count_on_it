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

// 新增导入 - 间接税推断系统
import 'package:count_on_it/src/api/indirect_tax_models.dart';
import 'package:count_on_it/src/widgets/indirect_tax_breakdown_card.dart';
import 'package:count_on_it/src/widgets/pending_queue_view.dart';
import 'package:count_on_it/src/widgets/invoice_scanner_view.dart';
import 'package:count_on_it/src/api/invoice_parser.dart';

class VATCalculatorView extends StatefulWidget {
  const VATCalculatorView({super.key});

  @override
  State<VATCalculatorView> createState() => _VATCalculatorViewState();
}

class _VATCalculatorViewState extends State<VATCalculatorView> {
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  String? _currentMerchantName;
  bool _useSmartInference = true; // 是否使用智能推断

  @override
  void dispose() {
    _amountController.dispose();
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
          // 同步输入框文字
          if (viewModel.totalAmount.toString() != _amountController.text &&
              viewModel.totalAmount != 0) {
            _amountController.text = viewModel.totalAmount.toStringAsFixed(2);
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 智能推断开关
                _buildSmartInferenceToggle(context, viewModel),
                const SizedBox(height: 16),

                // 金额输入
                _buildAmountInput(context, viewModel),
                const SizedBox(height: 16),

                // 消费描述（仅智能推断模式）
                if (_useSmartInference) ...[
                  _buildDescriptionInput(context),
                  const SizedBox(height: 16),
                ],

                // 税率选择器（传统模式）
                if (!_useSmartInference) ...[
                  _buildTaxRateSelector(context, viewModel),
                  const SizedBox(height: 32),
                ],

                // 计算结果
                if (viewModel.isCalculating)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else if (_useSmartInference &&
                    viewModel.indirectTaxResult != null) ...[
                  IndirectTaxBreakdownCard(
                    result: viewModel.indirectTaxResult!,
                    merchantName: _currentMerchantName,
                    onSave: () => _saveSmartResult(viewModel),
                  ),
                ] else if (!_useSmartInference && viewModel.result != null) ...[
                  VATResultCard(result: viewModel.result!),
                  const SizedBox(height: 24),
                  _buildSaveButton(context, viewModel),
                ],

                // 待处理队列提示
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

  Widget _buildSaveButton(BuildContext context, VATViewModel viewModel) {
    return OutlinedButton.icon(
      onPressed: () async {
        await viewModel.saveCurrentRecord(merchantName: _currentMerchantName);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('已保存到纳税足迹'), duration: Duration(seconds: 1)),
          );
        }
      },
      icon: const Icon(Icons.bookmark_add_outlined),
      label: Text(_currentMerchantName == null
          ? '保存此计算结果'
          : '保存来自 $_currentMerchantName 的记录'),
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
            Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.qr_code_scanner),
                  onPressed: () => _showInvoiceScanDialog(context, viewModel),
                  tooltip: '扫描发票',
                ),
                IconButton(
                  icon: const Icon(Icons.camera_alt_outlined),
                  onPressed: () => _startOCRFlow(context, viewModel),
                  tooltip: '扫描小票',
                ),
              ],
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
            if (_useSmartInference) {
              // 智能模式下不立即计算，等待用户输入描述
            } else {
              viewModel.setTotalAmount(amount);
            }
          },
        ),
        const Divider(thickness: 2),
      ],
    );
  }

  /// 智能推断开关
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
              },
            ),
          ],
        ),
      ),
    );
  }

  /// 消费描述输入
  Widget _buildDescriptionInput(BuildContext context) {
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
          controller: _descriptionController,
          maxLines: 2,
          maxLength: 100,
          decoration: const InputDecoration(
            hintText: '例：在星巴克买了两杯拿铁咖啡',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }

  /// 待处理队列提示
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

  /// 保存智能推断结果
  Future<void> _saveSmartResult(VATViewModel viewModel) async {
    if (viewModel.indirectTaxResult == null) return;

    await viewModel.saveCurrentRecord(merchantName: _currentMerchantName);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('已保存到纳税足迹'), duration: Duration(seconds: 1)),
      );
    }
  }

  /// 显示发票扫描对话框
  void _showInvoiceScanDialog(
      BuildContext context, VATViewModel viewModel) async {
    // 打开扫描界面
    final invoiceData = await Navigator.push<InvoiceData>(
      context,
      MaterialPageRoute(builder: (_) => const InvoiceScannerView()),
    );

    if (invoiceData == null || !context.mounted) return;

    // 显示处理中提示
    _showLoading(context, '正在计算税额...');

    try {
      // 创建消费输入
      final input = ConsumptionInput(
        paidAmount: invoiceData.totalAmount,
        userDescription: '发票扫描 - ${invoiceData.invoiceCode}',
        merchantName: '发票 ${invoiceData.invoiceNumber}',
        timestamp: DateTime.now(),
        source: InputSource.invoiceQR,
      );

      // 使用发票解析器创建结果
      final parser = InvoiceParser();
      final result = parser.createResultFromInvoice(
        invoice: invoiceData,
        input: input,
      );

      if (!context.mounted) {
        Navigator.pop(context); // Close loading
        return;
      }

      Navigator.pop(context); // Close loading

      // 更新 ViewModel
      viewModel.setTotalAmount(invoiceData.totalAmount);
      viewModel.setIndirectTaxResult(result);
      setState(() {
        _currentMerchantName = '发票 ${invoiceData.invoiceNumber}';
      });

      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '已识别发票：${invoiceData.invoiceCode} - ¥${invoiceData.totalAmount.toStringAsFixed(2)}'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context); // Close loading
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
      final textRecognizer =
          TextRecognizer(script: TextRecognitionScript.chinese);
      final RecognizedText recognizedText =
          await textRecognizer.processImage(inputImage);
      await textRecognizer.close();

      // 3. 解析文本提取金额
      final parser = OCRParser();
      final OCRResult ocrResult = parser.parse(recognizedText.text);

      // 4. 关闭加载提示并弹出核对框
      if (!context.mounted) return;
      Navigator.pop(context); // Close loading

      if (!context.mounted) return;
      final OCRDialogResult? confirmedResult =
          await showDialog<OCRDialogResult>(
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
    final rates = viewModel.policyConfig?.rates ??
        [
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
                          : Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                      border: isSelected
                          ? Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 2)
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
