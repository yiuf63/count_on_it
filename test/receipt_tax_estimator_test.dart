import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/policy_model.dart';
import 'package:count_on_it/src/api/receipt_tax_estimator.dart';
import 'package:count_on_it/src/api/tax_knowledge_base.dart';

// 测试用知识库：故意只放几条**自造**品类，不依赖仓库里正在被
// 另一位协作者修改的 taxi 9% / utility 三条 / 小规模 1% 等具体条目，
// 避免交叉冲突。品类 id 与名称都带 "测试" 前缀。
TaxCategory _category({
  required String id,
  required String name,
  required List<String> keywords,
  required double vatRate,
  ConsumptionTaxConfig? consumptionTax,
  String legalBasis = '测试口径',
}) {
  return TaxCategory(
    id: id,
    name: name,
    keywords: keywords,
    examples: const [],
    vatRate: vatRate,
    consumptionTax: consumptionTax,
    legalBasis: legalBasis,
  );
}

TaxKnowledgeBase _fixtureKnowledgeBase() {
  return TaxKnowledgeBase(
    categories: [
      _category(
        id: 'test_snack',
        name: '测试零食',
        keywords: ['薯片', '测试零食'],
        vatRate: 0.13,
      ),
      _category(
        id: 'test_milk',
        name: '测试鲜奶',
        keywords: ['鲜奶', '测试鲜奶'],
        vatRate: 0.09,
      ),
      _category(
        id: 'test_meal',
        name: '测试餐饮',
        keywords: ['测试餐厅', '测试套餐'],
        vatRate: 0.06,
      ),
      _category(
        id: 'test_baijiu',
        name: '测试白酒',
        keywords: ['白酒', '测试白酒'],
        vatRate: 0.13,
        legalBasis: '测试口径：白酒复合计征（20% 从价 + 从量）',
        consumptionTax: ConsumptionTaxConfig(
          type: ConsumptionTaxType.composite,
          compositeRate: 0.20,
          compositeAmountPerUnit: 1.0,
          unit: '500ml',
        ),
      ),
      _category(
        id: 'test_cosmetics',
        name: '测试高档化妆品',
        keywords: ['口红', '测试化妆品'],
        vatRate: 0.13,
        legalBasis: '测试口径：高档化妆品从价 15%',
        consumptionTax: ConsumptionTaxConfig(
          type: ConsumptionTaxType.adValorem,
          rate: 0.15,
        ),
      ),
      _category(
        id: 'test_fuel',
        name: '测试汽油',
        keywords: ['汽油', '测试汽油'],
        vatRate: 0.13,
        legalBasis: '测试口径：汽油从量计征 1.52 元/升',
        consumptionTax: ConsumptionTaxConfig(
          type: ConsumptionTaxType.specific,
          amountPerUnit: 1.52,
          unit: 'liter',
        ),
      ),
    ],
  );
}

ReceiptTaxEstimator _estimator() =>
    ReceiptTaxEstimator(knowledgeBase: _fixtureKnowledgeBase());

/// 法定假说集合里增值税率为 [vatRate] 且无从价消费税的那一条。
RateHypothesis _standard(double vatRate) {
  final basisPoints = (vatRate * 10000).round();
  return LegalRateHypotheses.standard.firstWhere(
    (h) => h.vatBasisPoints == basisPoints && h.consumptionTaxBasisPoints == 0,
  );
}

double _probabilityOf(LineEstimate estimate, RateHypothesis hypothesis) {
  for (final entry in estimate.posterior.entries) {
    if (entry.key == hypothesis) return entry.value;
  }
  return 0;
}

/// 构造符合「单税率 6%」的真实发票：税额 = 价税合计 − 价税合计/1.06。
List<MerchantInvoice> _sixPercentInvoices(int count) {
  return List.generate(count, (index) {
    final total = 1060 + index; // 10.60 元起，逐张差 1 分
    final net = (2 * total * 100 + 106) ~/ (2 * 106); // 四舍五入到分
    return MerchantInvoice(totalCents: total, taxCents: total - net);
  });
}

