import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'api/database_service.dart';
import 'app_view_model.dart';
import 'widgets/share_card.dart';
import 'widgets/tax_counter_view.dart';

/// 纳税足迹：你的贡献档案。
///
/// 两个来源：
/// - 工资侧：按公开公式计算的年度税负光谱（纯本地）
/// - 发票侧：票面上印着的真实税额（零估算）
class TaxFootprintView extends StatelessWidget {
  const TaxFootprintView({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AppViewModel>();
    final records = vm.taxRecords;
    final breakdown = vm.salaryBreakdown;

    return Scaffold(
      appBar: AppBar(title: const Text('纳税足迹'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildHeadline(context, vm),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.public_outlined),
              title: const Text('全国税收计数器'),
              subtitle: const Text('看看全国今天已收了多少增值税'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const TaxCounterView()),
              ),
            ),
          ),
          const SizedBox(height: 24),
          if (breakdown != null) ...[
            _buildSalarySection(context, vm),
            const SizedBox(height: 12),
            ShareCardLauncher(
              breakdown: breakdown,
              child: ShareCard(breakdown: breakdown),
            ),
            const SizedBox(height: 24),
          ],
          _buildInvoiceSection(context, records, vm.deleteTaxRecord),
          if (vm.billSummary != null) ...[
            const SizedBox(height: 24),
            _buildBillEstimateSection(context, vm.billSummary!),
          ],
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  /// 账单估算区块：与发票真值严格分离，标注"估算"
  Widget _buildBillEstimateSection(BuildContext context, dynamic summary) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.calculate_outlined, size: 18),
              const SizedBox(width: 8),
              Text('账单估算（非真值）', style: Theme.of(context).textTheme.titleSmall),
              const Spacer(),
              Text(
                '覆盖率 ${(summary.coverage * 100).toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSecondaryContainer,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '¥${summary.estimatedTaxLow.toStringAsFixed(0)} ~ '
            '¥${summary.estimatedTaxHigh.toStringAsFixed(0)}',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSecondaryContainer,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '按知识库税率对账单支出的估算区间，未计入上方真值统计。',
            style: TextStyle(
              fontSize: 12,
              height: 1.4,
              color: Theme.of(context)
                  .colorScheme
                  .onSecondaryContainer
                  .withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeadline(BuildContext context, AppViewModel vm) {
    final invoiceTax = vm.taxRecords.fold<double>(0, (s, r) => s + r.vatAmount);
    final salaryBurden = vm.salaryBreakdown?.annualTotalBurden ?? 0;
    final hasSalary = vm.salaryBreakdown != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Theme.of(context).colorScheme.primary,
            Theme.of(context).colorScheme.primary.withValues(alpha: 0.8),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '你已被看见的贡献',
            style: TextStyle(
              color: Theme.of(context)
                  .colorScheme
                  .onPrimary
                  .withValues(alpha: 0.85),
              fontSize: 13,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '¥${(invoiceTax + salaryBurden).toStringAsFixed(0)}',
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontWeight: FontWeight.bold,
                ),
          ),
          const SizedBox(height: 8),
          Text(
            hasSalary
                ? '发票真值 ¥${invoiceTax.toStringAsFixed(0)} + 工资侧年度负担 ¥${salaryBurden.toStringAsFixed(0)}'
                : invoiceTax > 0
                    ? '来自 ${vm.taxRecords.length} 张发票的票面真值'
                    : '去"看见真税"扫一张发票，或在"工资透视"填写工资',
            style: TextStyle(
              color: Theme.of(context)
                  .colorScheme
                  .onPrimary
                  .withValues(alpha: 0.8),
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSalarySection(BuildContext context, AppViewModel vm) {
    final r = vm.salaryBreakdown!;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        leading: const Icon(Icons.work_outline),
        title: const Text('工资侧 · 年度税负光谱'),
        subtitle: Text(
          '个税 ¥${r.annualPersonalIncomeTax.toStringAsFixed(0)} + '
          '个人缴纳 ¥${r.annualPersonalContributions.toStringAsFixed(0)} + '
          '隐藏层 ¥${r.annualEmployerContributions.toStringAsFixed(0)}',
          style: const TextStyle(fontSize: 12),
        ),
        trailing: Text(
          '¥${r.annualTotalBurden.toStringAsFixed(0)}',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
      ),
    );
  }

  Widget _buildInvoiceSection(
    BuildContext context,
    List<TaxRecord> records,
    Future<void> Function(int) onDelete,
  ) {
    if (records.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.receipt_long_outlined,
                  size: 40, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: 12),
              Text(
                '还没有发票记录',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                '每一张发票上都印着真实的税额',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final total = records.fold<double>(0, (s, r) => s + r.vatAmount);
    final year = DateTime.now().year;
    final yearTotal = records
        .where((r) => r.dateTime.year == year)
        .fold<double>(0, (s, r) => s + r.vatAmount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('发票侧 · 票面真值', style: Theme.of(context).textTheme.titleMedium),
            Text(
              '今年 ¥${yearTotal.toStringAsFixed(0)} / 累计 ¥${total.toStringAsFixed(0)}',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final record in records.reversed.toList())
          Dismissible(
            key: Key('footprint-${record.id}'),
            direction: DismissDirection.endToStart,
            onDismissed: (_) {
              if (record.id != null) onDelete(record.id!);
            },
            background: Container(
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: Colors.red,
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 24),
              child: const Icon(Icons.delete, color: Colors.white),
            ),
            child: Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(record.merchantName ?? '发票'),
                subtitle: Text(
                  '${DateFormat('yyyy-MM-dd').format(record.dateTime)} · '
                  '价税合计 ¥${record.totalAmount.toStringAsFixed(2)}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '¥${record.vatAmount.toStringAsFixed(2)}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const Text('税额', style: TextStyle(fontSize: 10)),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
