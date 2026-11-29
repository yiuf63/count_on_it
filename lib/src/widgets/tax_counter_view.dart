import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/tax_counter_data.dart';
import '../app_view_model.dart';

/// 全国税收计数器：官方数据推导的主数字 + 用户发票真值贡献层。
///
/// 主数字：财政部公布的年度国内增值税，按时间比例推导"今天已收"。
/// 贡献层：本机已扫发票的票面税额累计（服务端聚合为 V3）。
class TaxCounterView extends StatefulWidget {
  const TaxCounterView({super.key});

  @override
  State<TaxCounterView> createState() => _TaxCounterViewState();
}

class _TaxCounterViewState extends State<TaxCounterView> {
  Timer? _ticker;
  late double _fraction;

  @override
  void initState() {
    super.initState();
    _fraction = OfficialTaxDataSource.fractionOfYear(DateTime.now());
    // 每秒刷新一次推导值（模拟实时滚动）
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _fraction = OfficialTaxDataSource.fractionOfYear(DateTime.now());
      });
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AppViewModel>();
    final soFar = OfficialTaxDataSource.derivedSoFar(fractionOfYear: _fraction);
    final perSecond = OfficialTaxDataSource.annualIndirectTaxTotal / 31536000;

    // 走台账：三种证据等级里只取票面真值，估算不计入贡献层
    final contributedTax = vm.invoiceFaceTaxCents / 100;
    final invoiceCount = vm.taxRecords.length;

    return Scaffold(
      appBar: AppBar(title: const Text('全国税收计数器'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildMainCounter(context, soFar, perSecond),
          const SizedBox(height: 16),
          _buildContributionLayer(context, contributedTax, invoiceCount),
          const SizedBox(height: 16),
          _buildSourceDisclosure(context),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildMainCounter(BuildContext context, double soFar, double perSec) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1E3A5F), Color(0xFF2E5A8F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            '${OfficialTaxDataSource.dataYear} 年 今天全国已收',
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 4),
          const Text(
            '国内增值税 + 国内消费税',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '¥ ${_groupDigits(soFar.toStringAsFixed(0))}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.bold,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            '约 ¥${(perSec / 10000).toStringAsFixed(1)} 万 / 秒',
            style: const TextStyle(color: Colors.white60, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildContributionLayer(
      BuildContext context, double contributedTax, int invoiceCount) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '你的贡献',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            if (invoiceCount == 0)
              Text(
                '还没有发票被看见。\n'
                '去"看见真税"扫一张发票，让你缴纳的税变得可见。',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: Theme.of(context).colorScheme.outline,
                ),
              )
            else ...[
              Text(
                '你让 ¥${contributedTax.toStringAsFixed(2)} 的税负被看见',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '来自 $invoiceCount 张发票的票面真值（本机记录，未上传）',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSourceDisclosure(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.verified_outlined,
                  size: 18, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              Text('数据来源', style: Theme.of(context).textTheme.titleSmall),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '主数字按 ${OfficialTaxDataSource.sourceName} 公布的 '
            '${OfficialTaxDataSource.dataYear} 年数据'
            '（国内增值税 66,672 亿元 + 国内消费税 16,532 亿元 = 83,204 亿元）'
            '随时间比例推导，为公开的官方统计口径加线性时间推导，不是估算。\n\n'
            '${OfficialTaxDataSource.caliberNote}\n\n'
            '来源：${OfficialTaxDataSource.sourceName}'
            '（${OfficialTaxDataSource.sourceUrl}）\n\n'
            '贡献层统计本机记录的间接税合计（增值税 + 消费税 + 附加税）；'
            '全国性用户聚合将在后续版本上线。',
            style: TextStyle(
              fontSize: 12,
              height: 1.6,
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    );
  }

  /// 千位分隔：1234567 -> 1,234,567
  String _groupDigits(String digits) {
    final buffer = StringBuffer();
    var count = 0;
    for (var i = digits.length - 1; i >= 0; i--) {
      buffer.write(digits[i]);
      count++;
      if (count % 3 == 0 && i > 0) buffer.write(',');
    }
    return buffer.toString().split('').reversed.join();
  }
}
