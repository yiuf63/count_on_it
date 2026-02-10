import 'package:flutter/material.dart';

class OCRResultDialog extends StatefulWidget {
  final double initialAmount;

  const OCRResultDialog({super.key, required this.initialAmount});

  @override
  State<OCRResultDialog> createState() => _OCRResultDialogState();
}

class _OCRResultDialogState extends State<OCRResultDialog> {
  late TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialAmount.toString());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('核对金额'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('识别出的消费总额如下，如有误差请手动修正：'),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              prefixText: '¥ ',
              border: OutlineInputBorder(),
              labelText: '金额',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('重新扫描'),
        ),
        ElevatedButton(
          onPressed: () {
            final val = double.tryParse(_controller.text) ?? 0.0;
            Navigator.pop(context, val);
          },
          child: const Text('确认'),
        ),
      ],
    );
  }
}
