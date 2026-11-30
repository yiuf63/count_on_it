/// 报表页：时间范围切换、收支概览、分类占比、收支趋势、分类明细、
/// 标签汇总与日支出曲线。
///
/// ## 数据流向
///
/// 一次从 [BookkeepingRepository] 读出全部条目，之后所有聚合都交给
/// [ReportEngine] 的纯函数在内存里算。个人账本是千级数据，切时间区间
/// 不重新查库，点一下立刻出结果；「同一个数字只有一种算法」也靠这一点
/// 保证——界面不做任何自己的算术，只负责排版。
library;

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../api/bookkeeping/bookkeeping_repository.dart';
import '../api/bookkeeping/category.dart';
import '../api/bookkeeping/ledger_entry.dart';
import '../api/bookkeeping/money.dart';
import '../api/bookkeeping/report_engine.dart';

/// 支出柱/支出占比统一用暖色，收入统一用冷绿色，避免两处配色不一致。
const Color _expenseColor = Color(0xFFEF6C00);
const Color _incomeColor = Color(0xFF2E7D32);

/// 分类占比调色板（前 7 色给分类，最后一个是「其他」）。
///
/// 固定色值而不是从主题派生：扇区之间必须能区分，主题色只有一个主色相。
const List<Color> _categoryPalette = <Color>[
  Color(0xFF1E88E5),
  Color(0xFFFB8C00),
  Color(0xFF43A047),
  Color(0xFF8E24AA),
  Color(0xFF00ACC1),
  Color(0xFFD81B60),
  Color(0xFF6D4C41),
  Color(0xFF90A4AE),
];

/// 报表页。
class ReportsView extends StatefulWidget {
  const ReportsView({super.key, this.repository});

  /// 注入仓储（测试用）；为空时自建。
  final BookkeepingRepository? repository;

  @override
  State<ReportsView> createState() => _ReportsViewState();
}

class _ReportsViewState extends State<ReportsView> {
  late final BookkeepingRepository _repo =
      widget.repository ?? BookkeepingRepository();

  bool _loading = true;
  String? _loadError;
  List<LedgerEntry> _entries = const <LedgerEntry>[];

  _RangePreset _preset = _RangePreset.thisMonth;
  _DateRange? _customRange;

  /// 分类明细的层级：1 = 一级分类，2 = 二级分类。
  int _detailLevel = 1;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ===========================================================================
  // 数据
  // ===========================================================================

