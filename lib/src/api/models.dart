enum RecordSource { manual, conversation, image, invoicePdf, voice }

enum RecordStatus {
  processing,
  confirmed,
  estimated,
  needsClarification,
  failed,
  pendingUpgrade,
}

enum AccountType { bank, wechat, alipay, cash, credit }

enum TransactionType { expense, income, transfer }

class Account {
  final int? id;
  final String name;
  final AccountType type;
  double initialBalance;
  double currentBalance;
  final String? icon;
  final bool isDefault;

  Account({
    this.id,
    required this.name,
    required this.type,
    this.initialBalance = 0,
    this.currentBalance = 0,
    this.icon,
    this.isDefault = false,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'type': type.name,
        'initial_balance': initialBalance,
        'current_balance': currentBalance,
        'icon': icon,
        'is_default': isDefault ? 1 : 0,
      };

  factory Account.fromMap(Map<String, dynamic> map) => Account(
        id: map['id'] as int?,
        name: map['name'] as String,
        type: AccountType.values.firstWhere(
          (e) => e.name == map['type'],
          orElse: () => AccountType.bank,
        ),
        initialBalance: (map['initial_balance'] as num?)?.toDouble() ?? 0,
        currentBalance: (map['current_balance'] as num?)?.toDouble() ?? 0,
        icon: map['icon'] as String?,
        isDefault: (map['is_default'] as int?) == 1,
      );
}

class Transaction {
  final int? id;
  final double amount;
  final TransactionType type;
  final int? fromAccountId;
  final int? toAccountId;
  final DateTime dateTime;
  final String? category;
  final String? note;
  final String? merchantName;
  final RecordSource source;
  final RecordStatus status;
  final int? taxRecordId;

  Transaction({
    this.id,
    required this.amount,
    required this.type,
    this.fromAccountId,
    this.toAccountId,
    DateTime? dateTime,
    this.category,
    this.note,
    this.merchantName,
    this.source = RecordSource.manual,
    this.status = RecordStatus.confirmed,
    this.taxRecordId,
  }) : dateTime = dateTime ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'id': id,
        'amount': amount,
        'type': type.name,
        'from_account_id': fromAccountId,
        'to_account_id': toAccountId,
        'date_time': dateTime.toIso8601String(),
        'category': category,
        'note': note,
        'merchant_name': merchantName,
        'source': source.name,
        'status': status.name,
        'tax_record_id': taxRecordId,
      };

  factory Transaction.fromMap(Map<String, dynamic> map) => Transaction(
        id: map['id'] as int?,
        amount: (map['amount'] as num).toDouble(),
        type: TransactionType.values.firstWhere(
          (e) => e.name == map['type'],
          orElse: () => TransactionType.expense,
        ),
        fromAccountId: map['from_account_id'] as int?,
        toAccountId: map['to_account_id'] as int?,
        dateTime: DateTime.parse(map['date_time'] as String),
        category: map['category'] as String?,
        note: map['note'] as String?,
        merchantName: map['merchant_name'] as String?,
        source: RecordSource.values.firstWhere(
          (e) => e.name == map['source'],
          orElse: () => RecordSource.manual,
        ),
        status: RecordStatus.values.firstWhere(
          (e) => e.name == map['status'],
          orElse: () => RecordStatus.confirmed,
        ),
        taxRecordId: map['tax_record_id'] as int?,
      );
}

class LLMResponse {
  final TransactionType? transactionType;
  final double? amount;
  final int? fromAccountId;
  final int? toAccountId;
  final String? category;
  final String? merchantName;
  final double? taxRate;
  final String? taxReasoning;
  final bool needsClarification;
  final List<String> questions;
  final List<List<String>> options;
  final double confidence;

  LLMResponse({
    this.transactionType,
    this.amount,
    this.fromAccountId,
    this.toAccountId,
    this.category,
    this.merchantName,
    this.taxRate,
    this.taxReasoning,
    this.needsClarification = false,
    this.questions = const [],
    this.options = const [],
    this.confidence = 0,
  });

  factory LLMResponse.fromJson(Map<String, dynamic> json) => LLMResponse(
        transactionType: json['transaction_type'] != null
            ? TransactionType.values.firstWhere(
                (e) => e.name == json['transaction_type'],
                orElse: () => TransactionType.expense,
              )
            : null,
        amount: (json['amount'] as num?)?.toDouble(),
        fromAccountId: json['from_account_id'] as int?,
        toAccountId: json['to_account_id'] as int?,
        category: json['category'] as String?,
        merchantName: json['merchant_name'] as String?,
        taxRate: (json['tax_rate'] as num?)?.toDouble(),
        taxReasoning: json['tax_reasoning'] as String?,
        needsClarification: json['needs_clarification'] as bool? ?? false,
        questions: (json['questions'] as List?)?.cast<String>() ?? [],
        options: (json['options'] as List?)
                ?.map((o) => (o as List).cast<String>())
                .toList() ??
            [],
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      );
}
