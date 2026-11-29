import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:count_on_it/src/api/indirect_tax_models.dart';
import 'package:count_on_it/src/api/local_rule_engine.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseService.useTestDatabase('tax_inference_e2e_test.db');
  });

  group('Tax Inference End-to-End Tests', () {
    final engine = LocalRuleEngine();
    final testCases = _loadTestCases();

    for (final tc in testCases) {
      test('${tc.scenario} - ${tc.merchantName}', () async {
        final input = ConsumptionInput(
          paidAmount: tc.amount,
          merchantName: tc.merchantName,
          userDescription: tc.scenario,
        );

        final result = await engine.infer(input);

        debugPrint('=== ${tc.scenario} ===');
        debugPrint('商户: ${tc.merchantName}');
        debugPrint('金额: ${tc.amount}');
        debugPrint('期望税率: ${tc.expectedRate}');
        debugPrint('实际结果: ${result.vat?.rate ?? "N/A"}');
        debugPrint('置信度: ${result.confidence}');
        debugPrint('假设: ${result.assumptions}');
        debugPrint('');

        if (result.vat != null) {
          final actualRate = result.vat!.rate;
          final tolerance = 0.001;
          expect(
            (actualRate - tc.expectedRate).abs() < tolerance,
            true,
            reason: '税率不匹配: 期望 ${tc.expectedRate}, 实际 $actualRate',
          );

          final expectedTax = tc.expectedTax;
          final actualTax = result.vat!.amount;
          final taxTolerance = 0.1;
          expect(
            (actualTax - expectedTax).abs() < taxTolerance,
            true,
            reason: '税额不匹配: 期望 $expectedTax, 实际 $actualTax',
          );
        } else {
          debugPrint('警告: 未能推断出税率');
        }
      });
    }
  });
}

List<_TestCase> _loadTestCases() {
  return [
    _TestCase('餐饮-海底捞', '海底捞', 300, 0.06, 16.98),
    _TestCase('餐饮-麦当劳', '麦当劳', 50, 0.06, 2.83),
    _TestCase('餐饮-路边小店', '兰州拉面', 30, 0.03, 0.87),
    _TestCase('超市-永辉', '永辉超市', 150, 0.13, 17.26),
    _TestCase('超市-便利店', '全家便利店', 20, 0.13, 2.30),
    // 交通运输服务适用 9%（财政部 税务总局 海关总署公告 2019 年第 39 号）
    _TestCase('出行-滴滴', '滴滴出行', 45, 0.09, 3.72),
    _TestCase('出行-出租车', '出租车', 30, 0.09, 2.48),
    _TestCase('加油-中石化', '中石化加油站', 200, 0.13, 22.99),
    _TestCase('酒店-如家', '如家酒店', 200, 0.06, 11.32),
    _TestCase('酒店-五星级', '香格里拉酒店', 800, 0.06, 45.28),
    _TestCase('美发-星巴克', '星巴克', 40, 0.06, 2.27),
    _TestCase('网购-京东', '京东商城', 500, 0.13, 57.52),
    _TestCase('电影-万达', '万达影城', 80, 0.06, 4.53),
    _TestCase('健身-健身房', '威尔士健身', 300, 0.06, 16.98),
    _TestCase('医疗-药店', '益丰大药房', 120, 0.13, 13.81),
    _TestCase('教育-培训', '新东方', 500, 0.06, 28.30),
    _TestCase('通信-移动', '中国移动营业厅', 100, 0.06, 5.66),
    _TestCase('水电煤-电费', '电费', 200, 0.13, 22.99),
  ];
}

class _TestCase {
  final String scenario;
  final String merchantName;
  final double amount;
  final double expectedRate;
  final double expectedTax;

  _TestCase(
    this.scenario,
    this.merchantName,
    this.amount,
    this.expectedRate,
    this.expectedTax,
  );
}
