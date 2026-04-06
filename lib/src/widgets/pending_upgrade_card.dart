import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../api/models.dart';

class PendingUpgradeCard extends StatelessWidget {
  final Transaction transaction;
  final VoidCallback? onUpgrade;

  const PendingUpgradeCard({
    super.key,
    required this.transaction,
    this.onUpgrade,
  });

  @override
  Widget build(BuildContext context) {
    final isExpense = transaction.type == TransactionType.expense;
    final color = isExpense
        ? Theme.of(context).colorScheme.error
        : Theme.of(context).colorScheme.primary;
    final prefix = isExpense ? '-' : '+';

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isExpense
                      ? Icons.shopping_bag_outlined
                      : Icons.payments_outlined,
                  color: color,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    transaction.category ?? '未分类',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
                Text(
                  '$prefix¥${transaction.amount.toStringAsFixed(2)}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: color,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.auto_awesome,
                    size: 14, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 4),
                Text(
                  '规则推断，可升级',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontSize: 12,
                  ),
                ),
                const Spacer(),
                if (onUpgrade != null)
                  TextButton(
                    onPressed: onUpgrade,
                    child: const Text('智能分析', style: TextStyle(fontSize: 12)),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 28),
              child: Text(
                DateFormat('MM-dd HH:mm').format(transaction.dateTime),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.outline,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
