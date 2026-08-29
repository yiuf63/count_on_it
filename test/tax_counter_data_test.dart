import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/tax_counter_data.dart';

void main() {
  group('OfficialTaxDataSource', () {
    test('年度合计当前仅含国内增值税（消费税待核实）', () {
      expect(OfficialTaxDataSource.annualIndirectTaxTotal,
          OfficialTaxDataSource.annualDomesticVat);
      // 财政部 2024 年口径：66,672 亿元
      expect(OfficialTaxDataSource.annualDomesticVat, 6667200000000.0);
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
