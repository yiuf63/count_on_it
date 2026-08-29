import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/bill_importer.dart';
import 'package:count_on_it/src/api/bill_tax_estimator.dart';
import 'package:count_on_it/src/api/database_service.dart';
import 'package:count_on_it/src/api/merchant_rate_library.dart';

TaxRecord _record({
  required String merchant,
  double total = 106,
  double tax = 6,
}) {
  return TaxRecord(
    totalAmount: total,
    rate: tax / total,
    vatAmount: tax,
    netAmount: total - tax,
    dateTime: DateTime(2026, 1, 1),
    merchantName: merchant,
  );
}

void main() {
  group('MerchantRateLibrary.aggregate', () {
    test('按商户聚合：张数、税额、有效税率', () {
      final profiles = MerchantRateLibrary.aggregate([
        _record(merchant: '海底捞'),
        _record(merchant: '海底捞'),
        _record(merchant: '永辉超市', total: 113, tax: 13),
      ]);

      expect(profiles.length, 2);
      final haidilao = profiles.firstWhere((p) => p.merchantName == '海底捞');
      expect(haidilao.invoiceCount, 2);
      expect(haidilao.totalTax, 12);
      expect(haidilao.effectiveRate, closeTo(12 / 212, 0.0001));
      expect(haidilao.isMeasured, isFalse); // 未到 10 张
    });

    test('满 10 张标记为实测', () {
      final records = List.generate(10, (_) => _record(merchant: '星巴克'));
      final profiles = MerchantRateLibrary.aggregate(records);
      expect(profiles.first.isMeasured, isTrue);
    });

    test('无商户名的记录被跳过', () {
      final profiles = MerchantRateLibrary.aggregate([
        _record(merchant: ''),
        TaxRecord(
          totalAmount: 100,
          rate: 0.06,
          vatAmount: 6,
          netAmount: 94,
          dateTime: DateTime(2026, 1, 1),
        ),
      ]);
      expect(profiles, isEmpty);
    });
  });

  group('BillTaxEstimator 实测优先', () {
    test('实测档案优先于知识库默认税率', () async {
      final profiles = MerchantRateLibrary.aggregate(
        List.generate(12, (_) => _record(merchant: '海底捞')),
      );

      final estimator = BillTaxEstimator(measuredProfiles: profiles);
      final est = await estimator.estimate(BillEntry(
        dateTime: DateTime(2026, 2, 1),
        amount: 318,
        description: '海底捞火锅',
      ));

      expect(est.isMatched, isTrue);
      expect(est.basis, contains('实测'));
      expect(est.basis, contains('12 张发票'));
      // 实测税率 6/106，税额 = 318 × r / (1+r)
      final r = 6 / 106;
      expect(est.estimatedTax, closeTo(318 * r / (1 + r), 0.01));
      // 实测值区间退化为点
      expect(est.taxRangeLow, est.taxRangeHigh);
    });

    test('未满 10 张的档案不启用实测', () async {
      final profiles = MerchantRateLibrary.aggregate(
        List.generate(3, (_) => _record(merchant: '海底捞')),
      );

      final estimator = BillTaxEstimator(measuredProfiles: profiles);
      final est = await estimator.estimate(BillEntry(
        dateTime: DateTime(2026, 2, 1),
        amount: 300,
        description: '海底捞火锅',
      ));

      // 回落到知识库餐饮服务 6%
      expect(est.basis, isNot(contains('实测')));
      expect(est.basis, contains('估算'));
    });
  });
}
