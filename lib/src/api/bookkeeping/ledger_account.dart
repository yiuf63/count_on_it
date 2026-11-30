/// 现代人经济结构里的账户与负债模型。
///
/// ## 现有 `AccountType` 不够用
///
/// 现在是 `bank / wechat / alipay / cash / credit` 五种，且 `credit` 和
/// 借记账户用同一个 `currentBalance` 字段。真实的信用卡不是「余额」而是「欠款」：
///
/// - 信用卡有**额度**、**已用额度**、**账单日**、**还款日**、**最低还款额**；
/// - 分期付款是独立的债务计划（期数、每期本金、手续费），
///   不是一笔一次性支出；
/// - 花呗/白条这类「先买后付」本质是短期负债，不是钱包余额；
/// - 公积金、养老金个人账户是**受限资产**，能看不能随便花。
///
/// 把负债当余额记，净资产就是错的。这里把账户分成资产型与负债型两类，
/// 净资产 = 资产合计 − 负债合计。
library;

import 'money.dart';

/// 账户大类。
enum AccountKind {
  /// 资产型：借记卡、电子钱包、现金、投资账户。
  asset('资产'),

  /// 负债型：信用卡、花呗/白条、消费贷。
  liability('负债'),

  /// 受限资产：公积金、养老金个人账户等，可计入净资产但不能随时动用。
  restricted('受限资产');

  const AccountKind(this.label);
  final String label;
}

/// 账户细分类型。
enum BookkeepingAccountType {
  debitCard('借记卡', AccountKind.asset, icon: 'account_balance'),
  wallet('电子钱包', AccountKind.asset, icon: 'wallet'),
  cash('现金', AccountKind.asset, icon: 'money'),
  investment('投资账户', AccountKind.asset, icon: 'trending_up'),
  housingFund('公积金', AccountKind.restricted, icon: 'home_work'),
  pensionAccount('养老金账户', AccountKind.restricted, icon: 'savings'),
  creditCard('信用卡', AccountKind.liability, icon: 'credit_card'),
  buyNowPayLater('先买后付', AccountKind.liability, icon: 'schedule'),
  consumerLoan('消费贷', AccountKind.liability, icon: 'account_balance_wallet');

  const BookkeepingAccountType(this.label, this.kind, {required this.icon});

  final String label;
  final AccountKind kind;
  final String icon;

  bool get isLiability => kind == AccountKind.liability;
  bool get isRestricted => kind == AccountKind.restricted;

