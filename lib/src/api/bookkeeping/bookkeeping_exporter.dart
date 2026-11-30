/// 记账数据导出：CSV 与 JSON。
///
/// 记账软件的用户迟早会想「把我的数据导出来」，这是基本能力而非附加功能：
/// - 换设备、换软件时数据能带走；
/// - 报税、报销、对账时需要给会计或系统一份结构化文件；
/// - 信任层面：能导出意味着数据不是被绑架的。
///
/// 导出只包含用户自己录入的记账数据，**不含任何身份/银行信息**，
/// 金额以「元」为单位的两位小数字符串输出（人类可读），
/// 同时提供分字段的 JSON 供程序处理。
library;

import 'dart:convert';

import 'category.dart';
import 'ledger_account.dart';
import 'ledger_entry.dart';
import 'money.dart';

/// 导出格式。
enum ExportFormat {
  csv('CSV', '表格文件，可用 Excel / Numbers 打开'),
  json('JSON', '结构化数据，便于程序处理或迁移');

  const ExportFormat(this.label, this.description);
  final String label;
  final String description;
}

/// 记账数据导出器。
class BookkeepingExporter {
  const BookkeepingExporter._();

  /// 导出记账条目为 CSV。
  ///
  /// 列：日期、类型、分类、金额（元）、账户、商户、备注、标签、报销状态。
  /// 分类输出用 `pathLabel`（如「餐饮 / 外卖」），便于人读。
  static String entriesToCsv(
    List<LedgerEntry> entries, {
    List<LedgerAccount> accounts = const [],
  }) {
    final accountNames = <int, String>{
      for (final a in accounts)
        if (a.id != null) a.id!: a.name,
    };

    final buffer = StringBuffer();
    buffer.writeln('日期,类型,分类,金额(元),账户,商户,备注,标签,报销状态');

    final sorted = [...entries]
      ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));

    for (final entry in sorted) {
      final categoryText = entry.isSplit
          ? entry.splits
              .map((s) =>
                  '${_categoryName(s.categoryId)}:${Money(s.amountCents)}')
              .join(' | ')
          : _categoryName(entry.categoryId);

      buffer.writeln([
        _formatDate(entry.occurredAt),
        entry.type.label,
        _csvEscape(categoryText),
        Money(entry.amountCents).toString(),
        _csvEscape(accountNames[entry.accountId] ?? ''),
        _csvEscape(entry.merchant ?? ''),
        _csvEscape(entry.note ?? ''),
        _csvEscape(entry.tags.join(';')),
        entry.reimbursement.label,
      ].join(','));
    }

    return buffer.toString();
  }

  /// 导出为 JSON（结构化，含账户信息）。
  static String toJson(
    List<LedgerEntry> entries, {
    List<LedgerAccount> accounts = const [],
  }) {
    final payload = <String, dynamic>{
      'format': 'count_on_it.bookkeeping.v1',
      'exported_at': DateTime.now().toIso8601String(),
      'accounts': [
        for (final a in accounts)
          {
            'name': a.name,
            'type': a.type.name,
            'kind': a.kind.name,
            'balance_cents': a.currentBalanceCents,
          },
      ],
      'entries': [
        for (final e in entries)
          {
            'date': e.occurredAt.toIso8601String(),
            'type': e.type.name,
            'amount_cents': e.amountCents,
            'category_id': e.categoryId,
            if (e.isSplit)
              'splits': [
                for (final s in e.splits)
                  {
                    'category_id': s.categoryId,
                    'amount_cents': s.amountCents,
                  },
              ],
            'merchant': e.merchant,
            'note': e.note,
            'tags': e.tags,
            'reimbursement': e.reimbursement.name,
          },
      ],
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static String _categoryName(String? id) {
    if (id == null) return '';
    return CategoryCatalog.pathLabel(id);
  }

  static String _formatDate(DateTime dt) =>
      '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';

  /// CSV 转义：含逗号/引号/换行的字段用双引号包裹。
  static String _csvEscape(String raw) {
    if (raw.contains(',') || raw.contains('"') || raw.contains('\n')) {
      return '"${raw.replaceAll('"', '""')}"';
    }
    return raw;
  }
}
