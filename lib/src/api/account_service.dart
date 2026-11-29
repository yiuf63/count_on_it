import 'models.dart';
import 'database_service.dart';
import 'tax_ledger.dart';

class AccountService {
  final DatabaseService _db = DatabaseService();

  Future<List<Account>> getAccounts() async {
    var accounts = await _db.getAllAccounts();
    if (accounts.isEmpty) {
      final defaultAccount = Account(
        name: '默认账户',
        type: AccountType.cash,
        initialBalance: 0,
        currentBalance: 0,
        isDefault: true,
      );
      await _db.insertAccount(defaultAccount);
      accounts = await _db.getAllAccounts();
    }
    return accounts;
  }

  Future<Account?> getAccount(int id) async {
    final accounts = await _db.getAllAccounts();
    try {
      return accounts.firstWhere((a) => a.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<void> addAccount(Account account) async {
    await _db.insertAccount(account);
  }

  Future<void> updateAccount(Account account) async {
    await _db.updateAccount(account);
  }

  Future<void> deleteAccount(int id) async {
    await _db.deleteAccount(id);
  }

  Future<void> recordTransaction(Transaction tx) async {
    await _db.insertTransaction(tx);

    if (tx.type == TransactionType.expense && tx.fromAccountId != null) {
      final account = await getAccount(tx.fromAccountId!);
      if (account != null) {
        account.currentBalance -= tx.amount;
        await _db.updateAccount(account);
      }
    } else if (tx.type == TransactionType.income && tx.toAccountId != null) {
      final account = await getAccount(tx.toAccountId!);
      if (account != null) {
        account.currentBalance += tx.amount;
        await _db.updateAccount(account);
      }
    } else if (tx.type == TransactionType.transfer) {
      if (tx.fromAccountId != null) {
        final from = await getAccount(tx.fromAccountId!);
        if (from != null) {
          from.currentBalance -= tx.amount;
          await _db.updateAccount(from);
        }
      }
      if (tx.toAccountId != null) {
        final to = await getAccount(tx.toAccountId!);
        if (to != null) {
          to.currentBalance += tx.amount;
          await _db.updateAccount(to);
        }
      }
    }
  }

  Future<Transaction> reconcile({
    required int accountId,
    required double actualBalance,
  }) async {
    final account = await getAccount(accountId);
    if (account == null) throw Exception('账户不存在');

    final difference = actualBalance - account.currentBalance;

    final adjustment = Transaction(
      amount: difference.abs(),
      type: difference >= 0 ? TransactionType.income : TransactionType.expense,
      fromAccountId: difference < 0 ? accountId : null,
      toAccountId: difference >= 0 ? accountId : null,
      category: '未分类调整',
      note:
          '对账调整：账面 ${account.currentBalance.toStringAsFixed(2)} → 实际 ${actualBalance.toStringAsFixed(2)}',
      source: RecordSource.manual,
      status: RecordStatus.confirmed,
    );

    await recordTransaction(adjustment);
    return adjustment;
  }

  Future<double> calculateExpenseTaxRate() async {
    final records = await _db.getAllRecords();
    // 税额统一走台账；消费总额仍来自记录本身（台账只统计税额）
    final totalTaxCents =
        TaxLedger.summarize(TaxLedger.fromRecords(records)).invoiceFaceCents;
    final totalExpense =
        records.fold<double>(0, (sum, r) => sum + r.totalAmount);
    if (totalExpense == 0) return 0;
    return (totalTaxCents / 100) / totalExpense;
  }
}
