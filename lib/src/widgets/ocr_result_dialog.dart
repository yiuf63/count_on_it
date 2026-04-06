import 'package:flutter/material.dart';
import '../api/policy_model.dart';
import '../api/inference_engine.dart';
import '../api/ocr_parser.dart';

class OCRDialogResult {
  final double amount;
  final String? merchantName;
  final double selectedRate;

  OCRDialogResult({
    required this.amount,
    this.merchantName,
    required this.selectedRate,
  });
}

class OCRResultDialog extends StatefulWidget {
  final OCRResult result;
  final PolicyConfig? config;

  const OCRResultDialog({
    super.key,
    required this.result,
    this.config,
  });

  @override
  State<OCRResultDialog> createState() => _OCRResultDialogState();
}

class _OCRResultDialogState extends State<OCRResultDialog> {
  late TextEditingController _amountController;
  late TextEditingController _merchantController;
  double _selectedRate = 0.13;
  InferenceResult? _inference;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _amountController =
        TextEditingController(text: widget.result.totalAmount.toString());
    _merchantController =
        TextEditingController(text: widget.result.merchantName ?? '');
    _performInference();
  }

  Future<void> _performInference() async {
    final engine = VatInferenceEngine(widget.config);
    final inf = await engine.infer(_merchantController.text);
    if (mounted) {
      setState(() {
        _inference = inf;
        _selectedRate = inf.rate;
        _isLoading = false;
      });
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _merchantController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('核对消费信息'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('我们为您识别了以下信息，如有误差请修正：'),
            const SizedBox(height: 16),
            TextField(
              controller: _merchantController,
              onChanged: (_) => _performInference(),
              decoration: const InputDecoration(
                labelText: '商户名称',
                prefixIcon: Icon(Icons.store),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amountController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                prefixText: '¥ ',
                border: OutlineInputBorder(),
                labelText: '总额',
              ),
            ),
            const SizedBox(height: 20),
            const Text('适用税率：', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (_isLoading)
              const LinearProgressIndicator()
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<double>(
                    initialValue: _selectedRate,
                    items: const [
                      DropdownMenuItem(value: 0.13, child: Text('13% (标准货物)')),
                      DropdownMenuItem(value: 0.09, child: Text('9% (低税率商品)')),
                      DropdownMenuItem(value: 0.06, child: Text('6% (现代服务业)')),
                      DropdownMenuItem(value: 0.01, child: Text('1% (小规模优惠)')),
                      DropdownMenuItem(value: 0.03, child: Text('3% (小规模标准)')),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => _selectedRate = val);
                    },
                    decoration:
                        const InputDecoration(border: OutlineInputBorder()),
                  ),
                  if (_inference != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Row(
                        children: [
                          Icon(
                            _inference!.source == InferenceSource.fallback
                                ? Icons.help_outline
                                : Icons.auto_awesome,
                            size: 14,
                            color: Colors.blue,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '智能推断：${_inference!.description}',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.blue),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('重新扫描'),
        ),
        ElevatedButton(
          onPressed: () {
            final val = double.tryParse(_amountController.text) ?? 0.0;
            Navigator.pop(
              context,
              OCRDialogResult(
                amount: val,
                merchantName: _merchantController.text,
                selectedRate: _selectedRate,
              ),
            );
          },
          child: const Text('确认并保存'),
        ),
      ],
    );
  }
}
