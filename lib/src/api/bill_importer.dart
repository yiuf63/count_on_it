/// 账单 CSV 导入：把支付宝/微信账单导出件解析成支出条目。
///
/// 这是"估算轨"的数据入口：账单金额是真实的，但税额只能按知识库
/// 税率档推断——所以产出永远标注来源与区间，与发票真值严格分离。
class BillImporter {
  /// 从 CSV 文本解析支出条目。兼容支付宝/微信导出格式：
  /// 自动跳过元信息行，定位表头行（含"交易时间"列），逐行解析。
  List<BillEntry> parse(String csvText) {
    final rows = _parseCsvRows(csvText);
    if (rows.isEmpty) return const [];

    final headerIndex = _findHeaderRowIndex(rows);
    if (headerIndex < 0) return const [];

    final mapping = _columnMapping(rows[headerIndex]);
    if (mapping.amount == null || mapping.date == null) return const [];

    final entries = <BillEntry>[];
    for (var i = headerIndex + 1; i < rows.length; i++) {
      final row = rows[i];
      if (row.isEmpty || row.every((c) => c.trim().isEmpty)) continue;

      final entry = _parseRow(row, mapping);
      if (entry != null) entries.add(entry);
    }
    return entries;
  }

  /// CSV 行拆分：支持双引号包裹含逗号的字段
  List<List<String>> _parseCsvRows(String text) {
    final rows = <List<String>>[];
    final lines = text.split(RegExp(r'\r?\n'));

    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      rows.add(_splitCsvLine(line));
    }
    return rows;
  }

  List<String> _splitCsvLine(String line) {
    final fields = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;

    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (inQuotes) {
        if (ch == '"') {
          // 双引号转义
          if (i + 1 < line.length && line[i + 1] == '"') {
            buffer.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buffer.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        fields.add(buffer.toString().trim());
        buffer.clear();
      } else {
        buffer.write(ch);
      }
    }
    fields.add(buffer.toString().trim());
    return fields;
  }

  /// 定位表头行：包含时间类列（"交易时间"/"交易创建时间"/"转账时间"等）
  /// 且至少还有一个金额类列
  int _findHeaderRowIndex(List<List<String>> rows) {
    bool hasDateColumn(List<String> row) {
      return row.any((c) =>
          c.contains('交易时间') ||
          c.contains('交易创建时间') ||
          c.contains('转账时间') ||
          c.contains('交易日期'));
    }

    for (var i = 0; i < rows.length && i < 20; i++) {
      if (!hasDateColumn(rows[i])) continue;
      final mapping = _columnMapping(rows[i]);
      if (mapping.amount != null) return i;
    }
    return -1;
  }

  _ColumnMapping _columnMapping(List<String> header) {
    // 归一化：去掉空白、括号、单位后缀，只留中英数字
    String normalize(String cell) =>
        cell.replaceAll(RegExp(r'[^0-9A-Za-z一-鿿]'), '');

    final mapping = _ColumnMapping();
    int? exactIndex(List<String> cells, String key) {
      for (var i = 0; i < cells.length; i++) {
        if (normalize(cells[i]) == key) return i;
      }
      return null;
    }

    int? containsIndex(List<String> cells, String key) {
      for (var i = 0; i < cells.length; i++) {
        if (normalize(cells[i]).contains(key)) return i;
      }
      return null;
    }

    mapping.date = containsIndex(header, '交易创建时间') ??
        containsIndex(header, '交易时间') ??
        containsIndex(header, '转账时间') ??
        containsIndex(header, '交易日期');
    // 金额优先精确匹配（避免"手续费金额"等干扰），其次包含匹配
    mapping.amount = exactIndex(header, '金额') ??
        exactIndex(header, '金额元') ??
        containsIndex(header, '金额');
    mapping.direction = containsIndex(header, '收支');
    mapping.counterparty = containsIndex(header, '交易对方') ??
        containsIndex(header, '对方账户') ??
        containsIndex(header, '对方');
    mapping.description = containsIndex(header, '商品说明') ??
        containsIndex(header, '商品名称') ??
        containsIndex(header, '交易说明') ??
        containsIndex(header, '商品');
    return mapping;
  }

  BillEntry? _parseRow(List<String> row, _ColumnMapping mapping) {
    String cell(int? idx) =>
        (idx != null && idx < row.length) ? row[idx].trim() : '';

    // 只保留支出（无收/支列时不过滤）
    final direction = cell(mapping.direction);
    if (mapping.direction != null && direction != '支出') return null;

    final amount = _parseAmount(cell(mapping.amount));
    if (amount == null || amount <= 0) return null;

    final date = _parseDate(cell(mapping.date));
    final description = cell(mapping.description);
    final counterparty = cell(mapping.counterparty);

    return BillEntry(
      dateTime: date ?? DateTime.now(),
      amount: amount,
      description: description.isNotEmpty ? description : counterparty,
      counterparty: counterparty.isNotEmpty ? counterparty : null,
    );
  }

  /// 金额解析：容忍 ¥、逗号、引号包裹
  double? _parseAmount(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[¥￥,"\s]'), '');
    return double.tryParse(cleaned);
  }

  DateTime? _parseDate(String raw) {
    if (raw.isEmpty) return null;
    // 常见格式：2026-01-15 12:30:00 / 2026/01/15 / 2026-01-15
    final normalized = raw.replaceAll('/', '-');
    final match = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(normalized);
    if (match == null) return null;
    return DateTime.tryParse(
        '${match.group(1)}-${match.group(2)}-${match.group(3)}');
  }
}

class _ColumnMapping {
  int? date;
  int? amount;
  int? direction;
  int? counterparty;
  int? description;
}

/// 一条账单支出
class BillEntry {
  final DateTime dateTime;
  final double amount;
  final String description;
  final String? counterparty;

  const BillEntry({
    required this.dateTime,
    required this.amount,
    required this.description,
    this.counterparty,
  });
}
