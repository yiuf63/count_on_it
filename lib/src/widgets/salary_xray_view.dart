import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/salary_tax_calculator.dart';
import '../app_view_model.dart';
import 'share_card.dart';

/// 工资透视：输入税前工资，看见完整的税负光谱。
/// 全部计算在设备本地完成，数据永不离开你的手机。
class SalaryXRayView extends StatefulWidget {
  const SalaryXRayView({super.key});

  @override
  State<SalaryXRayView> createState() => _SalaryXRayViewState();
}

class _SalaryXRayViewState extends State<SalaryXRayView> {
  final _grossController = TextEditingController();
  String _cityKey = 'other';
  double _housingFundRate = 0.12;
  double _specialDeduction = 0;

  @override
  void dispose() {
    _grossController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AppViewModel>();
    final result = vm.salaryBreakdown;

    return Scaffold(
      appBar: AppBar(title: const Text('工资透视'), centerTitle: true),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _buildPrivacyBadge(context),
          const SizedBox(height: 20),
          _buildInputCard(context),
          if (result != null) ...[
            const SizedBox(height: 24),
            _buildSpectrum(context, result),
            const SizedBox(height: 24),
            _buildSummary(context, result),
            const SizedBox(height: 16),
            ShareCardLauncher(
              breakdown: result,
              child: ShareCard(breakdown: result),
            ),
          ],
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildPrivacyBadge(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_outline,
              size: 18,
              color: Theme.of(context).colorScheme.onPrimaryContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '纯本地计算，你的工资数据永不离开这台设备',
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInputCard(BuildContext context) {
    final cities = CityProfile.builtIn.entries.toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _grossController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '税前月收入（元）',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.payments_outlined),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _cityKey,
              decoration: const InputDecoration(
                labelText: '所在城市',
                border: OutlineInputBorder(),
              ),
              items: cities
                  .map((e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value.name),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) {
                  setState(() {
                    _cityKey = v;
                    final city = CityProfile.byKey(v);
                    _housingFundRate = _housingFundRate.clamp(
                        city.minHousingFundRate, city.maxHousingFundRate);
                  });
                }
              },
            ),
            const SizedBox(height: 16),
            Text('公积金缴存比例（个人 = 单位）：${(_housingFundRate * 100).toInt()}%'),
            Slider(
              value: _housingFundRate,
              min: CityProfile.byKey(_cityKey).minHousingFundRate,
              max: CityProfile.byKey(_cityKey).maxHousingFundRate,
              divisions: ((CityProfile.byKey(_cityKey).maxHousingFundRate -
                          CityProfile.byKey(_cityKey).minHousingFundRate) *
                      100)
                  .round(),
              onChanged: (v) => setState(() => _housingFundRate = v),
            ),
            TextField(
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '每月专项附加扣除（可选，元）',
                border: OutlineInputBorder(),
                helperText: '子女教育、住房贷款利息、赡养老人等',
              ),
              onChanged: (v) =>
                  setState(() => _specialDeduction = double.tryParse(v) ?? 0),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _calculate,
              icon: const Icon(Icons.visibility),
              label: const Text('看见完整的它'),
            ),
          ],
        ),
      ),
    );
  }

  void _calculate() {
    final gross = double.tryParse(_grossController.text.trim());
    if (gross == null || gross <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入有效的税前月收入')),
      );
      return;
    }
    context.read<AppViewModel>().saveSalaryInput(SalaryTaxInput(
          monthlyGross: gross,
          city: CityProfile.byKey(_cityKey),
          housingFundRate: _housingFundRate,
          monthlySpecialAdditionalDeduction: _specialDeduction,
        ));
  }

  Widget _buildSpectrum(BuildContext context, SalaryTaxBreakdown r) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('你的税负光谱', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          '税前月薪 ¥${r.input.monthlyGross.toStringAsFixed(0)} · ${r.input.city.name}',
          style: TextStyle(color: Theme.of(context).colorScheme.outline),
        ),
        const SizedBox(height: 16),
        _tierCard(
          context,
          title: '第一层 · 确定的税',
          subtitle: '个人所得税，国家累进公式',
          color: Colors.deepOrange,
          annual: r.annualPersonalIncomeTax,
          lines: [
            _line('个人所得税', r.annualPersonalIncomeTax),
          ],
        ),
        const SizedBox(height: 12),
        _tierCard(
          context,
          title: '第二层 · 强制缴纳',
          subtitle: '从你的工资里扣走，公积金可提取',
          color: Colors.blue,
          annual: r.annualPersonalContributions,
          lines: [
            _line(r.pensionPersonal.label, r.pensionPersonal.annual),
            _line(r.medicalPersonal.label, r.medicalPersonal.annual),
            _line(r.unemploymentPersonal.label, r.unemploymentPersonal.annual),
            _line(r.housingFundPersonal.label, r.housingFundPersonal.annual),
          ],
        ),
        const SizedBox(height: 12),
        _tierCard(
          context,
          title: '第三层 · 隐藏层',
          subtitle: '单位为你缴纳，从未到过你手里',
          color: Colors.purple,
          annual: r.annualEmployerContributions,
          highlight: true,
          lines: [
            _line(r.pensionEmployer.label, r.pensionEmployer.annual),
            _line(r.medicalEmployer.label, r.medicalEmployer.annual),
            _line(r.unemploymentEmployer.label, r.unemploymentEmployer.annual),
            _line(r.workInjuryEmployer.label, r.workInjuryEmployer.annual),
            _line(r.housingFundEmployer.label, r.housingFundEmployer.annual),
          ],
        ),
      ],
    );
  }

  (String, double) _line(String label, double annual) => (label, annual);

  Widget _tierCard(
    BuildContext context, {
    required String title,
    required String subtitle,
    required Color color,
    required double annual,
    required List<(String, double)> lines,
    bool highlight = false,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: highlight
            ? color.withValues(alpha: 0.10)
            : Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
        border: highlight ? Border.all(color: color, width: 1.5) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 15)),
                    Text(
                      subtitle,
                      style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.outline),
                    ),
                  ],
                ),
              ),
              Text(
                '¥${annual.toStringAsFixed(0)}/年',
                style: TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 18, color: color),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final (label, v) in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 13,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.8))),
                  ),
                  Text('¥${v.toStringAsFixed(0)}',
                      style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSummary(BuildContext context, SalaryTaxBreakdown r) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _summaryRow(context, '你的真实劳动报酬（年）',
                '¥${r.annualTrueCompensation.toStringAsFixed(0)}',
                bold: true),
            _summaryRow(context, '年度总负担（税 + 所有缴纳）',
                '¥${r.annualTotalBurden.toStringAsFixed(0)}'),
            _summaryRow(context, '综合负担率',
                '${(r.burdenRate * 100).toStringAsFixed(1)}%'),
            _summaryRow(
                context, '月到手工资', '¥${r.monthlyNet.toStringAsFixed(0)}'),
            const Divider(height: 24),
            Center(
              child: Text(
                '税收自由日：${r.taxFreedomDayOfYear} 天后，你才开始为自己挣钱',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '费率为各地公开口径，具体以当地实际为准',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.outline,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _summaryRow(BuildContext context, String label, String value,
      {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 14)),
          Text(
            value,
            style: TextStyle(
              fontSize: bold ? 18 : 14,
              fontWeight: bold ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
