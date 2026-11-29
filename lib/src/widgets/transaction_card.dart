import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../api/models.dart';
import '../api/database_service.dart';

class TransactionCard extends StatelessWidget {
  final Transaction transaction;
  final TaxRecord? taxRecord;
  final VoidCallback? onTap;

  const TransactionCard({
    super.key,
    required this.transaction,
    this.taxRecord,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isExpense = transaction.type == TransactionType.expense;
    final isIncome = transaction.type == TransactionType.income;
    final color = isExpense
        ? Theme.of(context).colorScheme.error
        : isIncome
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.secondary;
    final prefix = isExpense
        ? '-'
        : isIncome
            ? '+'
            : '↔';
    final icon = isExpense
        ? Icons.shopping_bag_outlined
        : isIncome
            ? Icons.payments_outlined
            : Icons.swap_horiz;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: color, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      transaction.category ?? '未分类',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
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
              if (transaction.merchantName != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 28),
                  child: Text(
                    transaction.merchantName!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.outline,
                      fontSize: 13,
                    ),
                  ),
                ),
              if (taxRecord != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 28),
                  child: Text(
                    '税额 ¥${taxRecord!.indirectTaxTotal.toStringAsFixed(2)} (${(taxRecord!.rate * 100).toInt()}%)',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.outline,
                      fontSize: 12,
                    ),
                  ),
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
      ),
    );
  }
}
