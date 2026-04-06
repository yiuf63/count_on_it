import 'package:flutter/material.dart';
import '../api/indirect_tax_models.dart';

/// 间接税明细展示卡片
class IndirectTaxBreakdownCard extends StatelessWidget {
  final IndirectTaxResult result;
  final VoidCallback? onSave;
  final String? merchantName;

  const IndirectTaxBreakdownCard({
    super.key,
    required this.result,
    this.onSave,
    this.merchantName,
  });

  @override
  Widget build(BuildContext context) {
    // 处理 pending 状态
    if (result.source == ResultSource.pending) {
      return _buildPendingCard(context);
    }

    // 处理 insufficient 状态
    if (result.grade == ResultGrade.insufficient) {
      return _buildInsufficientCard(context);
    }

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 标题行
            Row(
              children: [
                Icon(
                  Icons.analytics_outlined,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  '间接税明细',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const Spacer(),
                _buildConfidenceBadge(context),
              ],
            ),

            const Divider(height: 32),

            // 总间接税
            _buildTotalTaxSection(context),

            const SizedBox(height: 16),

            // 税额明细（可展开）
            _buildExpandableDetails(context),

            const SizedBox(height: 16),

            // 假设条件（仅估算结果显示）
            if (result.grade == ResultGrade.estimated &&
                result.assumptions.isNotEmpty)
              _buildAssumptionsSection(context),

            // 估算提示
            if (result.grade == ResultGrade.estimated)
              _buildEstimateHint(context),

            const SizedBox(height: 16),

            // 法规依据
            if (result.legalReferences.isNotEmpty)
              _buildLegalBasisSection(context),

            const SizedBox(height: 16),

            // 待澄清问题
            if (result.clarificationQuestions != null &&
                result.clarificationQuestions!.isNotEmpty)
              _buildClarificationSection(context),

            const SizedBox(height: 16),

            // 保存按钮
            if (onSave != null)
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: onSave,
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: Text(
                    merchantName == null ? '保存此计算结果' : '保存来自 $merchantName 的记录',
                  ),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Pending 状态卡片
  Widget _buildPendingCard(BuildContext context) {
    return Card(
      elevation: 2,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.cloud_upload_outlined,
              size: 48,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              '已加入计算队列',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              '当前离线状态，网络恢复后将自动计算并通知您',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '金额：¥${result.input.paidAmount.toStringAsFixed(2)}',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }

  /// 置信度徽章
  Widget _buildConfidenceBadge(BuildContext context) {
    final confidence = result.confidence;
    Color badgeColor;
    String label;

    if (confidence >= 0.8) {
      badgeColor = Colors.green;
      label = '高置信度';
    } else if (confidence >= 0.5) {
      badgeColor = Colors.orange;
      label = '中等置信度';
    } else {
      badgeColor = Colors.red;
      label = '低置信度';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: badgeColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: badgeColor, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            confidence >= 0.5 ? Icons.check_circle : Icons.help_outline,
            size: 14,
            color: badgeColor,
          ),
          const SizedBox(width: 4),
          Text(
            '$label (${(confidence * 100).toInt()}%)',
            style: TextStyle(
              color: badgeColor,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  /// 总税额部分
  Widget _buildTotalTaxSection(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Theme.of(context).colorScheme.primary,
            Theme.of(context).colorScheme.primary.withValues(alpha: 0.7),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '间接税总额',
            style: TextStyle(
              color: Theme.of(context)
                  .colorScheme
                  .onPrimary
                  .withValues(alpha: 0.8),
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '¥${result.totalIndirectTax?.toStringAsFixed(2) ?? '--'}',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: Theme.of(context).colorScheme.onPrimary,
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(width: 8),
              Text(
                '(${result.taxRatio != null ? (result.taxRatio! * 100).toStringAsFixed(1) : '--'}%)',
                style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onPrimary
                      .withValues(alpha: 0.8),
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 可展开的详情
  Widget _buildExpandableDetails(BuildContext context) {
    return ExpansionTile(
      title: const Text('税额明细'),
      leading:
          Icon(Icons.expand_more, color: Theme.of(context).colorScheme.outline),
      children: [
        if (result.vat != null)
          _buildTaxRow(
            context,
            '增值税',
            result.vat!.amount,
            '${(result.vat!.rate * 100).toStringAsFixed(0)}%',
          ),
        if (result.consumptionTax != null)
          _buildTaxRow(
            context,
            '消费税',
            result.consumptionTax!.amount,
            result.consumptionTax!.rateDescription,
          ),
        if (result.surcharges != null) ...[
          _buildTaxRow(
            context,
            '城市维护建设税',
            result.surcharges!.urbanMaintenance,
            '${(result.surcharges!.urbanRate * 100).toStringAsFixed(0)}%',
          ),
          _buildTaxRow(
            context,
            '教育费附加',
            result.surcharges!.education,
            '3%',
          ),
          _buildTaxRow(
            context,
            '地方教育附加',
            result.surcharges!.localEducation,
            '2%',
          ),
        ],
        const Divider(),
        if (result.totalIndirectTax != null)
          _buildTaxRow(
            context,
            '合计',
            result.totalIndirectTax!,
            '',
            isTotal: true,
          ),
      ],
    );
  }

  Widget _buildTaxRow(
    BuildContext context,
    String name,
    double amount,
    String rate, {
    bool isTotal = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              name,
              style: TextStyle(
                fontSize: isTotal ? 16 : 14,
                fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
          Text(
            '¥${amount.toStringAsFixed(2)}',
            style: TextStyle(
              fontSize: isTotal ? 18 : 14,
              fontWeight: isTotal ? FontWeight.bold : FontWeight.normal,
              color: isTotal
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
          if (rate.isNotEmpty)
            SizedBox(
              width: 80,
              child: Text(
                rate,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 信息不足状态卡片
  Widget _buildInsufficientCard(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              Icons.info_outline,
              size: 48,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text(
              '信息不足，无法计算',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 8),
            if (result.insufficientReason != null)
              Text(
                result.insufficientReason!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            if (result.suggestedActions.isNotEmpty) ...[
              const SizedBox(height: 16),
              ...result.suggestedActions.map((action) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Icon(Icons.lightbulb_outline,
                            size: 16,
                            color: Theme.of(context).colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(child: Text(action)),
                      ],
                    ),
                  )),
            ],
            const SizedBox(height: 16),
            Text(
              '金额：¥${result.input.paidAmount.toStringAsFixed(2)}',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }

  /// 假设条件展示
  Widget _buildAssumptionsSection(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.warning_amber_rounded,
                  size: 16, color: Theme.of(context).colorScheme.warning),
              const SizedBox(width: 8),
              Text(
                '估算假设',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.warning,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ...result.assumptions.map((a) => Padding(
                padding: const EdgeInsets.only(left: 24, bottom: 2),
                child: Text(
                  '- $a',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              )),
        ],
      ),
    );
  }

  /// 估算结果提示
  Widget _buildEstimateHint(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .primaryContainer
            .withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.document_scanner_outlined,
              size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '扫描发票可获取精确税额',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 法规依据部分
  Widget _buildLegalBasisSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(Icons.gavel,
                size: 16, color: Theme.of(context).colorScheme.outline),
            const SizedBox(width: 8),
            Text(
              '法规依据',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...result.legalReferences.map((ref) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '• ${ref.documentName}${ref.documentId.isNotEmpty ? " ($ref.documentId)" : ""}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            )),
      ],
    );
  }

  /// 待澄清问题部分
  Widget _buildClarificationSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(Icons.help_outline,
                size: 16, color: Theme.of(context).colorScheme.warning),
            const SizedBox(width: 8),
            Text(
              '需要确认',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.warning,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ...result.clarificationQuestions!.map((q) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                title: Text(q.question),
                subtitle: q.options.isNotEmpty
                    ? Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: q.options
                            .map((opt) => Chip(
                                  label: Text(opt.label),
                                ))
                            .toList(),
                      )
                    : null,
              ),
            )),
      ],
    );
  }
}

extension on ColorScheme {
  Color get warning => Colors.orange;
}
