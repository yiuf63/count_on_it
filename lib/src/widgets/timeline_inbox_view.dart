import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_view_model.dart';
import 'chat_input_bar.dart';
import 'transaction_card.dart';
import 'clarification_card.dart';
import 'processing_card.dart';
import 'error_card.dart';
import 'pending_upgrade_card.dart';
import 'tax_summary_bar.dart';
import 'account_management_view.dart';

class TimelineInboxView extends StatelessWidget {
  const TimelineInboxView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的账本'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.account_balance_wallet),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const AccountManagementView(),
                ),
              );
            },
            tooltip: '账户管理',
          ),
        ],
      ),
      body: Consumer<AppViewModel>(
        builder: (context, vm, _) {
          if (vm.timelineItems.isEmpty && vm.transactions.isEmpty) {
            return _buildEmptyState(context, vm);
          }

          return Column(
            children: [
              TaxSummaryBar(
                comprehensiveTaxRate: vm.comprehensiveTaxRate,
                monthlyExpense: vm.monthlyExpense,
                monthlyTax: vm.monthlyTax,
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: vm.timelineItems.length,
                  itemBuilder: (context, index) {
                    final item = vm.timelineItems[index];
                    return _buildTimelineItem(context, item, vm);
                  },
                ),
              ),
              ChatInputBar(
                onTextSubmitted: (text) => vm.processUserInput(text),
                onImageSelected: (image) => vm.processImageInput(image),
                onInvoiceSelected: (file) => vm.processInvoiceInput(file),
                onVoiceResult: (text) => vm.processVoiceInput(text),
                isOffline: vm.isOffline,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, AppViewModel vm) {
    return Column(
      children: [
        Expanded(
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.receipt_long_outlined,
                    size: 64, color: Theme.of(context).colorScheme.outline),
                const SizedBox(height: 16),
                const Text('还没有记账记录', style: TextStyle(fontSize: 16)),
                const SizedBox(height: 8),
                Text(
                  '在下方输入你的收支，开始智能记账吧',
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.outline),
                ),
              ],
            ),
          ),
        ),
        ChatInputBar(
          onTextSubmitted: (text) => vm.processUserInput(text),
          onImageSelected: (image) => vm.processImageInput(image),
          onInvoiceSelected: (file) => vm.processInvoiceInput(file),
          onVoiceResult: (text) => vm.processVoiceInput(text),
          isOffline: vm.isOffline,
        ),
      ],
    );
  }

  Widget _buildTimelineItem(
      BuildContext context, TimelineItem item, AppViewModel vm) {
    switch (item.type) {
      case TimelineItemType.dateHeader:
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            item.label ?? '',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                  fontWeight: FontWeight.bold,
                ),
          ),
        );
      case TimelineItemType.transaction:
        return TransactionCard(
          transaction: item.transaction!,
          taxRecord: item.taxRecord,
        );
      case TimelineItemType.clarification:
        return ClarificationCard(
          userNote: item.userNote ?? '',
          questions: item.questions,
          options: item.options,
          onOptionSelected: (qIdx, oIdx) =>
              vm.handleClarificationResponse(qIdx, oIdx),
        );
      case TimelineItemType.processing:
        return const ProcessingCard();
      case TimelineItemType.error:
        return ErrorCard(
          message: item.errorMessage ?? '处理失败',
          onRetry: () => vm.retryLastInput(),
        );
      case TimelineItemType.pendingUpgrade:
        return PendingUpgradeCard(
          transaction: item.transaction!,
          onUpgrade: () => vm.upgradeToLLM(item.transaction!),
        );
    }
  }
}
