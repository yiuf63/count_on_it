import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'vat_view_model.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'api/database_service.dart';

class TaxFootprintView extends StatelessWidget {
  const TaxFootprintView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('纳税足迹'),
        centerTitle: true,
      ),
      body: Consumer<VATViewModel>(
        builder: (context, viewModel, child) {
          if (viewModel.history.isEmpty) {
            return _buildEmptyState(context);
          }

          final totalTax = viewModel.history
              .fold<double>(0, (sum, item) => sum + item.vatAmount);

          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    children: [
                      _buildSummaryCard(context, totalTax),
                      const SizedBox(height: 32),
                      _buildChartSection(context, viewModel),
                      const SizedBox(height: 32),
                      _buildListTitle(context),
                    ],
                  ),
                ),
              ),
              SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final record = viewModel.history[index];
                    return _buildHistoryItem(context, record, viewModel);
                  },
                  childCount: viewModel.history.length,
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 48)),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.history_outlined,
              size: 64, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          const Text('暂无纳税足迹记录', style: TextStyle(fontSize: 16)),
          const SizedBox(height: 8),
          Text('开始计算并保存您的第一笔贡献吧',
              style: TextStyle(color: Theme.of(context).colorScheme.outline)),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(BuildContext context, double totalTax) {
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
            '累计贡献增值税',
            style: TextStyle(
                color: Theme.of(context)
                    .colorScheme
                    .onPrimary
                    .withValues(alpha: 0.8)),
          ),
          const SizedBox(height: 8),
          Text(
            '¥ ${totalTax.toStringAsFixed(2)}',
            style: Theme.of(context).textTheme.displayMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onPrimary,
                  fontWeight: FontWeight.bold,
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildChartSection(BuildContext context, VATViewModel viewModel) {
    // 简单的最近 5 笔记录趋势
    final recentRecords = viewModel.history.reversed.toList();
    if (recentRecords.length < 2) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('纳税趋势', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 16),
        AspectRatio(
          aspectRatio: 1.7,
          child: LineChart(
            LineChartData(
              gridData: const FlGridData(show: false),
              titlesData: const FlTitlesData(show: false),
              borderData: FlBorderData(show: false),
              lineBarsData: [
                LineChartBarData(
                  spots: recentRecords.asMap().entries.map((e) {
                    return FlSpot(e.key.toDouble(), e.value.vatAmount);
                  }).toList(),
                  isCurved: true,
                  color: Theme.of(context).colorScheme.primary,
                  barWidth: 4,
                  dotData: const FlDotData(show: false),
                  belowBarData: BarAreaData(
                    show: true,
                    color: Theme.of(context)
                        .colorScheme
                        .primary
                        .withValues(alpha: 0.1),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildListTitle(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Text('详细记录', style: Theme.of(context).textTheme.titleMedium),
    );
  }

  Widget _buildHistoryItem(
      BuildContext context, TaxRecord record, VATViewModel viewModel) {
    return Dismissible(
      key: Key(record.id.toString()),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => viewModel.deleteRecord(record.id!),
      background: Container(
        color: Colors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        title: Text('¥ ${record.totalAmount.toStringAsFixed(2)}'),
        subtitle: Text(
          '${DateFormat('yyyy-MM-dd HH:mm').format(record.dateTime)} · 税率 ${(record.rate * 100).toInt()}%',
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '¥ ${record.vatAmount.toStringAsFixed(2)}',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            const Text('税额', style: TextStyle(fontSize: 10)),
          ],
        ),
      ),
    );
  }
}
