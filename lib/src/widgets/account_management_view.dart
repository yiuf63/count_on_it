import 'package:flutter/material.dart';
import '../api/models.dart';
import '../api/account_service.dart';

class AccountManagementView extends StatefulWidget {
  const AccountManagementView({super.key});

  @override
  State<AccountManagementView> createState() => _AccountManagementViewState();
}

class _AccountManagementViewState extends State<AccountManagementView> {
  List<Account> _accounts = [];

  @override
  void initState() {
    super.initState();
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    _accounts = await AccountService().getAccounts();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('账户管理'),
        centerTitle: true,
      ),
      body: _accounts.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView.builder(
              itemCount: _accounts.length,
              itemBuilder: (context, index) {
                final account = _accounts[index];
                return ListTile(
                  leading: Icon(_accountIcon(account.type)),
                  title: Text(account.name),
                  subtitle: Text(
                    '余额: ¥${account.currentBalance.toStringAsFixed(2)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (account.isDefault)
                        const Chip(
                          label: Text('默认', style: TextStyle(fontSize: 12)),
                          padding: EdgeInsets.zero,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                      IconButton(
                        icon: const Icon(Icons.edit, size: 20),
                        onPressed: () => _editAccount(account),
                      ),
                    ],
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: _addAccount,
        child: const Icon(Icons.add),
      ),
    );
  }

  IconData _accountIcon(AccountType type) {
    switch (type) {
      case AccountType.bank:
        return Icons.account_balance;
      case AccountType.wechat:
        return Icons.chat;
      case AccountType.alipay:
        return Icons.payment;
      case AccountType.cash:
        return Icons.money;
      case AccountType.credit:
        return Icons.credit_card;
    }
  }

  Future<void> _addAccount() async {
    final nameController = TextEditingController();
    AccountType selectedType = AccountType.bank;

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加账户'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: '账户名称'),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<AccountType>(
              initialValue: selectedType,
              items: AccountType.values
                  .map((t) => DropdownMenuItem(
                        value: t,
                        child: Text(t.name),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) selectedType = v;
              },
              decoration: const InputDecoration(labelText: '账户类型'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (nameController.text.trim().isNotEmpty) {
                final account = Account(
                  name: nameController.text.trim(),
                  type: selectedType,
                  initialBalance: 0,
                  currentBalance: 0,
                );
                await AccountService().addAccount(account);
                await _loadAccounts();
                if (context.mounted) Navigator.pop(context);
              }
            },
            child: const Text('添加'),
          ),
        ],
      ),
    );
  }

  Future<void> _editAccount(Account account) async {
    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(account.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('类型: ${account.type.name}'),
            Text('初始余额: ¥${account.initialBalance.toStringAsFixed(2)}'),
            Text('当前余额: ¥${account.currentBalance.toStringAsFixed(2)}'),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () async {
                final controller = TextEditingController(
                  text: account.currentBalance.toStringAsFixed(2),
                );
                final actualBalance = await showDialog<double>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('对账'),
                    content: TextField(
                      controller: controller,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: '实际余额'),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('取消'),
                      ),
                      ElevatedButton(
                        onPressed: () {
                          final val = double.tryParse(controller.text);
                          Navigator.pop(ctx, val);
                        },
                        child: const Text('确认'),
                      ),
                    ],
                  ),
                );

                if (actualBalance != null) {
                  await AccountService().reconcile(
                    accountId: account.id!,
                    actualBalance: actualBalance,
                  );
                  await _loadAccounts();
                }
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.balance),
              label: const Text('对账'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}