void main() {
  // -------------------------------------------------------------------------
  // 1. L0 票面印刷 → 单点后验，区间宽度 0，confidence 1.0
  // -------------------------------------------------------------------------
  group('L0 票面印刷', () {
    test('票面印 13%：后验退化到单点，区间宽度 0，confidence 1.0', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '可乐', amountCents: 1130),
            ReceiptLine(name: '矿泉水', amountCents: 226),
          ],
          printedTotalCents: 1356,
          printedVatRate: 0.13,
        ),
      );

      expect(estimate.insufficient, isFalse);
      expect(estimate.strongestEvidence, EstimateEvidence.facePrintedRate);
      expect(estimate.intervalLowCents, estimate.totalTaxCents);
      expect(estimate.intervalHighCents, estimate.totalTaxCents);
      expect(estimate.intervalWidthCents, 0);
      expect(estimate.confidence, 1.0);
      for (final line in estimate.lines) {
        expect(line.posterior.length, 1);
        expect(line.mode.vatBasisPoints, 1300);
        expect(line.confidence, 1.0);
        expect(line.intervalWidthCents, 0);
        expect(
          line.expectedTaxCents,
          line.mostLikelyTaxCents,
          reason: '单点后验时期望值必须等于最可能值',
        );
      }
      // 票面 13%：1130 分的不含税价 = 1000 分，税 130 分；226 分 → 税 26 分。
      expect(estimate.lines.first.expectedTaxCents, 130);
      expect(estimate.totalTaxCents, 130 + 26);
      expect(estimate.partial, isFalse);
    });

    test('票面印 6% 服务：税额 = P − P/1.06，全程整数分', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '测试套餐', amountCents: 1060)],
          printedVatRate: 0.06,
        ),
      );
      expect(estimate.lines.single.expectedTaxCents, 60);
      expect(estimate.intervalWidthCents, 0);
      expect(estimate.confidence, 1.0);
    });

    test('票面税率与品类档冲突时不崩、不返回空后验（以票面为准）', () {
      // 品名匹配到零食 13%，但票面印 9%：L0 优先，且必须是单点后验。
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '乐事薯片', amountCents: 1090)],
          printedTotalCents: 1090,
          printedVatRate: 0.09,
        ),
      );
      expect(estimate.lines.single.posterior, isNotEmpty);
      expect(estimate.lines.single.posterior.length, 1);
      expect(estimate.lines.single.posterior.keys.single.vatBasisPoints, 900);
      expect(estimate.intervalWidthCents, 0);
      expect(estimate.confidence, 1.0);
    });

    test('票面只印 13%、品类含从价消费税时区间如实非 0（不硬装确定）', () {
      // 白酒：13% 增值税 + 20% 从价消费税（联立求解）。票面只印了增值税率，
      // 无法据此判断消费税负，因此区间必须非 0 —— 这是诚实而非缺陷。
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '测试白酒 500ml', amountCents: 1060)],
          printedVatRate: 0.13,
        ),
      );
      expect(estimate.strongestEvidence, EstimateEvidence.facePrintedRate);
      expect(estimate.intervalWidthCents, greaterThan(0));
      // 无论后验怎么分，增值税档必须锁定在票面的 13%。
      for (final hypothesis in estimate.lines.single.posterior.keys) {
        expect(hypothesis.vatBasisPoints, 1300);
      }
      expect(estimate.lines.single.mode.consumptionTaxBasisPoints, 2000);
      expect(estimate.partial, isTrue);
    });
  });

  // -------------------------------------------------------------------------
  // 2. L2 单一品类 → 后验集中在对应档位
  // -------------------------------------------------------------------------
  group('L2 品类先验', () {
    test('零食（13%）单行：后验集中在 13% 档，95% 区间宽度 0', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '乐事薯片', amountCents: 1130)],
          printedTotalCents: 1130,
        ),
      );

      final line = estimate.lines.single;
      expect(estimate.insufficient, isFalse);
      expect(estimate.strongestEvidence, EstimateEvidence.categoryPrior);
      expect(line.mode, _standard(0.13));
      expect(_probabilityOf(line, _standard(0.13)), greaterThan(0.95));
      expect(line.intervalWidthCents, 0);
      expect(line.intervalLowCents, 130);
      expect(line.basis, contains('测试零食'));
      expect(line.basis, contains('测试口径'));
      // 期望值会被 3% 的低概率档位轻微拉低，但「最可能」必须是 130 分。
      expect(line.mostLikelyTaxCents, 130);
      expect(line.expectedTaxCents, lessThanOrEqualTo(130));
      expect(line.expectedTaxCents, greaterThanOrEqualTo(120));
    });

    test('餐饮服务（6%）单行：后验集中在 6% 档', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '测试餐厅午餐', amountCents: 53)],
          printedTotalCents: 53,
        ),
      );
      final line = estimate.lines.single;
      expect(line.mode, _standard(0.06));
      expect(_probabilityOf(line, _standard(0.06)), greaterThan(0.9));
      expect(line.mostLikelyTaxCents, 3); // 53/1.06 = 50，税 3 分
    });

    test('未匹配品类时不编税率：后验分散则返回 insufficient', () {
      // "神秘商品 A" 匹配不到任何品类，也没有商户证据、没有尾数信号，
      // 只剩纳税人类型先验 → 后验过散，必须拒绝出数。
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '神秘商品 A', amountCents: 4321)],
          printedTotalCents: 4321,
        ),
      );
      expect(estimate.insufficient, isTrue);
      expect(estimate.confidence, lessThan(0.4));
      expect(estimate.strongestEvidence, EstimateEvidence.taxpayerTypePrior);
      expect(estimate.displayText, contains('证据不足'));
      expect(estimate.intervalWidthCents, greaterThan(100));
    });

    test('匹配规则表：最长关键词命中优先，未知品名返回空', () {
      final estimator = _estimator();
      expect(
        estimator.matchCategories('测试餐厅套餐').single.id,
        'test_meal',
      );
      // "测试白酒" 比 "白酒" 长，仍应命中同一条。
      expect(
        estimator.matchCategories('测试白酒 500ml').single.id,
        'test_baijiu',
      );
      expect(estimator.matchCategories('神秘商品'), isEmpty);
      expect(estimator.matchCategories(''), isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  // 3. L1 商户实测：1 张即证据，≥10 张标"实测"，多品类降级
  // -------------------------------------------------------------------------
  group('L1 商户实测', () {
    test('1 张发票即算证据，后验收窄，依据标记为商户观测', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '神秘商品 B', amountCents: 1060)],
          printedTotalCents: 1060,
          merchantName: '某便利店',
          merchantEvidence: MerchantRateEvidence(
            merchantName: '某便利店',
            invoices: const [
              MerchantInvoice(totalCents: 1060, taxCents: 60),
            ],
          ),
        ),
      );

      final line = estimate.lines.single;
      expect(estimate.strongestEvidence, EstimateEvidence.merchantObserved);
      expect(line.mode, _standard(0.06));
      expect(estimate.insufficient, isFalse);
      expect(estimate.confidence, greaterThan(0.9));
      expect(estimate.notes.any((n) => n.contains('有效税率')), isTrue);
      expect(estimate.displayText, contains('商户观测税率'));
    });

    test('≥10 张一致发票标记为"实测"，证据强度升级', () {
      final invoices = _sixPercentInvoices(10);
      final evidence = MerchantRateEvidence(
        merchantName: '连锁便利店',
        invoices: invoices,
      );
      expect(evidence.isMeasured, isTrue);
      expect(evidence.hasRateDispersion, isFalse);

      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '神秘商品 C', amountCents: 1060)],
          printedTotalCents: 1060,
          merchantName: '连锁便利店',
          merchantEvidence: evidence,
        ),
      );

      expect(estimate.strongestEvidence, EstimateEvidence.merchantMeasured);
      expect(estimate.notes.any((n) => n.contains('实测')), isTrue);
      expect(estimate.lines.single.mode, _standard(0.06));
      expect(estimate.insufficient, isFalse);
      // 证据可累积：相对「完全无商户证据」的基线，10 张发票必须
      // 显著抬高 6% 档、压低 13% 档（后者更符合 8.7% 不成立）。
      final baseline = _estimator().estimate(
        const ReceiptInput(
          lines: [ReceiptLine(name: '神秘商品 C', amountCents: 1060)],
          printedTotalCents: 1060,
        ),
      );
      expect(
        _probabilityOf(estimate.lines.single, _standard(0.06)),
        greaterThan(_probabilityOf(baseline.lines.single, _standard(0.06))),
      );
      expect(
        _probabilityOf(estimate.lines.single, _standard(0.13)),
        lessThan(_probabilityOf(baseline.lines.single, _standard(0.13))),
      );
      expect(estimate.confidence, greaterThan(baseline.confidence));
    });

    test('多品类商户（发票税率不一致）降级为弱先验，不硬套混合率', () {
      final mixed = MerchantRateEvidence(
        merchantName: '百货商场',
        invoices: const [
          MerchantInvoice(totalCents: 1130, taxCents: 130),
          MerchantInvoice(totalCents: 1060, taxCents: 60),
        ],
      );
      expect(mixed.hasRateDispersion, isTrue);

      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '乐事薯片', amountCents: 1130)],
          printedTotalCents: 1130,
          merchantName: '百货商场',
          merchantEvidence: mixed,
        ),
      );

      // 即便商户混合率 ≈ 8.7%，品类先验（零食 13%）仍然主导。
      expect(estimate.lines.single.mode, _standard(0.13));
      expect(estimate.notes.any((n) => n.contains('降级')), isTrue);
      expect(estimate.notes.any((n) => n.contains('带宽已放宽')), isTrue);
    });

    test('小票行项跨多个税率档时，商户实测率同样降级', () {
      final evidence = MerchantRateEvidence(
        merchantName: '便利店',
        invoices: _sixPercentInvoices(12), // 收银台混合了 6% 服务
      );
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '乐事薯片', amountCents: 1130),
            ReceiptLine(name: '测试鲜奶', amountCents: 1090),
          ],
          printedTotalCents: 2220,
          merchantName: '便利店',
          merchantEvidence: evidence,
        ),
      );
      expect(
        estimate.notes.any((n) => n.contains('行项指向多个税率档')),
        isTrue,
      );
      expect(estimate.lines.first.mode, _standard(0.13));
      expect(estimate.lines.last.mode, _standard(0.09));
    });
  });

  // -------------------------------------------------------------------------
  // 4. 混合品类（便利店：零食 13% + 鲜奶 9%）
  // -------------------------------------------------------------------------
  group('混合品类', () {
    test('零食 13% + 鲜奶 9%：期望值不等于任一单税率结果', () {
      const snackCents = 1130; // 薯片
      const milkCents = 1090; // 鲜奶

      final mixed = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '乐事薯片', amountCents: snackCents),
            ReceiptLine(name: '测试鲜奶', amountCents: milkCents),
          ],
          printedTotalCents: snackCents + milkCents,
        ),
      );
      final snackOnly = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '乐事薯片', amountCents: snackCents)],
          printedTotalCents: snackCents,
        ),
      );
      final milkOnly = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '测试鲜奶', amountCents: milkCents)],
          printedTotalCents: milkCents,
        ),
      );

      expect(mixed.lines.length, 2);
      expect(mixed.lines[0].mode, _standard(0.13));
      expect(mixed.lines[1].mode, _standard(0.09));

      // 期望值 = 两行期望之和，且不等于任何一张单税率小票的结果。
      expect(
        mixed.totalTaxCents,
        mixed.lines[0].expectedTaxCents + mixed.lines[1].expectedTaxCents,
      );
      expect(mixed.totalTaxCents, isNot(snackOnly.totalTaxCents));
      expect(mixed.totalTaxCents, isNot(milkOnly.totalTaxCents));
      expect(mixed.totalTaxCents, greaterThan(milkOnly.totalTaxCents));
      expect(
        mixed.totalTaxCents,
        lessThanOrEqualTo(snackOnly.totalTaxCents + milkOnly.totalTaxCents),
      );
      // 13% 行的税额必须明显高于 9% 行（同金额下）。
      expect(
        mixed.lines[0].mostLikelyTaxCents,
        greaterThan(mixed.lines[1].mostLikelyTaxCents),
      );
      expect(mixed.strongestEvidence, EstimateEvidence.categoryPrior);
    });

    test('整票区间由逐行分布卷积得到（单点分布卷积仍为单点）', () {
      final mixed = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '乐事薯片', amountCents: 1130),
            ReceiptLine(name: '测试鲜奶', amountCents: 1090),
          ],
          printedTotalCents: 2220,
        ),
      );
      expect(mixed.intervalWidthCents, 0);
      expect(mixed.confidence, greaterThan(0.9));
      expect(mixed.totalTaxCents, mixed.lines[0].expectedTaxCents + 90);
      expect(mixed.mostLikelyTotalTaxCents, 130 + 90);
    });
  });

  // -------------------------------------------------------------------------
  // 5. 票面自校验 / 对账失败
  // -------------------------------------------------------------------------
  group('票面自校验', () {
    test('行项之和与票面合计差 1 分以内 → 视为对得上', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '乐事薯片', amountCents: 500),
            ReceiptLine(name: '乐事薯片', amountCents: 500),
          ],
          printedTotalCents: 1001, // 差 1 分
        ),
      );
      expect(estimate.reconciled, isTrue);
      expect(estimate.notes.any((n) => n.contains('放弃逐行估算')), isFalse);
      expect(estimate.lines.length, 2);
    });

    test('行项与合计差 200 分 → 对账失败进 notes，且不输出精确值', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '乐事薯片', amountCents: 500),
            ReceiptLine(name: '测试鲜奶', amountCents: 500),
          ],
          printedTotalCents: 1200, // 差 200 分
        ),
      );

      expect(estimate.reconciled, isFalse);
      expect(estimate.notes.any((n) => n.contains('超过 1 分容差')), isTrue);
      expect(estimate.isPrecise, isFalse);
      expect(estimate.insufficient, isTrue, reason: '放宽后后验必须变散，从而拒绝出数');
      // 放宽为整票单一税率后，逐行归属被放弃。
      expect(estimate.lines.length, 1);
      expect(estimate.lines.single.line.name, contains('整票'));
      expect(estimate.totalAmountCents, 1200);
      expect(estimate.displayText, contains('证据不足'));
    });

    test('票面 不含税+税额 != 合计 时不采信票面税额', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '乐事薯片', amountCents: 1130)],
          printedTotalCents: 1130,
          printedNetCents: 1000,
          printedTaxCents: 200, // 1000 + 200 != 1130
        ),
      );

      expect(estimate.notes.any((n) => n.contains('票面自校验失败')), isTrue);
      expect(
          estimate.strongestEvidence, isNot(EstimateEvidence.facePrintedTax));
      // 退回品类先验：13% 档，且票面税额没有被直接采信。
      expect(estimate.lines.single.mode, _standard(0.13));
    });

    test('票面 不含税+税额 == 合计 → 采信票面税额，区间宽度 0、confidence 1', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '乐事薯片', amountCents: 1000),
            ReceiptLine(name: '测试鲜奶', amountCents: 130),
          ],
          printedTotalCents: 1130,
          printedNetCents: 1000,
          printedTaxCents: 130,
        ),
      );

      expect(estimate.strongestEvidence, EstimateEvidence.facePrintedTax);
      expect(estimate.totalTaxCents, 130);
      expect(estimate.intervalWidthCents, 0);
      expect(estimate.confidence, 1.0);
      expect(estimate.lines.length, 2);
      expect(estimate.notes.any((n) => n.contains('票面自校验')), isTrue);
    });

    test('票面税额可被行项组合解释时，分配搜索替换逐行后验', () {
      // 两行都匹配零食（13%），但票面税额 120 分恰好等于两行各按 6% 计。
      // 分配搜索命中（误差 0）→ 用该分配替换逐行分类结果，confidence 提升。
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '乐事薯片', amountCents: 1060),
            ReceiptLine(name: '乐事薯片', amountCents: 1060),
          ],
          printedTotalCents: 2120,
          printedNetCents: 2000,
          printedTaxCents: 120,
        ),
      );

      expect(estimate.totalTaxCents, 120);
      expect(estimate.intervalWidthCents, 0);
      expect(estimate.confidence, 1.0);
      expect(estimate.notes.any((n) => n.contains('票面税额对齐')), isTrue);
      for (final line in estimate.lines) {
        expect(line.posterior.length, 1);
        expect(line.expectedTaxCents, 60);
        expect(line.mode, _standard(0.06));
        expect(line.basis, contains('票面税额分配搜索'));
      }
    });

    test('票面税额无法由任何行项组合解释时诚实降级', () {
      // 两个 1060 分行，离散假说下可能的税额组合最大 122×2=244，
      // 不可能凑出 300 → 搜索失败，逐行保留分层后验。
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '乐事薯片', amountCents: 1060),
            ReceiptLine(name: '乐事薯片', amountCents: 1060),
          ],
          printedTotalCents: 2120,
          printedNetCents: 1820,
          printedTaxCents: 300,
        ),
      );

      expect(estimate.totalTaxCents, 300); // 整票仍以票面为准
      expect(estimate.intervalWidthCents, 0);
      expect(
        estimate.notes.any((n) => n.contains('无法由行项税率组合解释')),
        isTrue,
      );
      // 逐行后验退回品类先验（13%），而不是被强行掰到 300 分。
      for (final line in estimate.lines) {
        expect(line.mode, _standard(0.13));
      }
    });
  });

  // -------------------------------------------------------------------------
  // 6. 消费税联立：白酒（从价 20% + 从量）
  // -------------------------------------------------------------------------
  group('消费税联立', () {
    test('白酒 13% + 从价 20%：N = P/(1+0.13+0.20)，且标 partial', () {
      const amountCents = 13300;
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '测试白酒 53 度 500ml', amountCents: amountCents),
          ],
          printedTotalCents: amountCents,
        ),
      );

      expect(estimate.partial, isTrue);
      expect(estimate.lines.single.partial, isTrue);
      expect(estimate.notes.any((n) => n.contains('从量')), isTrue);

      final baijiu = estimate.lines.single.posterior.keys.firstWhere(
        (h) => h.vatBasisPoints == 1300 && h.consumptionTaxBasisPoints == 2000,
      );
      expect(baijiu.legalBasis, contains('白酒'));

      // N = 13300 / 1.33 = 10000 分；VAT = 1300；CT = 2000。
      expect(baijiu.netCentsFor(amountCents), 10000);
      expect(baijiu.vatCentsFor(amountCents), 1300);
      expect(baijiu.consumptionTaxCentsFor(amountCents), 2000);
      expect(baijiu.taxCentsFor(amountCents), 3300);
      expect(baijiu.inclusiveTaxShare, closeTo(3300 / 13300, 1e-12));
      // 若漏算消费税（同增值税档无消费税），税负只有 1530 分。
      expect(baijiu.withoutConsumptionTax().taxCentsFor(amountCents), 1530);

      expect(estimate.lines.single.mode, baijiu);
      expect(estimate.totalTaxCents, greaterThan(1530));
    });

    test('化妆品从价 15%：N = P/(1+0.13+0.15)，不标 partial', () {
      const amountCents = 12800;
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '测试化妆品 口红', amountCents: amountCents),
          ],
          printedTotalCents: amountCents,
        ),
      );

      final hypothesis = estimate.lines.single.posterior.keys.firstWhere(
        (h) => h.vatBasisPoints == 1300 && h.consumptionTaxBasisPoints == 1500,
      );
      // N = 12800 / 1.28 = 10000 分
      expect(hypothesis.netCentsFor(amountCents), 10000);
      expect(hypothesis.consumptionTaxCentsFor(amountCents), 1500);
      expect(hypothesis.taxCentsFor(amountCents), 2800);
      expect(estimate.lines.single.mode, hypothesis);
      // 从价计征不需要数量 → 不算 partial。
      expect(estimate.partial, isFalse);
    });

    test('从量计征（汽油）缺少数量单位：不得凭空造出消费税金额', () {
      const amountCents = 11300;
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '测试汽油 92#', amountCents: amountCents),
          ],
          printedTotalCents: amountCents,
        ),
      );
      expect(estimate.partial, isTrue);
      expect(estimate.notes.any((n) => n.contains('partial')), isTrue);
      for (final hypothesis in estimate.lines.single.posterior.keys) {
        expect(hypothesis.consumptionTaxBasisPoints, 0);
      }
      expect(
        estimate.lines.single.expectedConsumptionTaxCents,
        0,
        reason: '从量消费税没有数量就只能是 0，不能估算',
      );
    });
  });

  // -------------------------------------------------------------------------
  // 7. 金额全程整数分：无浮点漂移
  // -------------------------------------------------------------------------
  group('金额全程整数分', () {
    test('0.1 + 0.2 场景：10 分 + 20 分 精确等于 30 分', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '乐事薯片', amountCents: 10),
            ReceiptLine(name: '乐事薯片', amountCents: 20),
          ],
          printedTotalCents: 30,
        ),
      );

      expect(estimate.reconciled, isTrue);
      expect(estimate.totalAmountCents, 30);
      // 用 double 算 0.1 + 0.2 == 0.3 为 false；整数分必须严格相等。
      expect(0.1 + 0.2 == 0.3, isFalse);
      expect(
        estimate.lines[0].line.amountCents + estimate.lines[1].line.amountCents,
        30,
      );
    });

    test('100 行 × 10 分 = 1000 分，整票金额与税额都是整数分', () {
      final lines = List.generate(
        100,
        (_) => const ReceiptLine(name: '乐事薯片', amountCents: 10),
      );
      final estimate = _estimator().estimate(
        ReceiptInput(lines: lines, printedTotalCents: 1000),
      );
      expect(estimate.reconciled, isTrue);
      expect(estimate.totalAmountCents, 1000);
      expect(
        estimate.totalTaxCents,
        estimate.lines.fold<int>(0, (sum, line) => sum + line.expectedTaxCents),
      );
      // 整票税额必须是 0..1000 之间的整数分，且不是浮点近似。
      expect(estimate.totalTaxCents, isA<int>());
      expect(estimate.totalTaxCents, greaterThanOrEqualTo(0));
      expect(estimate.totalTaxCents, lessThanOrEqualTo(1000));
    });

    test('分段四舍五入保持 net + tax == P（无 ±1 分漂移）', () {
      for (final hypothesis in LegalRateHypotheses.standard) {
        for (var cents = 1; cents <= 2000; cents++) {
          final net = hypothesis.netCentsFor(cents);
          final tax = hypothesis.taxCentsFor(cents);
          expect(
            net + tax,
            cents,
            reason: '${hypothesis.label} 在 $cents 分处 net+tax 漂移',
          );
          expect(net, greaterThanOrEqualTo(0));
          expect(tax, greaterThanOrEqualTo(0));
          expect(net, lessThanOrEqualTo(cents));
        }
      }
    });

    test('含消费税假说同样保持 net + tax == P（13% + 20%）', () {
      final baijiu = RateHypothesis(
        vatBasisPoints: 1300,
        consumptionTaxBasisPoints: 2000,
        label: '测试 13%+20%',
      );
      for (var cents = 1; cents <= 5000; cents++) {
        expect(baijiu.netCentsFor(cents) + baijiu.taxCentsFor(cents), cents);
      }
    });

    test('假说相等性只由税率决定（同税率不同标签不可重复计入熵）', () {
      final a = RateHypothesis(vatBasisPoints: 1300, label: 'A');
      final b = RateHypothesis(vatBasisPoints: 1300, label: 'B');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });
  });

  // -------------------------------------------------------------------------
  // 8. 输出语义
  // -------------------------------------------------------------------------
  group('输出语义', () {
    test('期望值落在 95% 区间内，且「最可能」取后验众数', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '测试鲜奶', amountCents: 1090)],
          printedTotalCents: 1090,
        ),
      );
      final line = estimate.lines.single;
      expect(
          line.expectedTaxCents, greaterThanOrEqualTo(line.intervalLowCents));
      expect(
        line.expectedTaxCents,
        lessThanOrEqualTo(line.intervalHighCents),
      );
      expect(line.mostLikelyTaxCents, line.intervalLowCents);
      expect(line.mostLikelyTaxCents, 90); // 1090/1.09 = 1000，税 90 分
    });

    test('displayText 模板：区间为 0 时精确表述，宽于 1 元时标注"估算"', () {
      final precise = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '乐事薯片', amountCents: 1130)],
          printedTotalCents: 1130,
          printedVatRate: 0.13,
        ),
      );
      expect(precise.displayText, contains('¥1.30'));
      expect(precise.displayText, contains('依据'));
      expect(precise.displayText, isNot(contains('估算')));

      final wide = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '测试白酒 500ml', amountCents: 13300),
          ],
          printedTotalCents: 13300,
        ),
      );
      expect(wide.intervalWidthCents, greaterThan(100));
      expect(wide.displayText, contains('估算'));
      expect(wide.displayText, contains('区间'));
    });

    test('空小票 / 零金额 → insufficient，不编数字', () {
      final empty = _estimator().estimate(const ReceiptInput(lines: []));
      expect(empty.insufficient, isTrue);
      expect(empty.lines, isEmpty);
      expect(empty.totalTaxCents, 0);

      final zero = _estimator().estimate(
        const ReceiptInput(
          lines: [ReceiptLine(name: '乐事薯片', amountCents: 0)],
        ),
      );
      expect(zero.insufficient, isTrue);
      expect(zero.totalTaxCents, 0);
    });

    test('确定性：同样输入两次得到完全相同的输出', () {
      final input = ReceiptInput(
        lines: const [
          ReceiptLine(name: '乐事薯片', amountCents: 1130),
          ReceiptLine(name: '测试鲜奶', amountCents: 1090),
          ReceiptLine(name: '测试餐厅套餐', amountCents: 1060),
        ],
        printedTotalCents: 3280,
        merchantName: '某便利店',
        merchantEvidence: MerchantRateEvidence(
          merchantName: '某便利店',
          invoices: _sixPercentInvoices(3),
        ),
      );
      final first = _estimator().estimate(input);
      final second = _estimator().estimate(input);
      expect(first.totalTaxCents, second.totalTaxCents);
      expect(first.mostLikelyTotalTaxCents, second.mostLikelyTotalTaxCents);
      expect(first.intervalLowCents, second.intervalLowCents);
      expect(first.intervalHighCents, second.intervalHighCents);
      expect(first.confidence, second.confidence);
      expect(first.notes, second.notes);
      expect(first.strongestEvidence, second.strongestEvidence);
    });

    test('票面税额优先于商户实测率（L0 压过 L1）', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [ReceiptLine(name: '乐事薯片', amountCents: 1130)],
          printedTotalCents: 1130,
          printedNetCents: 1000,
          printedTaxCents: 130,
          merchantName: '某便利店',
          merchantEvidence: MerchantRateEvidence(
            merchantName: '某便利店',
            invoices: _sixPercentInvoices(10),
          ),
        ),
      );
      expect(estimate.strongestEvidence, EstimateEvidence.facePrintedTax);
      expect(estimate.totalTaxCents, 130);
      expect(estimate.confidence, 1.0);
      expect(estimate.notes.any((n) => n.contains('优先')), isTrue);
    });

    test('证据强度枚举按强弱降序声明', () {
      final order = EstimateEvidence.values.map((e) => e.name).toList();
      expect(order.first, 'facePrintedRate');
      expect(order.indexOf('merchantMeasured'),
          lessThan(order.indexOf('merchantObserved')));
      expect(order.indexOf('merchantObserved'),
          lessThan(order.indexOf('categoryPrior')));
      expect(order.indexOf('categoryPrior'),
          lessThan(order.indexOf('priceTailPrior')));
      expect(order.indexOf('priceTailPrior'),
          lessThan(order.indexOf('taxpayerTypePrior')));
    });

    test('每条假说都可追溯到 legalBasis，不出现知识库外的税率', () {
      final estimate = _estimator().estimate(
        ReceiptInput(
          lines: const [
            ReceiptLine(name: '测试白酒 500ml', amountCents: 13300),
            ReceiptLine(name: '乐事薯片', amountCents: 1130),
          ],
          printedTotalCents: 14430,
        ),
      );
      for (final line in estimate.lines) {
        for (final hypothesis in line.posterior.keys) {
          expect(
            hypothesis.legalBasis.isNotEmpty,
            isTrue,
            reason: '${hypothesis.label} 没有法规依据',
          );
        }
      }
      final vatValues = {
        for (final line in estimate.lines)
          for (final hypothesis in line.posterior.keys)
            hypothesis.vatBasisPoints,
      };
      // 只能来自法定集合（含品类派生的 13%+消费税档）。
      for (final basisPoints in vatValues) {
        expect(
          LegalRateHypotheses.standard
              .any((h) => h.vatBasisPoints == basisPoints),
          isTrue,
        );
      }
    });
  });
}
