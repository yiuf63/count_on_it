/// 共享组件：把四个页面里重复上百次的 `Card > Padding > Column` 收成一套。
///
/// ## 取舍
///
/// `flutter-ui-patterns` 的标准是「按内聚概念/复用/独立状态/可测性抽组件，
/// 而不是按文件行数拆」。这里抽的四个都有明确语义角色，且被 2 个以上
/// 页面使用：
/// - [LedgerBand]：整屏唯一的摘要面
/// - [LedgerSection]：带标题的内容分组（用留白+细线，不是卡片）
/// - [MoneyText]：金额展示，统一等宽数字与语义配色
/// - [MetricTile]：指标格
///
/// 只被一个页面用的私有 widget 仍留在各自文件里（以下划线开头）。
library;

import 'package:flutter/material.dart';
import 'app_tokens.dart';

/// 摘要面：整屏唯一的"面"。
///
/// 设计签名里定的规则——**一屏只有一个视觉重心**。净资产、总支出这类
/// 需要被一眼看到的数字放在这里，其余内容一律用留白分组，
/// 不再每个区块都套一个同色圆角卡片。
class LedgerBand extends StatelessWidget {
  const LedgerBand({
    super.key,
    required this.label,
    required this.amount,
    this.caption,
    this.trailing,
    this.metrics = const [],
  });

  /// 小标签，例如「净资产」。
  final String label;

  /// 主数字，已格式化好的字符串（含货币符号）。
  final String amount;

  /// 主数字下方的一行说明。
  final String? caption;

  /// 右上角附加内容。
  final Widget? trailing;

  /// 底部指标行：[MetricTile] 列表。
  final List<Widget> metrics;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colors.ledgerBand,
        borderRadius: BorderRadius.circular(AppRadius.summary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    letterSpacing: 0.6,
                    fontWeight: FontWeight.w500,
                    color: colors.onLedgerBand.withValues(alpha: 0.72),
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            amount,
            style: theme.textTheme.displaySmall?.copyWith(
              color: colors.onLedgerBand,
              fontSize: 36,
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: 6),
            Text(
              caption!,
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: colors.onLedgerBand.withValues(alpha: 0.66),
              ),
            ),
          ],
          if (metrics.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                for (var i = 0; i < metrics.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpacing.xs),
                  Expanded(child: metrics[i]),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 摘要面上的小指标格。
class MetricTile extends StatelessWidget {
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.valueColor,
  });

  final String label;
  final String value;
  final IconData? icon;

  /// 覆盖数值颜色（默认用摘要面的前景色）。
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final fg = colors.onLedgerBand;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 12, color: fg.withValues(alpha: 0.6)),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: fg.withValues(alpha: 0.66),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          // 金额可能很长（¥46,629.00）。ellipsis 会把关键数字截掉，
          // 改成等比缩放：宁可字小一点，也不能显示不完整的数字。
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: valueColor ?? fg,
                fontFeatures: AppNumeric.tabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 内容分组：标题 + 内容。
///
/// **不用卡片**。设计签名是「账本」：分组靠留白与细线，而不是浮层。
/// 需要独立轮廓的场景（比如可点击的整块）再单独用 [LedgerPanel]。
class LedgerSection extends StatelessWidget {
  const LedgerSection({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.padding = const EdgeInsets.only(top: AppSpacing.xl),
  });

  final String title;
  final Widget child;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Divider(color: colors.hairline, height: 12, thickness: 1),
          const SizedBox(height: AppSpacing.xxs),
          child,
        ],
      ),
    );
  }
}

/// 需要独立轮廓的容器（可点击整块、内嵌面板）。
///
/// 与 [LedgerSection] 的区别：这里确实需要一个边界来表达
/// 「这是一个独立可交互的单元」，而不是单纯的视觉包裹。
class LedgerPanel extends StatelessWidget {
  const LedgerPanel({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.color,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final content = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.container),
        border: Border.all(color: colors.hairline),
      ),
      child: child,
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.container),
        child: content,
      ),
    );
  }
}

/// 金额展示。
///
/// 统一三件事：
/// 1. **等宽数字**，让金额列纵向对齐；
/// 2. **符号与颜色**由语义决定（支出/收入/负债），不是每个页面自己挑色；
/// 3. **尺寸走角色**（display / list / caption），不写魔法 fontSize。
enum MoneyTone { neutral, expense, income, liability, positive, onBand }

enum MoneySize { display, list, caption }

class MoneyText extends StatelessWidget {
  const MoneyText(
    this.text, {
    super.key,
    this.tone = MoneyTone.neutral,
    this.size = MoneySize.list,
    this.bold = false,
    this.strikethrough = false,
  });

  /// 已格式化好的金额文本，如 `-¥12.50`。
  final String text;

  final MoneyTone tone;
  final MoneySize size;
  final bool bold;
  final bool strikethrough;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);

    final Color color = switch (tone) {
      MoneyTone.neutral => colors.ink,
      MoneyTone.expense => colors.expense,
      MoneyTone.income => colors.income,
      MoneyTone.liability => colors.liability,
      MoneyTone.positive => colors.positive,
      MoneyTone.onBand => colors.onLedgerBand,
    };

    final TextStyle base = switch (size) {
      MoneySize.display => theme.textTheme.displaySmall ?? const TextStyle(),
      MoneySize.list => theme.textTheme.labelLarge ?? const TextStyle(),
      MoneySize.caption => const TextStyle(fontSize: 12.5, height: 1.3),
    };

    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: base.copyWith(
        color: color,
        fontWeight: bold ? FontWeight.w700 : base.fontWeight,
        fontFeatures: AppNumeric.tabular,
        decoration: strikethrough ? TextDecoration.lineThrough : null,
      ),
    );
  }
}

/// 空状态：说明 + 一个主操作。
///
/// `states-and-feedback` 的要求是「解释原因，提供一个相关下一步」。
/// 所以统一提供一个 [action] 槽位，不允许只有插画没有出路。
class LedgerEmptyState extends StatelessWidget {
  const LedgerEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.action,
    this.icon,
  });

  final String title;
  final String message;
  final Widget? action;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
      child: Column(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 22, color: colors.inkFaint),
            const SizedBox(height: AppSpacing.sm),
          ],
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: colors.inkMuted),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, height: 1.5, color: colors.inkFaint),
          ),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.md),
            action!,
          ],
        ],
      ),
    );
  }
}
