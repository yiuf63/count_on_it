class OCRParser {
  /// 从 OCR 识别出的文本中提取可能的消费总额。
  double parseTotalAmount(String text) {
    // 常见的金额前缀关键词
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

    final lines = text.split('\n');
    double? foundAmount;

    for (var line in lines) {
      final upperLine = line.toUpperCase().replaceAll(' ', '');
      
      for (var keyword in keywords) {
        if (upperLine.contains(keyword)) {
          // 提取该行中的数字（支持小数点，排除非数字字符如 ￥, $)
          final regExp = RegExp(r'(\d+\.\d{2})|(\d+\.\d{1})|(\d+)');
          final matches = regExp.allMatches(upperLine);
          
          if (matches.isNotEmpty) {
            // 通常紧跟在关键词后的第一个数字最可能是总额
            final amountStr = matches.first.group(0);
            if (amountStr != null) {
              final val = double.tryParse(amountStr);
              if (val != null) {
                // 如果找到多个匹配，通常较大的那个更有可能是总额（排除数量等小数值）
                if (foundAmount == null || val > foundAmount) {
                  foundAmount = val;
                }
              }
            }
          }
        }
      }
    }

    return foundAmount ?? 0.0;
  }
}