import 'package:flutter/material.dart';
import 'package:count_on_it/src/api/vat_calculator.dart';

import 'package:url_launcher/url_launcher.dart';

class VATDetailsView extends StatelessWidget {
  final VATResult result;

  const VATDetailsView({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('计算逻辑溯源'),
        centerTitle: true,
      ),
      body: Hero(
        tag: 'vat_card',
        child: Material(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSectionTitle(context, '计算公式'),
                _buildFormulaCard(context),
                const SizedBox(height: 32),
                _buildSectionTitle(context, '计算过程'),
                _buildStepByStep(context),
                const SizedBox(height: 32),
                _buildSectionTitle(context, '政策依据'),
                _buildPolicyInfo(context),
                const SizedBox(height: 32),
                _buildSectionTitle(context, '什么是价外税？'),
                _buildEducationalContent(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionTitle(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.primary,
            ),
      ),
    );
  }

  Widget _buildFormulaCard(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          const Text(
            '增值税额 = 价税合计 / (1 + 税率) × 税率',
            style: TextStyle(
                fontSize: 16,
                fontFamily: 'Courier',
                fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            '不含税金额 = 价税合计 - 增值税额',
            style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildStepByStep(BuildContext context) {
    final taxPercent = (result.rate * 100).toInt();
    return Column(
      children: [
        _buildStepItem(
            context, '1. 确定总价', '¥ ${result.totalAmount.toStringAsFixed(2)}'),
        _buildStepItem(context, '2. 确定税率', '$taxPercent%'),
        _buildStepItem(
            context, '3. 计算税额', '¥ ${result.vatAmount.toStringAsFixed(2)}',
            isHighlight: true),
        _buildStepItem(
            context, '4. 剥离税款', '¥ ${result.netAmount.toStringAsFixed(2)}'),
      ],
    );
  }

  Widget _buildStepItem(BuildContext context, String label, String value,
      {bool isHighlight = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label),
          Text(
            value,
            style: TextStyle(
              fontWeight: isHighlight ? FontWeight.bold : FontWeight.normal,
              color: isHighlight ? Theme.of(context).colorScheme.primary : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPolicyInfo(BuildContext context) {
    String policy = '';
    if (result.rate == 0.13) {
      policy = '适用于销售货物、劳务、有形动产租赁服务等。依据：财税〔2019〕39号。';
    } else if (result.rate == 0.09) {
      policy = '适用于销售交通运输、邮政、基础电信、建筑、不动产租赁服务等。依据：财税〔2019〕39号。';
    } else if (result.rate == 0.06) {
      policy = '适用于销售无形资产、金融服务、现代服务、生活服务等。依据：财税〔2016〕36号。';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          policy,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (result.legalUri != null && result.legalUri!.isNotEmpty) ...[
          const SizedBox(height: 12),
          InkWell(
            onTap: () => launchUrl(Uri.parse(result.legalUri!)),
            child: Text(
              '查看官方公告原文 >',
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildEducationalContent(BuildContext context) {
    return const Text(
      '增值税是一种流转税，它含在商品的价格中由消费者最终承担。虽然你在购物时只支付了一个价格，但其中一部分会作为税款流向国库，用于教育、医疗、基础设施等公共事业。',
      style: TextStyle(height: 1.6),
    );
  }
}
