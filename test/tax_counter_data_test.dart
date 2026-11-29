import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/tax_counter_data.dart';

void main() {
  group('OfficialTaxDataSource', () {
    test('年度合计 = 国内增值税 + 国内消费税（83204 亿元）', () {
      const vat = OfficialTaxDataSource.annualDomesticVat;
      const consumption = OfficialTaxDataSource.annualDomesticConsumptionTax;

      // 财政部 2024 年口径：增值税 66,672 亿元、消费税 16,532 亿元
      expect(vat, 6667200000000.0);
      expect(consumption, 1653200000000.0);
      expect(OfficialTaxDataSource.annualIndirectTaxTotal, vat + consumption);
      // 合计 83,204 亿元（旧版只算增值税会低估约 24.8%）
      expect(OfficialTaxDataSource.annualIndirectTaxTotal, 8320400000000.0);
    });

    test('数据年份为 2024，来源元数据齐全', () {
      expect(OfficialTaxDataSource.dataYear, 2024);
      expect(OfficialTaxDataSource.sourceName, isNotEmpty);
      expect(OfficialTaxDataSource.sourceName, contains('2024年财政收支情况'));
      expect(OfficialTaxDataSource.sourceUrl, isNotEmpty);
      expect(
        OfficialTaxDataSource.sourceUrl,
        'https://www.gov.cn/lianbo/bumen/202501/content_7001088.htm',
      );
      expect(OfficialTaxDataSource.sourceUrl, startsWith('https://'));
      expect(OfficialTaxDataSource.publishedAt, DateTime(2025, 1, 24));
      // 口径说明：需写明快报数与决算数的差异
      expect(OfficialTaxDataSource.caliberNote, isNotEmpty);
      expect(OfficialTaxDataSource.caliberNote, contains('快报'));
      expect(OfficialTaxDataSource.caliberNote, contains('66,673.83'));
    });

    test('fractionOfYear 在 0~1 之间且单调', () {
      final start = OfficialTaxDataSource.fractionOfYear(DateTime(2026, 1, 1));
      final mid = OfficialTaxDataSource.fractionOfYear(DateTime(2026, 7, 2));
      final end = OfficialTaxDataSource.fractionOfYear(DateTime(2026, 12, 31));

      expect(start, closeTo(0, 0.003));
      expect(mid, closeTo(0.5, 0.02));
      expect(end, closeTo(1, 0.003));
      expect(mid, greaterThan(start));
      expect(end, greaterThan(mid));
    });

    test('derivedSoFar 钳制越界进度', () {
      expect(OfficialTaxDataSource.derivedSoFar(fractionOfYear: -0.5), 0);
      expect(
        OfficialTaxDataSource.derivedSoFar(fractionOfYear: 1.5),
        OfficialTaxDataSource.annualIndirectTaxTotal,
      );
    });

    test('derivedSoFar 年中约为一半', () {
      final soFar = OfficialTaxDataSource.derivedSoFar(fractionOfYear: 0.5);
      expect(
          soFar, closeTo(OfficialTaxDataSource.annualIndirectTaxTotal / 2, 1));
    });
  });
}
