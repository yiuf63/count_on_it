import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/models.dart';

void main() {
  group('RecordSource', () {
    test('has all expected values', () {
      expect(RecordSource.values.length, 5);
      expect(RecordSource.manual.name, 'manual');
      expect(RecordSource.conversation.name, 'conversation');
      expect(RecordSource.voice.name, 'voice');
    });
  });

  group('RecordStatus', () {
    test('has all expected values', () {
      expect(RecordStatus.values.length, 6);
      expect(RecordStatus.pendingUpgrade.name, 'pendingUpgrade');
    });
  });

  group('AccountType', () {
    test('has all expected values', () {
      expect(AccountType.values.length, 5);
      expect(AccountType.bank.name, 'bank');
      expect(AccountType.wechat.name, 'wechat');
      expect(AccountType.alipay.name, 'alipay');
      expect(AccountType.cash.name, 'cash');
      expect(AccountType.credit.name, 'credit');
    });
  });

  group('TransactionType', () {
    test('has all expected values', () {
      expect(TransactionType.values.length, 3);
      expect(TransactionType.expense.name, 'expense');
      expect(TransactionType.income.name, 'income');
      expect(TransactionType.transfer.name, 'transfer');
    });
  });

  group('Account', () {
    test('creates with defaults', () {
      final account = Account(
        name: '招商银行',
        type: AccountType.bank,
        initialBalance: 10000,
        currentBalance: 10000,
      );
      expect(account.currentBalance, 10000);
      expect(account.isDefault, false);
      expect(account.icon, isNull);
    });

    test('serializes and deserializes', () {
      final original = Account(
        id: 1,
        name: '微信',
        type: AccountType.wechat,
        initialBalance: 500,
        currentBalance: 350,
        isDefault: true,
      );
      final json = original.toMap();
      final restored = Account.fromMap(json);
      expect(restored.id, 1);
      expect(restored.name, '微信');
      expect(restored.type, AccountType.wechat);
      expect(restored.initialBalance, 500);
      expect(restored.currentBalance, 350);
      expect(restored.isDefault, true);
    });
  });

  group('Transaction', () {
    test('creates expense transaction', () {
      final tx = Transaction(
        amount: 300,
        type: TransactionType.expense,
        fromAccountId: 1,
        category: '餐饮',
        merchantName: '海底捞',
        source: RecordSource.conversation,
        status: RecordStatus.confirmed,
      );
      expect(tx.amount, 300);
      expect(tx.type, TransactionType.expense);
      expect(tx.fromAccountId, 1);
      expect(tx.toAccountId, isNull);
      expect(tx.category, '餐饮');
    });

    test('creates transfer transaction', () {
      final tx = Transaction(
        amount: 2000,
        type: TransactionType.transfer,
        fromAccountId: 1,
        toAccountId: 2,
        category: '转账',
        source: RecordSource.conversation,
        status: RecordStatus.confirmed,
      );
      expect(tx.fromAccountId, 1);
      expect(tx.toAccountId, 2);
    });

    test('serializes and deserializes', () {
      final original = Transaction(
        id: 1,
        amount: 100,
        type: TransactionType.expense,
        fromAccountId: 1,
        category: '购物',
        note: '买了些东西',
        source: RecordSource.voice,
        status: RecordStatus.estimated,
        taxRecordId: 5,
      );
      final json = original.toMap();
      final restored = Transaction.fromMap(json);
      expect(restored.amount, 100);
      expect(restored.type, TransactionType.expense);
      expect(restored.category, '购物');
      expect(restored.note, '买了些东西');
      expect(restored.source, RecordSource.voice);
      expect(restored.status, RecordStatus.estimated);
      expect(restored.taxRecordId, 5);
    });
  });

  group('LLMResponse', () {
    test('parses from JSON', () {
      final json = {
        'transaction_type': 'expense',
        'amount': 300.0,
        'category': '餐饮',
        'merchant_name': '海底捞',
        'needs_clarification': false,
        'questions': [],
        'options': [],
        'confidence': 0.9,
      };
      final response = LLMResponse.fromJson(json);
      expect(response.transactionType, TransactionType.expense);
      expect(response.amount, 300.0);
      expect(response.category, '餐饮');
      expect(response.needsClarification, false);
      expect(response.confidence, 0.9);
    });

    test('parses clarification request', () {
      final json = {
        'transaction_type': 'income',
        'amount': 20000.0,
        'needs_clarification': true,
        'questions': ['这是税前还是税后金额？'],
        'options': [
          ['税前', '税后']
        ],
        'confidence': 0.5,
      };
      final response = LLMResponse.fromJson(json);
      expect(response.needsClarification, true);
      expect(response.questions.length, 1);
      expect(response.options.length, 1);
      expect(response.options[0], ['税前', '税后']);
    });
  });
}
