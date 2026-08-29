import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;
import 'package:count_on_it/src/api/account_service.dart';
import 'package:count_on_it/src/api/models.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseService.useTestDatabase('account_service_test.db');
  });

  group('AccountService', () {
    late AccountService service;

    setUp(() async {
      service = AccountService();
      final db = DatabaseService();
      await db.clearAll();
      final dbConn = await db.database;
      await dbConn.delete('transactions');
      await dbConn.delete('accounts');
    });

    test('creates default account if none exist', () async {
      final accounts = await service.getAccounts();
      expect(accounts, isNotEmpty);
      expect(accounts.first.isDefault, true);
    });

    test('adds new account', () async {
      final account = Account(
        name: '支付宝',
        type: AccountType.alipay,
        initialBalance: 2000,
        currentBalance: 2000,
      );
      await service.addAccount(account);
      final accounts = await service.getAccounts();
      expect(accounts.any((a) => a.name == '支付宝'), true);
    });

    test('records expense and updates balance', () async {
      final accounts = await service.getAccounts();
      final defaultAccount = accounts.first;
      final initialBalance = defaultAccount.currentBalance;

      final tx = Transaction(
        amount: 50,
        type: TransactionType.expense,
        fromAccountId: defaultAccount.id,
        category: '餐饮',
        source: RecordSource.manual,
      );

      await service.recordTransaction(tx);
      final updated = await service.getAccount(defaultAccount.id!);
      expect(updated!.currentBalance, initialBalance - 50);
    });

    test('records income and updates balance', () async {
      final accounts = await service.getAccounts();
      final defaultAccount = accounts.first;
      final initialBalance = defaultAccount.currentBalance;

      final tx = Transaction(
        amount: 1000,
        type: TransactionType.income,
        toAccountId: defaultAccount.id,
        category: '工资',
        source: RecordSource.manual,
      );

      await service.recordTransaction(tx);
      final updated = await service.getAccount(defaultAccount.id!);
      expect(updated!.currentBalance, initialBalance + 1000);
    });
  });
}
