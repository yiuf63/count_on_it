class OCRResult {
  final double totalAmount;
  final String? merchantName;

  OCRResult({required this.totalAmount, this.merchantName});
}

class OCRParser {
  /// 从 OCR 识别出的文本中提取可能的消费总额和商户名称。
  OCRResult parse(String text) {
    final lines = text.split('\n').where((l) => l.trim().isNotEmpty).toList();
    
    // 假设第一行是非空商户名
    String? merchantName;
    if (lines.isNotEmpty) {
      merchantName = lines.first.trim();
      if (merchantName.length < 2 || RegExp(r'^\d+$').hasMatch(merchantName)) {
        merchantName = null;
      }
    }

    final keywords = [
      '合计',
      '金额',
      '总计',
      '实付',
      '应付',
      'TOTAL',
      'AMOUNT',
      'SUM',
      'PRICE',
    ];

    double? foundAmount;

    for (var line in lines) {
      final upperLine = line.toUpperCase().replaceAll(' ', '');
      
      for (var keyword in keywords) {
        if (upperLine.contains(keyword)) {
          final regExp = RegExp(r'(\d+\.\d{2})|(\d+\.\d{1})|(\d+)');
          final matches = regExp.allMatches(upperLine);
          
          if (matches.isNotEmpty) {
            final amountStr = matches.first.group(0);
            if (amountStr != null) {
              final val = double.tryParse(amountStr);
              if (val != null) {
                if (foundAmount == null || val > foundAmount) {
                  foundAmount = val;
                }
              }
            }
          }
        }
      }
    }

    return OCRResult(
      totalAmount: foundAmount ?? 0.0,
      merchantName: merchantName,
    );
  }

  /// 保持向后兼容
  double parseTotalAmount(String text) => parse(text).totalAmount;
}
