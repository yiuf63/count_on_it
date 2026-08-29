import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/indirect_tax_models.dart';
import 'package:count_on_it/src/api/models.dart' as models;
import 'package:count_on_it/src/api/tax_record_mapper.dart';
import 'package:count_on_it/src/api/vat_calculator.dart';

void main() {
  group('TaxRecordMapper', () {
    test('maps VATResult to TaxRecord', () {
      final vatResult = VATCalculator.calculate(totalAmount: 113, rate: 0.13);

      final record = TaxRecordMapper.fromVatResult(
        result: vatResult,
        merchantName: '测试商户',
      );

      expect(record.totalAmount, 113);
      expect(record.rate, 0.13);
      expect(record.vatAmount, 13);
      expect(record.netAmount, 100);
      expect(record.merchantName, '测试商户');
    });

    test('maps IndirectTaxResult to TaxRecord using VAT portion', () {
      final result = IndirectTaxResult(
        id: 'test',
        input: ConsumptionInput(
          paidAmount: 106,
          userDescription: '星巴克拿铁',
          merchantName: '星巴克',
          source: InputSource.ocrScan,
        ),
        grade: ResultGrade.estimated,
        source: ResultSource.localRule,
        confidence: 0.7,
        consumptionType: ConsumptionType.service,
        merchant: MerchantInfo(name: '星巴克'),
        vat: const TaxDetail(
          amount: 6,
          rate: 0.06,
          rateDescription: '服务业',
        ),
        surcharges: SurchargeDetail.empty,
        totalIndirectTax: 6,
        taxRatio: 6 / 106,
      );

      final record = TaxRecordMapper.fromIndirectTaxResult(result: result);

      expect(record, isNotNull);
      expect(record!.totalAmount, 106);
      expect(record.rate, 0.06);
      expect(record.vatAmount, 6);
      expect(record.netAmount, 100);
      expect(record.merchantName, '星巴克');
      expect(record.userNote, '星巴克拿铁');
      expect(record.source, models.RecordSource.image);
      expect(record.status, models.RecordStatus.estimated);
      expect(record.confidence, 0.7);
    });

    test('returns null when indirect tax result has no VAT component', () {
      final result = IndirectTaxResult.insufficient(
        input: ConsumptionInput(paidAmount: 88),
        reason: '信息不足',
      );

      final record = TaxRecordMapper.fromIndirectTaxResult(result: result);

      expect(record, isNull);
    });
  });
}
