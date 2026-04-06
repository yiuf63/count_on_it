import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../api/indirect_tax_models.dart';
import '../vat_view_model.dart';

/// 离线队列管理页面
class PendingQueueView extends StatelessWidget {
  const PendingQueueView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('待计算队列'),
        centerTitle: true,
      ),
      body: Consumer<VATViewModel>(
        builder: (context, viewModel, child) {
          final queue = viewModel.pendingQueue;

          if (queue.isEmpty) {
            return _buildEmptyState(context);
          }

          return RefreshIndicator(
            onRefresh: () => viewModel.processQueueNow(),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: queue.length,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final item = queue[index];
                return _buildQueueItem(context, item, viewModel);
              },
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {
          context.read<VATViewModel>().processQueueNow();
        },
        icon: const Icon(Icons.refresh),
        label: const Text('立即处理'),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.cloud_done_outlined,
            size: 64,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 16),
          const Text(
            '队列空空如也',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            '所有消费都已计算完成',
            style: TextStyle(color: Theme.of(context).colorScheme.outline),
          ),
        ],
      ),
    );
  }

  Widget _buildQueueItem(
    BuildContext context,
    PendingCalculation item,
    VATViewModel viewModel,
  ) {
    IconData statusIcon;
    Color statusColor;
    String statusText;

    switch (item.status) {
      case PendingStatus.pending:
        statusIcon = Icons.pending;
        statusColor = Colors.orange;
        statusText = '等待中';
        break;
      case PendingStatus.processing:
        statusIcon = Icons.autorenew;
        statusColor = Colors.blue;
        statusText = '处理中';
        break;
      case PendingStatus.failed:
        statusIcon = Icons.error;
        statusColor = Colors.red;
        statusText = '失败';
        break;
      case PendingStatus.completed:
        statusIcon = Icons.check_circle;
        statusColor = Colors.green;
        statusText = '已完成';
        break;
    }

    return Dismissible(
      key: Key(item.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => viewModel.deletePendingCalculation(item.id),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        decoration: BoxDecoration(
          color: Colors.red,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      child: Card(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 状态图标
              Icon(statusIcon, color: statusColor),
              const SizedBox(width: 16),

              // 内容
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 金额和商户
                    Row(
                      children: [
                        Text(
                          '¥${item.input.paidAmount.toStringAsFixed(2)}',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            statusText,
                            style: TextStyle(
                              color: statusColor,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    // 商户名
                    if (item.input.merchantName != null)
                      Text(
                        item.input.merchantName!,
                        style: const TextStyle(fontSize: 14),
                      ),

                    const SizedBox(height: 4),

                    // 创建时间
                    Text(
                      '创建于 ${DateFormat('MM-dd HH:mm').format(item.createdAt)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),

                    // 重试次数
                    if (item.retryCount > 0)
                      Text(
                        '已重试 ${item.retryCount} 次',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      ),

                    // 错误信息
                    if (item.lastError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          item.lastError!,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.red.shade700,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
