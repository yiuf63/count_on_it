import 'package:flutter_test/flutter_test.dart';

import 'package:count_on_it/src/api/direct_tax.dart';

/// 构造一条申报记录，默认 2026 年缴纳。
DirectTaxEntry _entry({
  DirectTaxKind kind = DirectTaxKind.propertyTax,
  int amountCents = 10000,
  int year = 2026,
  int month = 6,
  int day = 1,
  String? note,
  String? sourceUrl,
}) {
  return DirectTaxEntry(
    kind: kind,
    amountCents: amountCents,
    paidAt: DateTime(year, month, day),
    note: note,
    sourceUrl: sourceUrl,
  );
}

void main() {
  group('DirectTaxKind 元数据', () {
    test('每个税种都有中文名与计税说明', () {
      for (final kind in DirectTaxKind.values) {
        expect(kind.label, isNotEmpty, reason: '${kind.name} 缺少中文名');
        expect(kind.basis, isNotEmpty, reason: '${kind.name} 缺少计税说明');
      }
    });

    test('只有车辆购置税可推算，其余税种只走用户申报', () {
      final derivable =
          DirectTaxKind.values.where((kind) => kind.isDerivable).toList();
      expect(derivable, <DirectTaxKind>[DirectTaxKind.vehiclePurchaseTax]);
    });

    test('车辆购置税说明写明 10% 与不含增值税口径', () {
      final basis = DirectTaxKind.vehiclePurchaseTax.basis;
      expect(basis, contains('10%'));
      expect(basis, contains('13%'));
    });
  });

  group('车辆购置税推算', () {
    test('30 万含税车价 → 计税价格 265486.73 元 → 车购税 26548.67 元', () {
      // 推导（《中华人民共和国车辆购置税法》2019-07-01 施行）：
      //   第四条 税率 10%；第六条 计税价格 = 全部价款，不包括增值税税款。
      //   机动车销售统一发票增值税率 13%，故：
      //   计税价格 = 300000 / 1.13 = 265486.7256637... 元 → 四舍五入 265486.73 元
      //            = 26548673 分
      //   应纳税额 = 265486.73 × 10% = 26548.673 元 → 四舍五入 26548.67 元
      //            = 2654867 分
      const priceIncludingVatCents = 300000 * 100;

      final taxCents = DirectTaxCalculator.vehiclePurchaseTax(
        priceIncludingVatCents: priceIncludingVatCents,
      );
      expect(taxCents, 2654867);

      final breakdown = DirectTaxCalculator.vehiclePurchaseTaxBreakdown(
        priceIncludingVatCents: priceIncludingVatCents,
      );
      expect(breakdown.priceIncludingVatCents, 30000000);
      expect(breakdown.netPriceCents, 26548673);
      expect(breakdown.taxBeforeExemptionCents, 2654867);
      expect(breakdown.exemptionRatio, 0);
      expect(breakdown.exemptionCents, 0);
      expect(breakdown.taxCents, 2654867);
      // 元文本断言，确认分→元换算无浮点误差
      expect(breakdown.derivation.first, '含税车价 300000.00 元');
      expect(breakdown.derivation[1],
          '计税价格 = 含税车价 ÷ (1 + 13%) = 265486.73 元（车辆购置税法第六条：不含增值税）');
      expect(breakdown.derivation.last, '无减免，实缴 26548.67 元');
    });

    test('税率常数与法规依据 URL 固化', () {
      expect(DirectTaxCalculator.vehiclePurchaseTaxRate, 0.10);
      expect(DirectTaxCalculator.motorVehicleInvoiceVatRate, 0.13);
      expect(DirectTaxCalculator.vehiclePurchaseTaxLawUrl,
          startsWith('https://flk.npc.gov.cn/'));
      expect(DirectTaxCalculator.newEnergyVehiclePolicyUrl,
          startsWith('http://m.mof.gov.cn/'));
    });

    test('exemptionRatio 生效：100% 免征为 0，50% 减半，20% 按比例减免', () {
      const priceIncludingVatCents = 300000 * 100;

      // 全额免征（对应新能源车"免征"年度口径，比例由调用方按当年公告传入）
      expect(
        DirectTaxCalculator.vehiclePurchaseTax(
          priceIncludingVatCents: priceIncludingVatCents,
          exemptionRatio: 1,
        ),
        0,
      );

      // 减半征收：减免额 = 2654867 × 50% = 1327433.5 → 四舍五入 1327434 分，
      // 实缴 = 2654867 − 1327434 = 1327433 分（即 13274.33 元）。
      final half = DirectTaxCalculator.vehiclePurchaseTaxBreakdown(
        priceIncludingVatCents: priceIncludingVatCents,
        exemptionRatio: 0.5,
      );
      expect(half.taxBeforeExemptionCents, 2654867);
      expect(half.taxCents, 1327433);
      expect(half.exemptionCents, 1327434);
      expect(half.taxCents + half.exemptionCents, half.taxBeforeExemptionCents);
      expect(half.derivation.last,
          '减免比例 50.00%，实缴 13274.33 元（减免依据以当年财政部公告为准，由调用方传入）');

      // 20% 减免：2654867 × 20% = 530973.4 → 减免四舍五入 530973 分
      final fifth = DirectTaxCalculator.vehiclePurchaseTaxBreakdown(
        priceIncludingVatCents: priceIncludingVatCents,
        exemptionRatio: 0.2,
      );
      expect(fifth.taxCents, 2654867 - 530973);
    });

    test('小额车价与 0 车价边界', () {
      expect(
        DirectTaxCalculator.vehiclePurchaseTax(priceIncludingVatCents: 0),
        0,
      );
      // 1 元含税车价：100 / 1.13 = 88.4956 分 → 88 分；88 × 10% = 8.8 → 9 分
      expect(
        DirectTaxCalculator.vehiclePurchaseTax(priceIncludingVatCents: 100),
        9,
      );
    });

    test('非法入参被拒绝', () {
      expect(
        () => DirectTaxCalculator.vehiclePurchaseTax(
          priceIncludingVatCents: -1,
        ),
        throwsArgumentError,
      );
      expect(
        () => DirectTaxCalculator.vehiclePurchaseTax(
          priceIncludingVatCents: 100,
          exemptionRatio: -0.1,
        ),
        throwsArgumentError,
      );
      expect(
        () => DirectTaxCalculator.vehiclePurchaseTax(
          priceIncludingVatCents: 100,
          exemptionRatio: 1.5,
        ),
        throwsArgumentError,
      );
    });
  });

  group('DirectTaxEntry', () {
    test('金额使用整数分，元文本精确', () {
      final entry = _entry(amountCents: 2654867);
      expect(entry.amountCents, 2654867);
      expect(entry.amountYuanText, '26548.67');
      expect(_entry(amountCents: 5).amountYuanText, '0.05');
      expect(_entry(amountCents: 0).amountYuanText, '0.00');
      expect(_entry(amountCents: 123450).amountYuanText, '1234.50');
    });

    test('可记录依据来源', () {
      final entry = _entry(
        kind: DirectTaxKind.deedTax,
        amountCents: 1890000,
        note: '首套住房 90㎡ 以下',
        sourceUrl: 'https://etax.chinatax.gov.cn/',
      );
      expect(entry.kind, DirectTaxKind.deedTax);
      expect(entry.note, '首套住房 90㎡ 以下');
      expect(entry.sourceUrl, 'https://etax.chinatax.gov.cn/');
      expect(entry.paidYear, 2026);
    });

    test('负数金额被拒绝', () {
      expect(
        () => _entry(amountCents: -1),
        throwsArgumentError,
      );
    });
  });

  group('DirectTaxLedger.summarize', () {
    test('空列表返回 0', () {
      final summary = DirectTaxLedger.summarize(<DirectTaxEntry>[]);
      expect(summary.totalCents, 0);
      expect(summary.count, 0);
      expect(summary.byKind, isEmpty);
      expect(summary.isEmpty, isTrue);
      expect(summary.totalYuanText, '0.00');
      expect(summary.centsOf(DirectTaxKind.propertyTax), 0);
    });

    test('合计与按税种分组', () {
      final summary = DirectTaxLedger.summarize(<DirectTaxEntry>[
        _entry(kind: DirectTaxKind.vehiclePurchaseTax, amountCents: 2654867),
        _entry(kind: DirectTaxKind.propertyTax, amountCents: 360000),
        _entry(kind: DirectTaxKind.propertyTax, amountCents: 120000),
        _entry(kind: DirectTaxKind.stampDuty, amountCents: 900),
      ]);

      expect(summary.count, 4);
      expect(summary.totalCents, 2654867 + 360000 + 120000 + 900);
      expect(summary.totalYuanText, '31357.67');
      expect(summary.centsOf(DirectTaxKind.vehiclePurchaseTax), 2654867);
      expect(summary.centsOf(DirectTaxKind.propertyTax), 480000);
      expect(summary.centsOf(DirectTaxKind.stampDuty), 900);
      // 未出现过的税种不会补 0 进 map
      expect(summary.byKind.containsKey(DirectTaxKind.deedTax), isFalse);
      expect(summary.byKind.length, 3);
    });

    test('按年过滤', () {
      final entries = <DirectTaxEntry>[
        _entry(year: 2025, amountCents: 100000),
        _entry(year: 2026, amountCents: 200000),
        _entry(year: 2026, month: 12, day: 31, amountCents: 300000),
        _entry(year: 2027, amountCents: 400000),
      ];

      final y2026 = DirectTaxLedger.summarize(entries, year: 2026);
      expect(y2026.count, 2);
      expect(y2026.totalCents, 500000);
      expect(y2026.totalYuanText, '5000.00');

      final y2025 = DirectTaxLedger.summarize(entries, year: 2025);
      expect(y2025.totalCents, 100000);

      // 不传 year 时统计全部
      expect(DirectTaxLedger.summarize(entries).totalCents, 1000000);

      // 没有记录的年份返回空汇总
      final y2030 = DirectTaxLedger.summarize(entries, year: 2030);
      expect(y2030.isEmpty, isTrue);
      expect(y2030.totalCents, 0);
    });

    test('金额整数分无浮点漂移（大量 0.1 / 0.2 累加）', () {
      // 对照：double 累加 1000 轮 0.1+0.2 会漂移成 299.99999999999426。
      // 这里每轮申报 0.1 元(10 分) + 0.2 元(20 分)，共 2000 条、合计 300 元。
      const rounds = 1000;
      final entries = <DirectTaxEntry>[];
      for (var i = 0; i < rounds; i++) {
        entries.add(_entry(kind: DirectTaxKind.stampDuty, amountCents: 10));
        entries.add(_entry(kind: DirectTaxKind.stampDuty, amountCents: 20));
      }

      final summary = DirectTaxLedger.summarize(entries);
      expect(summary.count, rounds * 2);
      expect(summary.totalCents, 30000); // 30000 分 = 300.00 元，精确
      expect(summary.totalYuanText, '300.00');
      expect(summary.centsOf(DirectTaxKind.stampDuty), 30000);

      double floatingTotal = 0;
      for (var i = 0; i < rounds; i++) {
        floatingTotal += 0.1;
        floatingTotal += 0.2;
      }
      // 说明为什么必须用整数分：同样的累加，double 得不到 300 元。
      expect(floatingTotal == 300.0, isFalse);
      expect(summary.totalCents == floatingTotal * 100, isFalse);
    });

    test('与车辆购置税推算结果衔接', () {
      final taxCents = DirectTaxCalculator.vehiclePurchaseTax(
        priceIncludingVatCents: 300000 * 100,
      );
      final summary = DirectTaxLedger.summarize(<DirectTaxEntry>[
        _entry(
          kind: DirectTaxKind.vehiclePurchaseTax,
          amountCents: taxCents,
          sourceUrl: DirectTaxCalculator.vehiclePurchaseTaxLawUrl,
        ),
      ]);
      expect(summary.totalCents, 2654867);
      expect(summary.totalYuanText, '26548.67');
      expect(summary.byKind[DirectTaxKind.vehiclePurchaseTax], 2654867);
    });
  });

  group('DirectTaxLedgerStorage', () {
    test('encode/decode 往返保持整数分与字段', () {
      final entries = [
        DirectTaxEntry(
          kind: DirectTaxKind.vehiclePurchaseTax,
          amountCents: 2654867,
          paidAt: DateTime(2026, 4, 1),
          note: '家庭用车',
          sourceUrl: DirectTaxCalculator.vehiclePurchaseTaxLawUrl,
        ),
        DirectTaxEntry(
          kind: DirectTaxKind.stampDuty,
          amountCents: 12345,
          paidAt: DateTime(2025, 9, 9),
        ),
      ];

      final raw = DirectTaxLedgerStorage.encode(entries);
      final back = DirectTaxLedgerStorage.decode(raw);

      expect(back.length, 2);
      // 按 paidAt 倒序
      expect(back.first.kind, DirectTaxKind.vehiclePurchaseTax);
      expect(back.first.amountCents, 2654867);
      expect(back.first.note, '家庭用车');
      expect(back.first.sourceUrl, contains('flk.npc.gov.cn'));
      expect(back.last.kind, DirectTaxKind.stampDuty);
      expect(back.last.amountCents, 12345);
      expect(back.last.note, isNull);
    });

    test('坏数据被跳过，不影响其余条目', () {
      // 第 2 条缺字段、第 3 条不是对象、第 4 条税种未知
      const raw = '[{"kind":"propertyTax","amount_cents":10000,'
          '"paid_at":"2026-01-01T00:00:00.000"},'
          '{"kind":"deedTax"},'
          '"a bare string, not an object",'
          '{"kind":"unknownKind","amount_cents":5,'
          '"paid_at":"2026-02-02T00:00:00.000"}]';

      final back = DirectTaxLedgerStorage.decode(raw);

      expect(back.length, 2);
      // 未知税种回落为 other，而不是丢弃
      expect(back.any((e) => e.kind == DirectTaxKind.other), isTrue);
      expect(back.any((e) => e.kind == DirectTaxKind.propertyTax), isTrue);
    });

    test('非法 JSON 返回空列表而不是抛异常', () {
      expect(DirectTaxLedgerStorage.decode('not json at all'), isEmpty);
      expect(DirectTaxLedgerStorage.decode('{}'), isEmpty);
      expect(DirectTaxLedgerStorage.decode('[]'), isEmpty);
    });
  });
}
