import 'package:flutter/material.dart';

import '../design/app_tokens.dart';
import '../design/ledger_components.dart';
import 'package:provider/provider.dart';

import '../api/salary_tax_calculator.dart';
import '../api/social_insurance_model.dart';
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
  InsuranceIdentity _identity = InsuranceIdentity.employee;
  double _flexBaseTier = 1.0;
  final _flexMedicalRateController = TextEditingController();
  final _residentPensionController = TextEditingController();
  bool _identitySynced = false;

  @override
  void dispose() {
    _grossController.dispose();
    _flexMedicalRateController.dispose();
    _residentPensionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AppViewModel>();
    final result = vm.salaryBreakdown;
    // 首次进入时跟随已保存的身份；用户手动切换后以本地状态为准
    if (!_identitySynced) {
      _identity = vm.insuranceIdentity;
      _identitySynced = true;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('工资透视'), centerTitle: true),
      body: ReadableWidth(
        maxWidth: AppLayout.readableMax,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            _buildPrivacyBadge(context),
            const SizedBox(height: 20),
            _buildIdentitySwitch(context),
            const SizedBox(height: 16),
            if (_identity == InsuranceIdentity.employee) ...[
              _buildInputCard(context),
            ] else if (_identity == InsuranceIdentity.flexibleEmployment) ...[
              _buildFlexibleCard(context, vm),
            ] else ...[
              _buildResidentCard(context, vm),
            ],
            if (_identity == InsuranceIdentity.flexibleEmployment &&
                vm.flexibleBreakdown != null) ...[
              const SizedBox(height: 24),
              _buildFlexibleResult(context, vm.flexibleBreakdown!),
            ],
            if (_identity == InsuranceIdentity.resident &&
                vm.residentBreakdown != null) ...[
              const SizedBox(height: 24),
              _buildResidentResult(context, vm.residentBreakdown!),
            ],
            if (_identity == InsuranceIdentity.employee && result != null) ...[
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

  /// 参保身份切换：单位职工 / 灵活就业 / 城乡居民。
  ///
  /// 三种身份的社保结构完全不同，混用会算出错误的数字：
  /// 灵活就业没有单位配缴，居民身份没有缴费基数概念。
  Widget _buildIdentitySwitch(BuildContext context) {
    return SegmentedButton<InsuranceIdentity>(
      segments: InsuranceIdentity.values
          .map((i) => ButtonSegment(value: i, label: Text(i.label)))
          .toList(),
      selected: {_identity},
      onSelectionChanged: (v) => setState(() => _identity = v.first),
    );
  }

  Widget _buildFlexibleCard(BuildContext context, AppViewModel vm) {
    final cities = CityProfile.builtIn.entries.toList();
    final breakdown = vm.flexibleBreakdown;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '灵活就业：以个人身份参加企业职工基本养老保险，\n'
              '缴费基数在当地社平工资的 60%~300% 之间自选，比例 20%'
              '（8% 进个人账户，12% 进统筹）。没有单位为你缴。',
              style: TextStyle(fontSize: 12, height: 1.5),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _grossController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '月收入（元）',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _cityKey,
              decoration: const InputDecoration(
                labelText: '所在城市（决定社平工资与基数上下限）',
                border: OutlineInputBorder(),
              ),
              items: cities
                  .map((e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value.name),
                      ))
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _cityKey = v);
              },
            ),
            const SizedBox(height: 16),
            Text('缴费基数档位：${(_flexBaseTier * 100).toInt()}% 社平工资'),
            Slider(
              value: _flexBaseTier,
              min: 0.6,
              max: 3.0,
              divisions: 24,
              label: '${(_flexBaseTier * 100).toInt()}%',
              onChanged: (v) => setState(() => _flexBaseTier = v),
            ),
            if (breakdown != null)
              Text(
                '基数 ${breakdown.cappedBase.toStringAsFixed(0)} 元/月'
                '（当地区间 ${breakdown.baseFloor.toStringAsFixed(0)}~'
                '${breakdown.baseCap.toStringAsFixed(0)}）',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _flexMedicalRateController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '职工医保比例（可选，%）',
                border: OutlineInputBorder(),
                helperText: '各地 7%~10% 不等，按当地公布填写；留空则不计医保',
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _calculateFlexible,
              icon: const Icon(Icons.visibility),
              label: const Text('看见我的社保'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResidentCard(BuildContext context, AppViewModel vm) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '城乡居民：居民医保按年定额缴纳'
              '（${ResidentPolicy.current.effectiveYear} 年度个人 '
              '${ResidentPolicy.current.medicalIndividualAnnual.toStringAsFixed(0)} 元，'
              '财政补助 '
              '${ResidentPolicy.current.medicalGovernmentSubsidyAnnual.toStringAsFixed(0)} 元）。\n'
              '居民养老保险按当地公布档次年缴。',
              style: const TextStyle(fontSize: 12, height: 1.5),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _residentPensionController,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: '居民养老保险年缴费（可选，元）',
                border: OutlineInputBorder(),
                helperText: '各地档次不同，按当地公布填写；留空则只计医保',
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _calculateResident,
              icon: const Icon(Icons.visibility),
              label: const Text('看见我的社保'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFlexibleResult(
      BuildContext context, FlexibleEmploymentBreakdown r) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('你的社保缴费', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        _tierCard(
          context,
          title: '个人缴纳（全部由你承担）',
          subtitle: '灵活就业没有单位配缴',
          color: Colors.blue,
          annual: r.annualTotal,
          lines: [
            _line('养老保险缴费（20%）', r.annualPension),
            if (r.medicalRateUsed > 0)
              _line(
                '职工医保（${(r.medicalRateUsed * 100).toStringAsFixed(1)}%）',
                r.annualMedical,
              ),
          ],
        ),
        const SizedBox(height: 12),
        _tierCard(
          context,
          title: '养老保险拆开看',
          subtitle: '个人账户是你的资产，统筹部分交给社会',
          color: Colors.teal,
          annual: r.annualPension,
          lines: [
            _line('个人账户（8%，可继承）', r.annualPersonalAccount),
            _line('统筹基金（12%）', r.annualPooled),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          r.caliberNote,
          style: TextStyle(
            fontSize: 11,
            height: 1.5,
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
      ],
    );
  }

  Widget _buildResidentResult(BuildContext context, ResidentBreakdown r) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('你的社保缴费', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        _tierCard(
          context,
          title: '个人缴纳',
          subtitle: '居民身份按年定额，无单位配缴',
          color: Colors.blue,
          annual: r.annualIndividualTotal,
          lines: [
            if (r.annualPensionContribution > 0)
              _line('居民养老保险', r.annualPensionContribution),
            _line('城乡居民医保', r.annualMedicalContribution),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('国家为你补了多少',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                '医保财政补助 ¥${r.annualGovernmentSubsidy.toStringAsFixed(0)}/年',
                style: const TextStyle(fontSize: 15),
              ),
              const SizedBox(height: 4),
              Text(
                '这部分不由你承担，只作展示。'
                '财政补助占居民医保筹资的 '
                '${(r.policy.subsidyShare * 100).toStringAsFixed(0)}%。',
                style: const TextStyle(fontSize: 11, height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          r.caliberNote,
          style: TextStyle(
            fontSize: 11,
            height: 1.5,
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
      ],
    );
  }

  void _calculateFlexible() {
    final income = double.tryParse(_grossController.text.trim());
    if (income == null || income <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入有效的月收入')),
      );
      return;
    }
    final medicalRaw = _flexMedicalRateController.text.trim();
    double? medicalRate;
    if (medicalRaw.isNotEmpty) {
      final parsed = double.tryParse(medicalRaw);
      if (parsed == null || parsed <= 0 || parsed > 30) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('医保比例请填 0~30 之间的百分数')),
        );
        return;
      }
      medicalRate = parsed / 100;
    }
    context.read<AppViewModel>().saveFlexibleEmploymentInput(
          monthlyIncome: income,
          cityKey: _cityKey,
          baseTier: _flexBaseTier,
          medicalRate: medicalRate,
        );
  }

  void _calculateResident() {
    final raw = _residentPensionController.text.trim();
    final pension = raw.isEmpty ? 0.0 : (double.tryParse(raw) ?? 0);
    if (pension < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('养老保险缴费不能为负数')),
      );
      return;
    }
    context.read<AppViewModel>().saveResidentInput(pensionAnnual: pension);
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