  /// 读全量条目。报表是只读聚合页，不按区间查库，切区间时在内存重算。
  Future<void> _load({bool showLoading = true}) async {
    if (showLoading) setState(() => _loading = true);
    try {
      final entries = await _repo.loadEntries();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      debugPrint('报表数据加载失败: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '读取记账数据失败，请稍后重试';
      });
    }
  }

  /// 按当前预设解析出统计区间（左闭右开）。
  _DateRange _resolveRange(DateTime now) => switch (_preset) {
        _RangePreset.thisMonth => _monthRange(now.year, now.month),
        _RangePreset.lastMonth => _monthRange(now.year, now.month - 1),
        _RangePreset.thisQuarter => _quarterRange(now),
        _RangePreset.thisYear => _DateRange(
            DateTime(now.year, 1, 1),
            DateTime(now.year + 1, 1, 1),
          ),
        _RangePreset.custom => _customRange ?? _monthRange(now.year, now.month),
      };

  static _DateRange _monthRange(int year, int month) => _DateRange(
        DateTime(year, month, 1),
        DateTime(year, month + 1, 1),
      );

  static _DateRange _quarterRange(DateTime now) {
    final startMonth = ((now.month - 1) ~/ 3) * 3 + 1;
    final start = DateTime(now.year, startMonth, 1);
    return _DateRange(start, DateTime(start.year, start.month + 3, 1));
  }

  /// 选择自定义区间。取消时保持原区间不变。
  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final fallback = _customRange ?? _monthRange(now.year, now.month);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5, 1, 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: DateTimeRange(
        start: fallback.start,
        end: fallback.end.subtract(const Duration(days: 1)),
      ),
      helpText: '选择统计区间',
      saveText: '确定',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _preset = _RangePreset.custom;
      _customRange = _DateRange(
        DateTime(picked.start.year, picked.start.month, picked.start.day),
        DateTime(picked.end.year, picked.end.month, picked.end.day + 1),
      );
    });
  }

  /// 点趋势图里的柱子 → 切到那个月。
  void _switchToMonth(DateTime month) {
    setState(() {
      _preset = _RangePreset.custom;
      _customRange = _monthRange(month.year, month.month);
    });
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已切换到 ${month.year} 年 ${month.month} 月'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  // ===========================================================================
  // 构建
  // ===========================================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('报表'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: _loading ? null : () => _load(showLoading: false),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final error = _loadError;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline,
                size: 40,
                color: Theme.of(context).colorScheme.error,
              ),
              const SizedBox(height: 12),
              Text(error, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => _load(),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    if (_entries.isEmpty) {
      return _buildEmptyGuide(context);
    }

    final now = DateTime.now();
    final range = _resolveRange(now);
    final flow = ReportEngine.cashFlow(
      _entries,
      start: range.start,
      end: range.end,
    );
    final level1 = ReportEngine.byCategory(
      _entries,
      flow: CategoryFlow.expense,
      start: range.start,
      end: range.end,
      level: 1,
    );
    final detail = _detailLevel == 1
        ? level1
        : ReportEngine.byCategory(
            _entries,
            flow: CategoryFlow.expense,
            start: range.start,
            end: range.end,
            level: 2,
          );
    final trend = ReportEngine.monthlyTrend(_entries, now: now, months: 6);
    final tags = ReportEngine.byTag(
      _entries,
      start: range.start,
      end: range.end,
    );
    final daily = ReportEngine.dailyExpense(
      _entries,
      start: range.start,
      end: range.end,
    );

    return RefreshIndicator(
      onRefresh: () => _load(showLoading: false),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          _buildRangeSelector(context, range),
          const SizedBox(height: 16),
          _buildOverviewCard(context, flow),
          const SizedBox(height: 16),
          _buildCategoryShareCard(context, level1),
          const SizedBox(height: 16),
          _buildTrendCard(context, trend),
          const SizedBox(height: 16),
          _buildDetailCard(context, detail),
          const SizedBox(height: 16),
          _buildTagCard(context, tags),
          const SizedBox(height: 16),
          _buildDailyCard(context, range, daily),
        ],
      ),
    );
  }

  Widget _buildEmptyGuide(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.insights_outlined,
              size: 56,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text(
              '还没有可统计的数据',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              '先记几笔收支，这里就会有用报表：'
              '分类占比、收支趋势、标签汇总都会自动出来。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 时间范围
  // ---------------------------------------------------------------------------

  Widget _buildRangeSelector(BuildContext context, _DateRange range) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final preset in _RangePreset.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(preset.label),
                    selected: _preset == preset,
                    showCheckmark: false,
                    onSelected: (_) {
                      if (preset == _RangePreset.custom) {
                        _pickCustomRange();
                        return;
                      }
                      setState(() => _preset = preset);
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _rangeLabel(range),
          style: TextStyle(
            fontSize: 12,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  String _rangeLabel(_DateRange range) {
    final last = range.end.subtract(const Duration(days: 1));
    final startText = '${range.start.year}年${range.start.month}月'
        '${range.start.day}日';
    final endText = last.year == range.start.year
        ? '${last.month}月${last.day}日'
        : '${last.year}年${last.month}月${last.day}日';
    return '$startText – $endText';
  }

  // ---------------------------------------------------------------------------
  // 收支概览
  // ---------------------------------------------------------------------------

  Widget _buildOverviewCard(BuildContext context, CashFlowSummary flow) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasIncome = flow.incomeCents > 0;
    final savingsText =
        hasIncome ? '${(flow.savingsRate * 100).toStringAsFixed(1)}%' : '—';
    final pending = flow.pendingReimbursementCents > 0;

    return _SectionCard(
      title: '收支概览',
      subtitle: hasIncome ? '储蓄率 = 结余 / 收入' : '本期没有收入，储蓄率不显示',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Metric(
                  label: '支出',
                  value: flow.expense.display,
                  valueColor: _expenseColor,
                ),
              ),
              Expanded(
                child: _Metric(
                  label: '收入',
                  value: flow.income.display,
                  valueColor: _incomeColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Metric(
                  label: '结余',
                  value: flow.net.display,
                  valueColor: flow.net.isNegative ? scheme.error : null,
                ),
              ),
              Expanded(
                child: _Metric(label: '储蓄率', value: savingsText),
              ),
            ],
          ),
          if (pending) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.tertiaryContainer.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.receipt_long_outlined,
                    size: 16,
                    color: scheme.onTertiaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '其中待报销垫付 ${flow.pendingReimbursement.display}，'
                      '报销到账后不计入自付',
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.4,
                        color: scheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 分类占比
  // ---------------------------------------------------------------------------

  Widget _buildCategoryShareCard(BuildContext context, CategoryReport report) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (report.isEmpty) {
      return const _SectionCard(
        title: '支出分类占比',
        child: _EmptyHint(),
      );
    }

    final slices = _buildPieSlices(report);

    return _SectionCard(
      title: '支出分类占比',
      subtitle: '前 ${math.min(3, report.items.length)} 类占 '
          '${(report.topShare(3) * 100).toStringAsFixed(0)}%',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 208,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PieChart(
                  PieChartData(
                    sectionsSpace: 2,
                    centerSpaceRadius: 52,
                    centerSpaceColor: Colors.transparent,
                    startDegreeOffset: -90,
                    sections: [
                      for (final slice in slices)
                        PieChartSectionData(
                          value: slice.amount.yuan,
                          color: slice.color,
                          radius: 46,
                          showTitle: false,
                        ),
                    ],
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '支出',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      report.total.display,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (final slice in slices) _buildLegendRow(context, slice),
        ],
      ),
    );
  }

  /// 超过 6 项时把尾巴合成「其他」，避免饼图碎成一圈细线。
  List<_PieSlice> _buildPieSlices(CategoryReport report) {
    final head = report.items.take(6).toList();
    final slices = <_PieSlice>[
      for (var i = 0; i < head.length; i++)
        _PieSlice(
          label: head[i].name,
          amount: head[i].amount,
          share: head[i].share,
          color: _categoryPalette[i % _categoryPalette.length],
          taxHint: head[i].taxHint,
        ),
    ];

    final restCount = report.items.length - head.length;
    if (restCount > 0) {
      final restCents = report.totalCents -
          head.fold<int>(0, (sum, item) => sum + item.amountCents);
      if (restCents > 0) {
        slices.add(
          _PieSlice(
            label: '其他 $restCount 类',
            amount: Money(restCents),
            share: report.totalCents == 0 ? 0 : restCents / report.totalCents,
            color: _categoryPalette.last,
          ),
        );
      }
    }
    return slices;
  }

  Widget _buildLegendRow(BuildContext context, _PieSlice slice) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hint = slice.taxHint;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SizedBox(
              width: 10,
              height: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: slice.color,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  slice.label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (hint != null)
                  Tooltip(
                    message: hint.note,
                    child: Text(
                      '典型增值税 ${hint.rangeLabel}',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                slice.amount.display,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              Text(
                '${(slice.share * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  fontSize: 11,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 收支趋势
  // ---------------------------------------------------------------------------

  Widget _buildTrendCard(BuildContext context, List<MonthlyPoint> trend) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final hasData = trend.any(
      (point) => point.expenseCents > 0 || point.incomeCents > 0,
    );
    if (!hasData) {
      return const _SectionCard(
        title: '收支趋势（近 6 个月）',
        child: _EmptyHint(),
      );
    }

    var maxYuan = 0.0;
    for (final point in trend) {
      maxYuan =
          math.max(maxYuan, math.max(point.expense.yuan, point.income.yuan));
    }
    final maxY = _niceCeil(maxYuan * 1.15);
    final interval = maxY / 4;

    return _SectionCard(
      title: '收支趋势（近 6 个月）',
      subtitle: '点某个月的柱子可以切到那个月',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 200,
            child: BarChart(
              BarChartData(
                maxY: maxY,
                minY: 0,
                alignment: BarChartAlignment.spaceAround,
                groupsSpace: 10,
                barGroups: [
                  for (var i = 0; i < trend.length; i++)
                    BarChartGroupData(
                      x: i,
                      barsSpace: 4,
                      barRods: [
                        BarChartRodData(
                          toY: trend[i].expense.yuan,
                          width: 9,
                          color: _expenseColor,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                        BarChartRodData(
                          toY: trend[i].income.yuan,
                          width: 9,
                          color: _incomeColor,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3),
                          ),
                        ),
                      ],
                    ),
                ],
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 42,
                      interval: interval,
                      getTitlesWidget: (value, meta) => SideTitleWidget(
                        meta: meta,
                        space: 4,
                        child: Text(
                          _formatCompactYuan(value),
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 26,
                      getTitlesWidget: (value, meta) {
                        final index = value.round();
                        if (index < 0 || index >= trend.length) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(
                          meta: meta,
                          space: 6,
                          child: Text(
                            '${trend[index].month.month}月',
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: interval,
                  getDrawingHorizontalLine: (value) => FlLine(
                    color: scheme.outlineVariant.withValues(alpha: 0.5),
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipColor: (_) => scheme.inverseSurface,
                    tooltipBorderRadius: BorderRadius.circular(8),
                    tooltipPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    getTooltipItem: (group, groupIndex, rod, rodIndex) {
                      final point = trend[group.x];
                      final isExpense = rodIndex == 0;
                      final amount = isExpense ? point.expense : point.income;
                      return BarTooltipItem(
                        '${point.month.month}月 ${isExpense ? '支出' : '收入'}\n'
                        '${amount.display}',
                        TextStyle(
                          color: scheme.onInverseSurface,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      );
                    },
                  ),
                  touchCallback: (event, response) {
                    if (event is! FlTapUpEvent) return;
                    final spot = response?.spot;
                    if (spot == null) return;
                    final index = spot.touchedBarGroupIndex;
                    if (index < 0 || index >= trend.length) return;
                    _switchToMonth(trend[index].month);
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _buildLegendDot(context, '支出', _expenseColor),
              const SizedBox(width: 16),
              _buildLegendDot(context, '收入', _incomeColor),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLegendDot(BuildContext context, String label, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 10,
          height: 10,
          child: DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // 分类明细
  // ---------------------------------------------------------------------------

  Widget _buildDetailCard(BuildContext context, CategoryReport report) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return _SectionCard(
      title: '分类明细',
      subtitle: '合计 ${report.total.display} · ${report.items.length} 类',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text('一级分类')),
              ButtonSegment(value: 2, label: Text('二级分类')),
            ],
            selected: {_detailLevel},
            showSelectedIcon: false,
            onSelectionChanged: (selection) =>
                setState(() => _detailLevel = selection.first),
          ),
          const SizedBox(height: 14),
          if (report.isEmpty)
            const _EmptyHint()
          else
            for (final item in report.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _detailLevel == 1 ? item.name : item.pathLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          item.amount.display,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: item.share.clamp(0.0, 1.0),
                              minHeight: 4,
                              backgroundColor: scheme.surfaceContainerHighest,
                              color: _expenseColor.withValues(alpha: 0.7),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${item.sharePercent.toStringAsFixed(1)}% · '
                          '${item.count} 笔',
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 标签汇总
  // ---------------------------------------------------------------------------

  Widget _buildTagCard(
    BuildContext context,
    List<({String tag, Money total, int count})> tags,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return _SectionCard(
      title: '标签汇总',
      subtitle: tags.isEmpty ? null : '${tags.length} 个标签',
      child: tags.isEmpty
          ? const _EmptyHint()
          : Column(
              children: [
                for (final item in tags)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Icon(
                          Icons.label_outline,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item.tag,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        Text(
                          item.total.display,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 46,
                          child: Text(
                            '${item.count} 笔',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  // ---------------------------------------------------------------------------
  // 日支出曲线
  // ---------------------------------------------------------------------------

  Widget _buildDailyCard(
    BuildContext context,
    _DateRange range,
    Map<DateTime, int> daily,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final buckets = _buildDayBuckets(range, daily);

    if (buckets.isEmpty || buckets.every((b) => b.cents == 0)) {
      return const _SectionCard(title: '日支出曲线', child: _EmptyHint());
    }

    final totalCents = buckets.fold<int>(0, (sum, b) => sum + b.cents);
    final maxBucket = buckets.reduce((a, b) => a.cents >= b.cents ? a : b);
    final days = buckets.length;
    final byWeek = _rangeDayCount(range) > 92;

    return _SectionCard(
      title: '日支出曲线',
      subtitle: byWeek ? '区间超过 92 天，按周汇总' : '按天汇总',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 96,
            width: double.infinity,
            child: CustomPaint(
              painter: _DailyBarPainter(
                values: [for (final bucket in buckets) bucket.cents],
                barColor: _expenseColor.withValues(alpha: 0.75),
                peakColor: _expenseColor,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 20,
            runSpacing: 6,
            children: [
              _buildMiniStat(
                context,
                label: byWeek ? '周均支出' : '日均支出',
                value: Money(totalCents ~/ days).display,
              ),
              _buildMiniStat(
                context,
                label: '最高单${byWeek ? '周' : '日'}',
                value: Money(maxBucket.cents).display,
              ),
              _buildMiniStat(
                context,
                label: '有支出${byWeek ? '周' : '日'}数',
                value: '${buckets.where((b) => b.cents > 0).length} / $days',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '峰值出现在 ${maxBucket.start.month}月${maxBucket.start.day}日'
            '${byWeek ? ' 起的一周' : ''}',
            style: TextStyle(
              fontSize: 11,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniStat(
    BuildContext context, {
    required String label,
    required String value,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }

  /// 把区间切成每天（或每 7 天）的桶，日期用构造器推进以避开夏令时。
  List<_DayBucket> _buildDayBuckets(
    _DateRange range,
    Map<DateTime, int> daily,
  ) {
    final dayCount = _rangeDayCount(range);
    final step = dayCount > 92 ? 7 : 1;
    final buckets = <_DayBucket>[];

    var cursor = range.start;
    var elapsed = 0;
    while (elapsed < dayCount) {
      final bucketStart = cursor;
      final bucketEnd = _addDays(bucketStart, step);
      var sum = 0;
      for (var day = bucketStart;
          day.isBefore(bucketEnd);
          day = _addDays(day, 1)) {
        sum += daily[day] ?? 0;
      }
      buckets.add(_DayBucket(start: bucketStart, cents: sum));
      cursor = bucketEnd;
      elapsed += step;
    }
    return buckets;
  }

  /// 区间跨越的天数（左闭右开）。用逐日推进而不是 `difference().inDays`，
  /// 后者在夏令时切换时会因为差 1 小时被截断成少一天。
  static int _rangeDayCount(_DateRange range) {
    var count = 0;
    var cursor = range.start;
    while (cursor.isBefore(range.end)) {
      count++;
      cursor = _addDays(cursor, 1);
    }
    return count;
  }

  static DateTime _addDays(DateTime day, int days) =>
      DateTime(day.year, day.month, day.day + days);

  /// 把最大值向上取整到一个好看的刻度（便于 Y 轴标注）。
  static double _niceCeil(double value) {
    if (value <= 0) return 100;
    final magnitude =
        math.pow(10, (math.log(value) / math.ln10).floor()).toDouble();
    for (final factor in <double>[1, 2, 2.5, 5, 10]) {
      final candidate = magnitude * factor;
      if (candidate >= value) return candidate;
    }
    return magnitude * 10;
  }

  /// Y 轴密文：过万用「万」，避免把坐标轴挤满。
  static String _formatCompactYuan(double yuan) {
    if (yuan.abs() >= 10000) {
      final wan = yuan / 10000;
      return '${wan.toStringAsFixed(wan >= 10 ? 0 : 1)}万';
    }
    return yuan.toStringAsFixed(0);
  }
}

// =============================================================================
// 私有数据结构
// =============================================================================

/// 时间范围预设。
enum _RangePreset {
  thisMonth('本月'),
  lastMonth('上月'),
  thisQuarter('本季'),
  thisYear('本年'),
  custom('自定义');

  const _RangePreset(this.label);
  final String label;
}

/// 统计区间，左闭右开（与 [ReportEngine] 的约定一致）。
class _DateRange {
  const _DateRange(this.start, this.end);

  final DateTime start;
  final DateTime end;
}

/// 饼图的一个扇区，同时承载图例信息。
class _PieSlice {
  const _PieSlice({
    required this.label,
    required this.amount,
    required this.share,
    required this.color,
    this.taxHint,
  });

  final String label;
  final Money amount;
  final double share;
  final Color color;
  final TaxHint? taxHint;
}

/// 日支出曲线的一个柱子（一天或一周）。
class _DayBucket {
  const _DayBucket({required this.start, required this.cents});

  final DateTime start;
  final int cents;
}

// =============================================================================
// 复用小部件
// =============================================================================

/// 报表区块卡片：统一标题 + 说明 + 内容的内边距与描边。
class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.child,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final caption = subtitle;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (caption != null) ...[
            const SizedBox(height: 4),
            Text(
              caption,
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// 区块空状态：不空白，明确告诉用户「这里确实没有数据」。
class _EmptyHint extends StatelessWidget {
  const _EmptyHint();

  static const String message = '暂无数据';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 24),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Icon(
            Icons.inbox_outlined,
            size: 26,
            color: theme.colorScheme.outline,
          ),
          const SizedBox(height: 6),
          Text(
            message,
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.outline,
            ),
          ),
        ],
      ),
    );
  }
}

/// 单个指标：小标题 + 大字数值。
class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
        ),
      ],
    );
  }
}

/// 日支出柱状图：用 [CustomPaint] 手绘，避免为一条简单曲线引入额外图表配置。
class _DailyBarPainter extends CustomPainter {
  const _DailyBarPainter({
    required this.values,
    required this.barColor,
    required this.peakColor,
  });

  final List<int> values;
  final Color barColor;
  final Color peakColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty || size.width <= 0 || size.height <= 0) return;
    final maxValue = values.reduce(math.max);
    if (maxValue <= 0) return;

    final slot = size.width / values.length;
    final barWidth = math.max(1.0, slot * 0.72);
    var peakIndex = 0;
    for (var i = 1; i < values.length; i++) {
      if (values[i] > values[peakIndex]) peakIndex = i;
    }

    final paint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < values.length; i++) {
      final ratio = values[i] / maxValue;
      // 有支出但比例极小的日子也留 2px，否则「那天花了钱」看不出来
      final height = values[i] == 0 ? 0.0 : math.max(2.0, size.height * ratio);
      if (height <= 0) continue;
      final left = i * slot + (slot - barWidth) / 2;
      final rect = Rect.fromLTWH(
        left,
        size.height - height,
        barWidth,
        height,
      );
      paint.color = i == peakIndex ? peakColor : barColor;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DailyBarPainter oldDelegate) =>
      !listEquals(oldDelegate.values, values) ||
      oldDelegate.barColor != barColor ||
      oldDelegate.peakColor != peakColor;
}