  static BookkeepingAccountType? fromName(String? name) {
    if (name == null) return null;
    for (final t in values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

/// 信用卡/信贷账期信息。
class CreditTerms {
  const CreditTerms({
    required this.creditLimit,
    required this.billingDay,
    required this.dueDay,
    this.minimumPaymentRate = 0.10,
  });

  /// 授信额度。
  final Money creditLimit;

  /// 账单日（每月几号，1~28）。
  final int billingDay;

  /// 还款日（每月几号，1~28）。
  final int dueDay;

  /// 最低还款比例（常见 10%）。
  final double minimumPaymentRate;

  /// 最低还款额（按已用额度估算）。
  ///
  /// 真实账单的算法各家不同（含利息、已分期部分不计入），
  /// 这里只给**估算**，界面必须标注「以账单为准」。
  Money minimumPaymentFor(Money used) {
    if (!used.isPositive) return Money.zero;
    return Money((used.cents * minimumPaymentRate).round());
  }

  /// 距最近还款日的天数（用于提醒）。
  ///
  /// [now] 之前已过还款日则返回 0。
  int daysUntilDue(DateTime now) {
    final thisMonth = DateTime(now.year, now.month, dueDay);
    if (!thisMonth.isBefore(DateTime(now.year, now.month, now.day))) {
      return thisMonth
          .difference(DateTime(now.year, now.month, now.day))
          .inDays;
    }
    final nextMonth = DateTime(now.year, now.month + 1, dueDay);
    return nextMonth.difference(DateTime(now.year, now.month, now.day)).inDays;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'credit_limit_cents': creditLimit.cents,
        'billing_day': billingDay,
        'due_day': dueDay,
        'minimum_payment_rate': minimumPaymentRate,
      };

  factory CreditTerms.fromJson(Map<String, dynamic> json) => CreditTerms(
        creditLimit: Money((json['credit_limit_cents'] as num).toInt()),
        billingDay: (json['billing_day'] as num).toInt(),
        dueDay: (json['due_day'] as num).toInt(),
        minimumPaymentRate:
            (json['minimum_payment_rate'] as num?)?.toDouble() ?? 0.10,
      );
}

/// 记账账户。
class LedgerAccount {
  const LedgerAccount({
    this.id,
    required this.name,
    required this.type,
    this.openingBalanceCents = 0,
    this.currentBalanceCents = 0,
    this.creditTerms,
    this.note,
    this.isArchived = false,
    this.isDefault = false,
    this.createdAt,
  });

  final int? id;
  final String name;
  final BookkeepingAccountType type;

  /// 期初余额（资产为正值，负债为欠款正数）。
  final int openingBalanceCents;

  /// 当前余额/欠款（资产为正值，负债为欠款正数）。
  final int currentBalanceCents;

  /// 信贷条款（仅负债型账户）。
  final CreditTerms? creditTerms;

  final String? note;
  final bool isArchived;
  final bool isDefault;
  final DateTime? createdAt;

  AccountKind get kind => type.kind;

  Money get openingBalance => Money(openingBalanceCents);

  /// 当前余额。负债账户这里表示**欠款金额**。
  Money get balance => Money(currentBalanceCents);

  /// 计入净资产的值：资产为正、负债为负、受限资产为正但单独展示。
  Money get netWorthContribution =>
      kind == AccountKind.liability ? Money(-currentBalanceCents) : balance;

  /// 信用卡可用额度（仅负债型且有条款时有意义）。
  Money? get availableCredit {
    final terms = creditTerms;
    if (terms == null) return null;
    return terms.creditLimit - balance;
  }

  /// 额度使用率 0~1。
  double? get utilization {
    final terms = creditTerms;
    if (terms == null || terms.creditLimit.isZero) return null;
    return balance.cents / terms.creditLimit.cents;
  }

  LedgerAccount copyWith({
    int? id,
    String? name,
    BookkeepingAccountType? type,
    int? openingBalanceCents,
    int? currentBalanceCents,
    CreditTerms? creditTerms,
    String? note,
    bool? isArchived,
    bool? isDefault,
    DateTime? createdAt,
  }) {
    return LedgerAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      openingBalanceCents: openingBalanceCents ?? this.openingBalanceCents,
      currentBalanceCents: currentBalanceCents ?? this.currentBalanceCents,
      creditTerms: creditTerms ?? this.creditTerms,
      note: note ?? this.note,
      isArchived: isArchived ?? this.isArchived,
      isDefault: isDefault ?? this.isDefault,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// 净值快照：资产 − 负债。
class NetWorth {
  const NetWorth({
    required this.assetCents,
    required this.liabilityCents,
    required this.restrictedCents,
    required this.asOf,
  });

  static NetWorth empty(DateTime asOf) => NetWorth(
        assetCents: 0,
        liabilityCents: 0,
        restrictedCents: 0,
        asOf: asOf,
      );

  /// 可动用资产。
  final int assetCents;

  /// 负债（正数表示欠款）。
  final int liabilityCents;

  /// 受限资产（公积金、养老金个人账户等）。
  final int restrictedCents;

  final DateTime asOf;

  Money get assets => Money(assetCents);
  Money get liabilities => Money(liabilityCents);
  Money get restricted => Money(restrictedCents);

  /// 净资产 = 资产 + 受限 − 负债。
  ///
  /// 受限资产计入净资产（它确实是你的钱），但界面必须分开显示，
  /// 否则用户会以为自己有一笔随时能花的钱。
  Money get netWorth => Money(assetCents + restrictedCents - liabilityCents);

  /// 去掉受限资产后的「可动用净资产」。
  Money get liquidNetWorth => Money(assetCents - liabilityCents);

  /// 负债率 = 负债 / 总资产（含受限）。
  double get debtRatio {
    final total = assetCents + restrictedCents;
    if (total <= 0) return 0;
    return liabilityCents / total;
  }

  static NetWorth fromAccounts(List<LedgerAccount> accounts, {DateTime? asOf}) {
    var asset = 0;
    var liability = 0;
    var restricted = 0;
    for (final account in accounts) {
      if (account.isArchived) continue;
      switch (account.kind) {
        case AccountKind.asset:
          asset += account.currentBalanceCents;
        case AccountKind.liability:
          liability += account.currentBalanceCents;
        case AccountKind.restricted:
          restricted += account.currentBalanceCents;
      }
    }
    return NetWorth(
      assetCents: asset,
      liabilityCents: liability,
      restrictedCents: restricted,
      asOf: asOf ?? DateTime.now(),
    );
  }
}
