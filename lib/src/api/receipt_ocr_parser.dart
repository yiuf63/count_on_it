/// 小票 OCR 文本 → 结构化行项。
///
/// ## 为什么需要单独一层
///
/// [ReceiptTaxEstimator] 要的是「行项 + 票面合计/税额/净额」这样的结构化输入，
/// 而 ML Kit 给的是带坐标的文本块。中间的转换决定了上限：
/// **不拆行就只能整票按单一税率算，混合税率的票（便利店零食 13% + 鲜奶 9%）
/// 会系统性偏差**。
///
/// 本文件只做三件事：
/// 1. 把文本块按 y 坐标聚成行、按 x 坐标判断「品名列 / 金额列」；
/// 2. 从行项里剔除非商品行（优惠、打包费、合计、支付方式、发票信息等）；
/// 3. 抓出票面印刷的合计 / 税额 / 不含税金额，供票面自校验使用。
///
/// 金额一律转成整数分。OCR 出来的 "3.50" 用 `double` 解析会带二进制误差
/// （3.5 可以，但 0.1+0.2 这类累加会漂），所以字符串解析直接拆整数部分和小数部分。
library;

/// 一个 OCR 文本块（对应 ML Kit `TextBlock`/`TextLine` 的极简投影）。
///
/// 之所以不直接依赖 `google_mlkit_text_recognition` 的类型：
/// 那样这层逻辑就只能在真机上跑，无法单测。调用方负责把 ML Kit 的结果
/// 转成这个结构（见 `image_ocr_service.dart` 的 `recognizeBlocks`）。
class OcrTextBlock {
  const OcrTextBlock({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  /// 垂直中心，用于把同一行的块聚到一起。
  double get centerY => (top + bottom) / 2;

  /// 高度，用于估计「同一行」的容差。
  double get height => bottom - top;
}

/// 解析后的一行小票内容。
class ParsedReceiptLine {
  const ParsedReceiptLine({
    required this.name,
    required this.amountCents,
    this.quantity,
  });

  final String name;
  final int amountCents;
  final int? quantity;
}

/// OCR 文本解析结果。
class ParsedReceipt {
  const ParsedReceipt({
    required this.lines,
    this.printedTotalCents,
    this.printedTaxCents,
    this.printedNetCents,
    this.printedVatRate,
    this.merchantName,
    required this.warnings,
  });

  /// 解析出的商品/服务行项。
  final List<ParsedReceiptLine> lines;

  /// 票面「合计/实付/总计」金额。
  final int? printedTotalCents;

  /// 票面印刷的税额。
  final int? printedTaxCents;

  /// 票面印刷的不含税金额。
  final int? printedNetCents;

  /// 票面印刷的增值税率（如 0.13）。
  final double? printedVatRate;

  /// 商户名（通常是小票首行）。
  final String? merchantName;

  /// 解析过程中的问题说明（行项和与合计对不上等）。
  final List<String> warnings;

  bool get isEmpty => lines.isEmpty && printedTotalCents == null;

  /// 行项金额之和。
  int get linesTotalCents =>
      lines.fold<int>(0, (sum, line) => sum + line.amountCents);

  /// 行项之和与票面合计的差额（分）；没有票面合计时为 null。
  int? get reconciliationGapCents {
    final total = printedTotalCents;
    if (total == null) return null;
    return linesTotalCents - total;
  }

  /// 行项之和与票面合计是否对得上（容差 1 分）。
  bool get reconciled {
    final gap = reconciliationGapCents;
    if (gap == null) return true;
    return gap.abs() <= 1;
  }
}

/// 小票 OCR 文本解析器。
///
/// 纯函数、确定性、无依赖，可直接单测（不需要真机 OCR）。
class ReceiptOcrParser {
  const ReceiptOcrParser();

  /// 不产生税额的干扰行关键字。
  ///
  /// 这些行如果当成商品行，会污染行项之和、破坏对账。
  static const List<String> _nonItemKeywords = [
    '合计',
    '小计',
    '总计',
    '实付',
    '应付',
    '应收',
    '找零',
    '支付',
    '付款',
    '微信',
    '支付宝',
    '银行卡',
    '会员',
    '积分',
    '优惠',
    '折扣',
    '减免',
    '打包',
    '配送',
    '运费',
    '服务费',
    '餐位',
    '茶位',
    '押金',
    '发票',
    '税号',
    '电话',
    '地址',
    '单号',
    '流水',
    '收银',
    '操作员',
    '开票',
    '欢迎',
    '谢谢',
    '合计金额',
    '价税合计',
  ];

  /// 可能表示「合计」的行首/行内关键字。
  static const List<String> _totalKeywords = [
    '合计',
    '总计',
    '实付',
    '应付',
    '应收',
    '小计'
  ];

  /// 表示「税额」的关键字。
  /// 注意不要放 '税金'：'不含税金额' 里含 '税金' 子串，会把净额行误判成税额行。
  static const List<String> _taxKeywords = ['税额', '税款', '增值税'];

  /// 表示「不含税金额」的关键字。
  static const List<String> _netKeywords = ['不含税', '净额'];

  /// 解析纯文本（无坐标信息时的退化路径）。
  ///
  /// 没有坐标就只能按行切，品名取金额前的文字。精度低于 [parseBlocks]：
  /// 无法区分多列布局，同一行既有品名又有规格时容易误切。
  ParsedReceipt parseText(String text) {
    final warnings = <String>[];
    final rawLines = text
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final lines = <ParsedReceiptLine>[];
    int? printedTotal;
    int? printedTax;
    int? printedNet;
    double? printedRate;
    String? merchantName;

    for (var i = 0; i < rawLines.length; i++) {
      final raw = rawLines[i];
      final normalized = _normalize(raw);

      // 商户名：首个非金额行
      if (merchantName == null &&
          i < 2 &&
          !_looksLikeAmountLine(normalized) &&
          !_containsAny(normalized, _totalKeywords)) {
        merchantName = raw.length >= 2 ? raw : null;
      }

      final rate = _extractRate(raw);
      if (rate != null) printedRate ??= rate;

      if (_containsAny(normalized, _taxKeywords)) {
        printedTax ??= _extractTrailingAmount(normalized);
        continue;
      }
      if (_containsAny(normalized, _netKeywords) &&
          !normalized.contains('价税合计')) {
        printedNet ??= _extractTrailingAmount(normalized);
        continue;
      }
      if (_containsAny(normalized, _totalKeywords)) {
        printedTotal ??= _extractTrailingAmount(normalized);
        continue;
      }
      if (_containsAny(normalized, _nonItemKeywords)) continue;

      final amount = _extractTrailingAmount(normalized);
      if (amount == null || amount <= 0) continue;

      final name = _stripAmount(raw);
      if (name.isEmpty) continue;
      if (_isPureNumber(name)) continue;

      lines.add(ParsedReceiptLine(
        name: name,
        amountCents: amount,
        quantity: _extractQuantity(raw),
      ));
    }

    // 行项和与票面合计对账：差额两个方向都要提示
    if (printedTotal != null && lines.length > 1) {
      final gap =
          lines.fold<int>(0, (s, l) => s + l.amountCents) - printedTotal;
      if (gap.abs() > 1) {
        warnings.add(gap > 0
            ? '行项之和比票面合计多 ${_yuan(gap)} 元，'
                '可能混入了非商品行或 OCR 误读'
            : '行项之和比票面合计少 ${_yuan(-gap)} 元，'
                '可能有行项未被识别或存在折扣行');
      }
    }

    return ParsedReceipt(
      lines: lines,
      printedTotalCents: printedTotal,
      printedTaxCents: printedTax,
      printedNetCents: printedNet,
      printedVatRate: printedRate,
      merchantName: merchantName,
      warnings: warnings,
    );
  }

  /// 解析带坐标的文本块（推荐路径）。
  ///
  /// 步骤：
  /// 1. 按垂直中心聚类成「行」（容差 = 平均字高的 0.6 倍）；
  /// 2. 每行内按 left 排序，金额块通常在右侧；
  /// 3. 行内若有多个金额，取「最右侧且能解析成金额」的那个作为该行金额，
  ///    其余作为品名的一部分。
  ParsedReceipt parseBlocks(List<OcrTextBlock> blocks) {
    if (blocks.isEmpty) {
      return const ParsedReceipt(lines: [], warnings: ['没有识别到任何文字']);
    }

    final warnings = <String>[];
    final sorted = [...blocks]..sort((a, b) => a.centerY.compareTo(b.centerY));

    final avgHeight =
        sorted.fold<double>(0, (s, b) => s + b.height) / sorted.length;
    final tolerance =
        avgHeight <= 0 ? 12.0 : (avgHeight * 0.6).clamp(6.0, 40.0);

    // 聚行
    final rows = <List<OcrTextBlock>>[];
    var current = <OcrTextBlock>[sorted.first];
    var currentY = sorted.first.centerY;
    for (var i = 1; i < sorted.length; i++) {
      final block = sorted[i];
      if ((block.centerY - currentY).abs() <= tolerance) {
        current.add(block);
        // 用块的中心做滑动平均，避免长行逐渐漂移
        currentY =
            (currentY * (current.length - 1) + block.centerY) / current.length;
      } else {
        rows.add(current);
        current = <OcrTextBlock>[block];
        currentY = block.centerY;
      }
    }
    rows.add(current);

    final lines = <ParsedReceiptLine>[];
    int? printedTotal;
    int? printedTax;
    int? printedNet;
    double? printedRate;
    String? merchantName;

    for (var r = 0; r < rows.length; r++) {
      final row = [...rows[r]]..sort((a, b) => a.left.compareTo(b.left));
      final rowText = row.map((b) => b.text).join(' ');
      final normalized = _normalize(rowText);

      if (merchantName == null &&
          r < 3 &&
          !_looksLikeAmountLine(normalized) &&
          !_containsAny(normalized, _totalKeywords)) {
        merchantName = rowText.trim().length >= 2 ? rowText.trim() : null;
      }

      final rate = _extractRate(rowText);
      if (rate != null) printedRate ??= rate;

      if (_containsAny(normalized, _taxKeywords)) {
        printedTax ??= _extractTrailingAmount(normalized);
        continue;
      }
      if (_containsAny(normalized, _netKeywords) &&
          !normalized.contains('价税合计')) {
        printedNet ??= _extractTrailingAmount(normalized);
        continue;
      }
      if (_containsAny(normalized, _totalKeywords)) {
        printedTotal ??= _extractTrailingAmount(normalized);
        continue;
      }
      if (_containsAny(normalized, _nonItemKeywords)) continue;

      // 找到该行最右侧的金额块
      int? amount;
      var amountBlockIndex = -1;
      for (var i = row.length - 1; i >= 0; i--) {
        final parsed = _parseAmountStrict(row[i].text);
        if (parsed != null && parsed > 0) {
          amount = parsed;
          amountBlockIndex = i;
          break;
        }
      }
      if (amount == null) continue;

      final nameParts = <String>[
        for (var i = 0; i < row.length; i++)
          if (i != amountBlockIndex) row[i].text,
      ];
      final name = nameParts.join(' ').trim();
      if (name.isEmpty || _isPureNumber(name)) continue;

      lines.add(ParsedReceiptLine(
        name: name,
        amountCents: amount,
        quantity: _extractQuantity(rowText),
      ));
    }

    if (lines.isEmpty && printedTotal == null) {
      warnings.add('未能从票面拆出商品行或合计金额');
    }
    if (printedTotal != null && lines.length > 1) {
      final gap =
          lines.fold<int>(0, (s, l) => s + l.amountCents) - printedTotal;
      if (gap.abs() > 1) {
        warnings.add(gap > 0
            ? '行项之和比票面合计多 ${_yuan(gap)} 元，'
                '可能混入了非商品行或 OCR 误读'
            : '行项之和比票面合计少 ${_yuan(-gap)} 元，'
                '可能有行项未被识别或存在折扣行');
      }
    }
    if (printedNet != null && printedTax != null && printedTotal != null) {
      if ((printedNet + printedTax - printedTotal).abs() > 1) {
        warnings.add('票面 不含税 + 税额 ≠ 合计，OCR 可能读错');
      }
    }

    return ParsedReceipt(
      lines: lines,
      printedTotalCents: printedTotal,
      printedTaxCents: printedTax,
      printedNetCents: printedNet,
      printedVatRate: printedRate,
      merchantName: merchantName,
      warnings: warnings,
    );
  }

  // -------------------------------------------------------------------------
  // 文本工具
  // -------------------------------------------------------------------------

  static String _normalize(String text) =>
      text.replaceAll(RegExp(r'\s+'), '').toLowerCase();

  static bool _containsAny(String normalized, List<String> keywords) =>
      keywords.any(normalized.contains);

  /// 整行看起来像「只有金额」，不是品名。
  static bool _looksLikeAmountLine(String normalized) =>
      _parseAmountStrict(normalized) != null;

  static bool _isPureNumber(String text) =>
      RegExp(r'^[0-9xX×*.\-%\s]+$').hasMatch(text);

  /// 严格解析：整串必须就是一个金额（可带 ¥ / 元）。
  ///
  /// 返回整数分。不用 double 解析小数，避免二进制误差。
  static int? _parseAmountStrict(String text) {
    var s = text.trim();
    s = s.replaceAll(RegExp(r'[¥￥]'), '').trim();
    s = s.replaceAll(RegExp(r'元$'), '').trim();
    s = s.replaceAll(',', '');
    if (s.isEmpty) return null;
    if (!RegExp(r'^-?\d+(\.\d{1,2})?$').hasMatch(s)) return null;
    return _yuanTextToCents(s);
  }

  /// 从可能含其它文字的字符串里抓行尾金额。
  static int? _extractTrailingAmount(String normalized) {
    final match = RegExp(
            r'(-?\d{1,3}(?:,\d{3})*(?:\.\d{1,2})?|-?\d+(?:\.\d{1,2})?)\s*元?$')
        .firstMatch(normalized);
    if (match == null) return null;
    final raw = match.group(1)!.replaceAll(',', '');
    return _yuanTextToCents(raw);
  }

  /// 去掉行尾金额，留下品名。
  static String _stripAmount(String raw) {
    var s = raw.trim();
    s = s.replaceAll(
        RegExp(r'[¥￥]?\s*-?\d{1,3}(?:,\d{3})*(?:\.\d{1,2})?\s*元?$'), '');
    s = s.replaceAll(RegExp(r'\s*[xX×*]\s*\d+$'), '');
    return s.trim();
  }

  /// 抓数量（`x2`、`×2`、`2 件`）。
  ///
  /// 必须在**原始文本**上匹配并带右边界：空格被去掉后
  /// `可乐 x2` 与金额 `7.00` 会拼成 `可乐x27.00`，把数量误读成 27。
  static int? _extractQuantity(String raw) {
    final match = RegExp(r'[x×*]\s*(\d{1,3})(?![\d.])').firstMatch(raw);
    if (match != null) return int.tryParse(match.group(1)!);
    return null;
  }

  /// 抓税率（`13%`、`税率:13%`），返回 0~1。
  static double? _extractRate(String raw) {
    final match = RegExp(r'(\d{1,2}(?:\.\d{1,2})?)\s*%').firstMatch(raw);
    if (match == null) return null;
    final percent = double.tryParse(match.group(1)!);
    if (percent == null || percent <= 0 || percent > 100) return null;
    return percent / 100;
  }

  /// 元文本 → 整数分（字符串解析，不经过 double）。
  static int? _yuanTextToCents(String raw) {
    final text = raw.replaceAll(',', '').trim();
    if (text.isEmpty) return null;
    final negative = text.startsWith('-');
    final body = negative ? text.substring(1) : text;
    final parts = body.split('.');
    if (parts.length > 2) return null;
    final yuan = int.tryParse(parts[0]);
    if (yuan == null) return null;
    var cents = 0;
    if (parts.length == 2) {
      final frac = parts[1];
      if (frac.length > 2) return null;
      final padded = frac.padRight(2, '0');
      final parsed = int.tryParse(padded);
      if (parsed == null) return null;
      cents = parsed;
    }
    final total = yuan * 100 + cents;
    return negative ? -total : total;
  }

  static String _yuan(int cents) {
    final sign = cents < 0 ? '-' : '';
    final abs = cents.abs();
    return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }
}
