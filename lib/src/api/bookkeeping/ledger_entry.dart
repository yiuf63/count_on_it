/// 记账条目：带分类、标签、分账与附件的一笔经济行为。
///
/// ## 与现有 `Transaction` 的关系
///
/// `Transaction` 是旧记账流的模型（`double amount`、`String? category`、
/// 只能 expense/income/transfer 三种）。保留不动以兼容现有测试与旧 UI，
/// 新功能一律用 [LedgerEntry]：
///
/// - 金额是 [Money]（整数分）
/// - 分类是 [CategoryCatalog] 的稳定 id
/// - 支持**分账**（一笔支出拆到多个分类，如超市小票：食品 + 日用品）
/// - 支持**标签**（跨分类的横切维度，如「出差」「装修」）
/// - 支持**报销状态**（很多人的大额支出最终会报销，不是自掏腰包）
/// - 支持**关联发票/小票**（把税负与账目串起来）
library;

import 'money.dart';

/// 记账条目类型。
enum EntryType {
  expense('支出'),
  income('收入'),
  transfer('转账'),
  adjustment('调整');

  const EntryType(this.label);
  final String label;
}

/// 报销状态。
///
/// 现代职场里大量「支出」最终会报销，把它当纯消费会让统计失真：
/// 报销款到账前是你的垫付，到账后净支出为 0。
enum ReimbursementStatus {
  notApplicable('不涉及'),
  pending('待报销'),
  submitted('已提交'),
  reimbursed('已报销'),
  rejected('报销被拒');

  const ReimbursementStatus(this.label);
  final String label;

  /// 是否应从净支出中剔除（已报销的部分不算自付）。
  bool get isRecovered => this == reimbursed;
}

/// 分账明细：一笔支出拆到某个分类的金额。
class EntrySplit {
  const EntrySplit({
    required this.categoryId,
    required this.amountCents,
    this.note,
  });

  final String categoryId;
  final int amountCents;
  final String? note;

  Money get amount => Money(amountCents);

  Map<String, dynamic> toJson() => <String, dynamic>{
        'category_id': categoryId,
        'amount_cents': amountCents,
        if (note != null) 'note': note,
      };

  factory EntrySplit.fromJson(Map<String, dynamic> json) => EntrySplit(
        categoryId: json['category_id'] as String,
        amountCents: (json['amount_cents'] as num).toInt(),
        note: json['note'] as String?,
      );
}

/// 一笔记账条目。
class LedgerEntry {
  const LedgerEntry({
    this.id,
    required this.type,
    required this.amountCents,
    required this.occurredAt,
    this.accountId,
    this.toAccountId,
    this.categoryId,
    this.splits = const [],
    this.merchant,
    this.note,
    this.tags = const [],
    this.reimbursement = ReimbursementStatus.notApplicable,
    this.taxRecordId,
    this.sourceLabel,
    this.createdAt,
    this.updatedAt,
  });

  final int? id;
  final EntryType type;

  /// 金额（正数）。方向由 [type] 决定。
  final int amountCents;

  /// 发生时间。
  final DateTime occurredAt;

  /// 主账户（支出=来源账户，收入=入账账户，转账=转出账户）。
  final int? accountId;

  /// 转账的对方账户。
  final int? toAccountId;

  /// 主分类 id。有 [splits] 时可为 null（分类在分账里）。
  final String? categoryId;

  /// 分账明细。非空时各 split 金额之和必须等于 [amountCents]。
  final List<EntrySplit> splits;

  final String? merchant;
  final String? note;

  /// 标签（自由文本，跨分类的横切维度）。
  final List<String> tags;

  final ReimbursementStatus reimbursement;

  /// 关联的发票/小票记录 id（税负链路）。
  final int? taxRecordId;

  /// 来源描述（"手动录入"、"OCR"、"账单导入"等），用于追溯。
  final String? sourceLabel;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  Money get amount => Money(amountCents);

  /// 实际自付金额：已报销的支出按 0 计。
  Money get selfPaidAmount =>
      type == EntryType.expense && reimbursement.isRecovered
          ? Money.zero
          : amount;

  /// 是否为分账条目。
  bool get isSplit => splits.isNotEmpty;

  /// 分账金额之和。
  Money get splitsTotal => splits.map((s) => s.amount).sum;

  /// 分账是否平衡（容差 0 分；分账必须精确）。
  bool get splitsBalanced => !isSplit || splitsTotal.cents == amountCents;

  /// 这笔条目涉及的分类 id 列表（含分账）。
  List<String> get categoryIds => isSplit
      ? splits.map((s) => s.categoryId).toList()
      : [if (categoryId != null) categoryId!];

  /// 净现金流影响：支出为负、收入为正、转账为 0（账户间移动）。
  Money get cashFlow => switch (type) {
        EntryType.expense => -selfPaidAmount,
        EntryType.income => amount,
        EntryType.transfer => Money.zero,
        EntryType.adjustment => amount,
      };

  LedgerEntry copyWith({
    int? id,
    EntryType? type,
    int? amountCents,
    DateTime? occurredAt,
    int? accountId,
    int? toAccountId,
    String? categoryId,
    List<EntrySplit>? splits,
    String? merchant,
    String? note,
    List<String>? tags,
    ReimbursementStatus? reimbursement,
    int? taxRecordId,
    String? sourceLabel,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return LedgerEntry(
      id: id ?? this.id,
      type: type ?? this.type,
      amountCents: amountCents ?? this.amountCents,
      occurredAt: occurredAt ?? this.occurredAt,
      accountId: accountId ?? this.accountId,
      toAccountId: toAccountId ?? this.toAccountId,
      categoryId: categoryId ?? this.categoryId,
      splits: splits ?? this.splits,
      merchant: merchant ?? this.merchant,
      note: note ?? this.note,
      tags: tags ?? this.tags,
      reimbursement: reimbursement ?? this.reimbursement,
      taxRecordId: taxRecordId ?? this.taxRecordId,
      sourceLabel: sourceLabel ?? this.sourceLabel,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// 校验：分账必须平衡、金额必须为正。
  ///
  /// 返回问题列表，空表示通过。用列表而非抛异常，便于 UI 就地提示。
  List<String> validate() {
    final problems = <String>[];
    if (amountCents <= 0) problems.add('金额必须大于 0');
    if (isSplit) {
      if (!splitsBalanced) {
        problems.add('分账合计 $splitsTotal 与原金额 $amount 不一致');
      }
      if (splits.any((s) => s.amountCents <= 0)) {
        problems.add('分账明细金额必须大于 0');
      }
      if (splits.any((s) => s.categoryId.trim().isEmpty)) {
        problems.add('分账明细的分类不能为空');
      }
    } else if (type != EntryType.transfer &&
        (categoryId == null || categoryId!.trim().isEmpty)) {
      // 转账是账户间移动，不产生收支，因此不需要分类
      problems.add('未指定分类');
    }
    if (type == EntryType.transfer) {
      if (toAccountId == null) problems.add('转账必须指定对方账户');
      if (toAccountId == accountId) problems.add('转出与转入账户不能相同');
      if (accountId == null) problems.add('转账必须指定转出账户');
    }
    return problems;
  }
}
