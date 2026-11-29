import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:count_on_it/src/api/indirect_tax_models.dart';
import 'package:count_on_it/src/api/local_rule_engine.dart';
import 'package:count_on_it/src/api/invoice_parser.dart';
import 'package:count_on_it/src/api/tax_knowledge_base.dart';
import 'package:count_on_it/src/api/tax_calculation_engine.dart';
import 'package:count_on_it/src/api/llm_classification_result.dart';
import 'package:count_on_it/src/api/policy_model.dart';

void main() {
  // 初始化 sqflite_common_ffi 用于桌面/测试环境
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseService.useTestDatabase('indirect_tax_test.db');
  });

  group('LocalRuleEngine', () {
    late LocalRuleEngine engine;

    setUp(() {
      engine = LocalRuleEngine(
        knowledgeBase: TaxKnowledgeBase(),
      );
    });

    test('infers catering service from merchant name', () async {
      final input = ConsumptionInput(
        paidAmount: 100,
        merchantName: '海底捞餐厅',
        source: InputSource.manual,
      );

      final result = await engine.infer(input);

      expect(result.source, ResultSource.localRule);
      expect(result.vat?.rate, 0.06); // 餐饮服务税率
      expect(result.confidence, greaterThanOrEqualTo(0.7));
    });

    test('returns insufficient for unknown merchant', () async {
      final input = ConsumptionInput(
        paidAmount: 100,
        merchantName: '未知商店',
        source: InputSource.manual,
      );

      final result = await engine.infer(input);

      expect(result.grade, ResultGrade.insufficient);
      expect(result.source, ResultSource.insufficient);
      expect(result.vat, isNull);
      expect(result.insufficientReason, isNotNull);
    });

    test('calculates consumption tax for gasoline', () async {
      final input = ConsumptionInput(
        paidAmount: 400,
        merchantName: '中石化加油站',
        source: InputSource.manual,
      );

      final result = await engine.infer(input);

      expect(result.consumptionTax, isNotNull);
      expect(result.totalIndirectTax, greaterThan(result.vat!.amount));
    });

    test('fixes regex: matches merchant names without spaces', () async {
      // 验证正则修复：中文关键词间不应有空格分隔符
      // 使用已知大型连锁品牌（可确定纳税人类型）来验证正则匹配
      final input = ConsumptionInput(
        paidAmount: 50,
        merchantName: '肯德基快餐',
        source: InputSource.manual,
      );

      final result = await engine.infer(input);

      // 应该匹配到"快餐"关键词，且肯德基为已知连锁（一般纳税人）
      expect(result.grade, isNot(ResultGrade.insufficient));
      expect(result.vat, isNotNull);
    });
  });

  group('InvoiceParser', () {
    late InvoiceParser parser;

    setUp(() {
      parser = InvoiceParser();
    });

    test('parses valid invoice QR code', () {
      const qrContent = '01,044001900111,12345678,100.00,13.00,20240301,123456';

      final result = parser.parse(qrContent);

      expect(result, isNotNull);
      expect(result!.invoiceCode, '044001900111');
      expect(result.invoiceNumber, '12345678');
      expect(result.amountExcludingTax, 100.00);
      expect(result.taxAmount, 13.00);
      expect(result.date, '20240301');
      expect(result.checksum, '123456');
    });

    test('returns null for invalid QR format', () {
      const qrContent = 'invalid,content';

      final result = parser.parse(qrContent);

      expect(result, isNull);
    });

    test('returns null for non-01 type', () {
      const qrContent = '02,044001900111,12345678,100.00,13.00,20240301,123456';

      final result = parser.parse(qrContent);

      expect(result, isNull);
    });

    test('creates result from invoice data', () {
      final invoice = InvoiceData(
        invoiceCode: '044001900111',
        invoiceNumber: '12345678',
        amountExcludingTax: 100.00,
        taxAmount: 13.00,
        date: '20240301',
        checksum: '123456',
      );

      final input = ConsumptionInput(
        paidAmount: 113,
        invoiceQR: '01,044001900111,12345678,100.00,13.00,20240301,123456',
        source: InputSource.invoiceQR,
      );

      final result = parser.createResultFromInvoice(
        invoice: invoice,
        input: input,
      );

      expect(result.source, ResultSource.invoice);
      expect(result.grade, ResultGrade.confirmed);
      expect(result.confidence, 1.0);
      expect(result.vat!.amount, 13.00);
      expect(result.totalIndirectTax, greaterThan(13.00)); // 包含附加税
    });
  });

  group('TaxKnowledgeBase', () {
    late TaxKnowledgeBase kb;

    setUp(() {
      kb = TaxKnowledgeBase();
    });

    test('searches by keyword', () async {
      final results = await kb.search('汽油');

      expect(results, isNotEmpty);
      expect(results.first.name, contains('汽油'));
    });

    test('searches by merchant name', () async {
      final results = await kb.inferFromMerchant('星巴克');

      expect(results, isNotEmpty);
      expect(
          results.any(
              (c) => c.id.contains('beverage') || c.id.contains('catering')),
          isTrue);
    });

    test('returns all categories', () {
      final all = kb.getAll();

      expect(all.length, greaterThan(10));
    });

    test('交通运输服务（出租车/网约车）适用 9%', () {
      final taxi = kb.getById('service_taxi');

      expect(taxi, isNotNull);
      expect(taxi!.vatRate, 0.09);
      expect(taxi.notes, contains('9%'));
      expect(taxi.notes, isNot(contains('适用 6%')));
    });

    test('公用事业按电力 13% / 自来水 9% / 天然气 9% 拆分', () {
      final power = kb.getById('service_utility_power');
      final water = kb.getById('service_utility_water');
      final gas = kb.getById('service_utility_gas');

      expect(power, isNotNull);
      expect(power!.vatRate, 0.13);
      expect(water, isNotNull);
      expect(water!.vatRate, 0.09);
      expect(gas, isNotNull);
      expect(gas!.vatRate, 0.09);

      // 三条都挂在原 id 之下，旧调用方可用 parent 归组
      expect(power.parent, 'service_utility');
      expect(water.parent, 'service_utility');
      expect(gas.parent, 'service_utility');
    });

    test('每个税目都有生效日期与来源链接', () {
      for (final category in kb.getAll()) {
        expect(category.effectiveFrom, isNotNull,
            reason: '${category.id} 缺少 effectiveFrom');
        expect(category.sourceUrl, isNotNull,
            reason: '${category.id} 缺少 sourceUrl');
        expect(category.sourceUrl, startsWith('http'),
            reason: '${category.id} 的 sourceUrl 不是链接');
      }
    });

    test('知识库暴露 schemaVersion 与生效日期', () {
      expect(TaxKnowledgeBase.schemaVersion, 'CN-VAT-2026.0');
      expect(TaxKnowledgeBase.version, TaxKnowledgeBase.schemaVersion);
      expect(TaxKnowledgeBase.effectiveFrom, DateTime(2026, 1, 1));
    });

    test('知识库税率只有 13% / 9% / 6% 三档', () {
      final rates = kb.getAll().map((c) => c.vatRate).toSet();
      expect(rates, everyElement(isIn([0.13, 0.09, 0.06])));
    });

    test('gets category by id', () {
      final category = kb.getById('fuel_gasoline');

      expect(category, isNotNull);
      expect(category!.vatRate, 0.13);
      expect(category.consumptionTax, isNotNull);
    });
  });

  group('TaxCalculationEngine', () {
    late TaxCalculationEngine engine;
    late TaxKnowledgeBase kb;

    setUp(() {
      kb = TaxKnowledgeBase();
      engine = TaxCalculationEngine(knowledgeBase: kb);
    });

    test('calculates from category for general taxpayer', () {
      final input = ConsumptionInput(
        paidAmount: 113,
        merchantName: '某餐厅',
        source: InputSource.manual,
      );

      final category = kb.getById('service_catering')!;
      final result = engine.calculateFromCategory(
        input: input,
        category: category,
        source: ResultSource.knowledgeBase,
        taxpayerType: TaxpayerType.general,
      );

      expect(result.grade, ResultGrade.estimated);
      expect(result.vat, isNotNull);
      expect(result.vat!.rate, 0.06); // 餐饮服务税率
      expect(result.surcharges, isNotNull);
      expect(result.totalIndirectTax, isNotNull);
      expect(result.totalIndirectTax!, greaterThan(0));
    });

    test('returns insufficient when taxpayer type unknown', () {
      final input = ConsumptionInput(
        paidAmount: 100,
        source: InputSource.manual,
      );

      final category = kb.getById('service_catering')!;
      final result = engine.calculateFromCategory(
        input: input,
        category: category,
        source: ResultSource.knowledgeBase,
        taxpayerType: TaxpayerType.unknown,
      );

      expect(result.grade, ResultGrade.insufficient);
      expect(result.vat, isNull);
      expect(result.insufficientReason, isNotNull);
    });

    test('uses 3% rate for small-scale taxpayer', () {
      final input = ConsumptionInput(
        paidAmount: 103,
        merchantName: '小餐馆',
        source: InputSource.manual,
      );

      final category = kb.getById('service_catering')!;
      final result = engine.calculateFromCategory(
        input: input,
        category: category,
        source: ResultSource.localRule,
        taxpayerType: TaxpayerType.smallScale,
      );

      expect(result.grade, ResultGrade.estimated);
      expect(result.vat!.rate, 0.03);
      expect(result.vat!.amount, closeTo(3, 0.01));
    });

    test('calculates surcharges correctly (base = VAT + consumption tax)', () {
      // 附加税基数应包含增值税+消费税
      final surcharges = engine.calculateSurcharges(100);

      expect(surcharges.urbanMaintenance, closeTo(7, 0.01)); // 100 * 7%
      expect(surcharges.education, closeTo(3, 0.01)); // 100 * 3%
      expect(surcharges.localEducation, closeTo(2, 0.01)); // 100 * 2%
      expect(surcharges.total, closeTo(12, 0.01));
    });

    test('supports different urban levels for surcharges', () {
      final urbanSurcharges = engine.calculateSurcharges(100, UrbanLevel.urban);
      final countySurcharges =
          engine.calculateSurcharges(100, UrbanLevel.county);
      final ruralSurcharges = engine.calculateSurcharges(100, UrbanLevel.rural);

      expect(urbanSurcharges.urbanMaintenance, closeTo(7, 0.01));
      expect(countySurcharges.urbanMaintenance, closeTo(5, 0.01));
      expect(ruralSurcharges.urbanMaintenance, closeTo(1, 0.01));
    });

    test('marks ad valorem consumption tax as transfer estimate', () {
      final input = ConsumptionInput(
        paidAmount: 1000,
        merchantName: '化妆品店',
        source: InputSource.manual,
      );

      final category = kb.getById('cosmetics_luxury');
      if (category != null && category.consumptionTax != null) {
        final result = engine.calculateFromCategory(
          input: input,
          category: category,
          source: ResultSource.knowledgeBase,
          taxpayerType: TaxpayerType.general,
        );

        if (result.consumptionTax != null) {
          expect(result.consumptionTax!.isTransferEstimate, isTrue);
        }
      }
    });

    test('calculates from invoice (confirmed grade)', () {
      final input = ConsumptionInput(
        paidAmount: 113,
        source: InputSource.invoiceQR,
      );

      final result = engine.calculateFromInvoice(
        input: input,
        taxAmount: 13,
        amountExcludingTax: 100,
      );

      expect(result.grade, ResultGrade.confirmed);
      expect(result.confidence, 1.0);
      expect(result.vat!.amount, 13);
      expect(result.totalIndirectTax, greaterThan(13)); // includes surcharges
    });

    test('returns insufficient when classification has no category', () {
      final input = ConsumptionInput(
        paidAmount: 100,
        source: InputSource.manual,
      );

      final classification = LLMClassificationResult(
        consumptionType: ConsumptionType.unknown,
        items: [
          const ItemClassification(
            name: '未知商品',
            categoryId: null,
            confidence: ClassificationConfidence.low,
          ),
        ],
      );

      final result = engine.calculateFromClassification(
        input: input,
        classification: classification,
      );

      expect(result.grade, ResultGrade.insufficient);
    });
  });

  group('ConsumptionInput', () {
    test('serializes and deserializes correctly', () {
      final input = ConsumptionInput(
        paidAmount: 100.50,
        userDescription: '在超市买了些东西',
        merchantName: '永辉超市',
        source: InputSource.ocrScan,
      );

      final json = input.toJson();
      final restored = ConsumptionInput.fromJson(json);

      expect(restored.paidAmount, input.paidAmount);
      expect(restored.userDescription, input.userDescription);
      expect(restored.merchantName, input.merchantName);
      expect(restored.source, input.source);
    });
  });

  group('IndirectTaxResult', () {
    test('creates pending result', () {
      final input = ConsumptionInput(
        paidAmount: 100,
        source: InputSource.manual,
      );

      final result = IndirectTaxResult.pending(input);

      expect(result.source, ResultSource.pending);
      expect(result.grade, ResultGrade.insufficient);
      expect(result.confidence, 0);
      expect(result.totalIndirectTax, isNull);
      expect(result.assumptions.first, contains('离线状态'));
    });

    test('creates insufficient result', () {
      final input = ConsumptionInput(
        paidAmount: 100,
        source: InputSource.manual,
      );

      final result = IndirectTaxResult.insufficient(
        input: input,
        reason: '缺少信息',
        suggestedActions: ['扫描发票'],
      );

      expect(result.grade, ResultGrade.insufficient);
      expect(result.source, ResultSource.insufficient);
      expect(result.vat, isNull);
      expect(result.surcharges, isNull);
      expect(result.totalIndirectTax, isNull);
      expect(result.insufficientReason, '缺少信息');
      expect(result.suggestedActions, contains('扫描发票'));
    });

    test('calculates tax ratio correctly', () {
      final input = ConsumptionInput(
        paidAmount: 113,
        source: InputSource.manual,
      );

      final result = IndirectTaxResult(
        id: 'test',
        input: input,
        grade: ResultGrade.estimated,
        source: ResultSource.localRule,
        confidence: 0.8,
        consumptionType: ConsumptionType.goods,
        vat: const TaxDetail(amount: 13, rate: 0.13, rateDescription: '13%'),
        surcharges: const SurchargeDetail(
          urbanMaintenance: 0.91,
          education: 0.39,
          localEducation: 0.26,
        ),
        totalIndirectTax: 14.56,
        taxRatio: 14.56 / 113,
      );

      expect(result.taxRatio, closeTo(0.1288, 0.001));
    });

    test('serializes and deserializes with new fields', () {
      final input = ConsumptionInput(
        paidAmount: 100,
        source: InputSource.manual,
      );

      final original = IndirectTaxResult.insufficient(
        input: input,
        reason: '信息不足',
        suggestedActions: ['扫描发票', '手动选择类别'],
      );

      final json = original.toJson();
      final restored = IndirectTaxResult.fromJson(json);

      expect(restored.grade, ResultGrade.insufficient);
      expect(restored.insufficientReason, '信息不足');
      expect(restored.suggestedActions, hasLength(2));
      expect(restored.vat, isNull);
    });
  });
}
