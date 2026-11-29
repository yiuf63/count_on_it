/// 税收计数器 · 官方数据源
///
/// 计数器的"主数字"来自财政部公布的年度税收收入，**按时间比例推导**
/// 到"今天已收"：把上一年度的实际入库数（存量、年度确切值）等比摊到
/// 本年度的进度上，得到"今天全国已收"的滚动展示值。这是公开的官方
/// 统计口径 + 线性时间推导，不是对真实当日入库额的估算。
///
/// 口径说明：
/// - 国内增值税：财政部《2024年财政收支情况》通报快报数 66,672 亿元
/// - 国内消费税：同通报 16,532 亿元
/// - 两项合计 83,204 亿元，即计入计数器的年度间接税总额
/// - 同一份通报为"快报数"；财政部《2024年全国一般公共预算收入决算表》
///   中国内增值税决算数为 66,673.83 亿元，与快报数相差 1.83 亿元，
///   属财政快报/决算的正常取整与后续清算差异，不影响计数器口径。
///
/// 更新方式：每年初财政部公布上年度数据后，更新 [annualDomesticVat]、
/// [annualDomesticConsumptionTax]、[dataYear] 与 [publishedAt] 即可，
/// 计数器无需其他改动。
class OfficialTaxDataSource {
  /// 数据所属年度（用于展示"X 年口径"）
  static const int dataYear = 2024;

  /// 官方来源名称（展示在"数据来源"卡片上）。
  static const String sourceName = '财政部《2024年财政收支情况》';

  /// 官方来源链接（中国政府网转载财政部国库司通报原文）。
  static const String sourceUrl =
      'https://www.gov.cn/lianbo/bumen/202501/content_7001088.htm';

  /// 数据发布时间：财政部国库司 2025-01-24 发布该年度通报。
  static final DateTime publishedAt = DateTime(2025, 1, 24);

  /// 国内增值税年度收入（元）。
  ///
  /// 来源：财政部《2024年财政收支情况》，国内增值税 66,672 亿元
  /// （快报数；决算数为 66,673.83 亿元，差 1.83 亿元）。
  static const double annualDomesticVat = 6667200000000.0;

  /// 国内消费税年度收入（元）。
  ///
  /// 来源：财政部《2024年财政收支情况》，国内消费税 16,532 亿元
  /// （快报数；决算数为 16,532.15 亿元）。
  ///
  /// 计入理由：消费税是价内税，与增值税一样随消费支出发生、由最终
  /// 消费者承担，属于"隐形税"的主体部分；旧版只算增值税会低估约 24.8%。
  static const double annualDomesticConsumptionTax = 1653200000000.0;

  /// 口径说明（展示在"数据来源"卡片上）。
  ///
  /// 说明快报数与决算数的差异，避免用户把 66,672 与 66,673.83 当成
  /// 两个互相矛盾的数字。
  static const String caliberNote = '数据取自财政部年度财政收支情况通报的"快报数"：'
      '国内增值税 66,672 亿元、国内消费税 16,532 亿元。'
      '财政部《2024年全国一般公共预算收入决算表》中国内增值税决算数'
      '为 66,673.83 亿元，与快报数相差 1.83 亿元，属快报数与决算数'
      '之间的正常取整/清算差异，不改变计数器口径。';

  /// 计入计数器的年度间接税合计（元）：国内增值税 + 国内消费税。
  ///
  /// 66672 亿元 + 16532 亿元 = 83204 亿元。
  static double get annualIndirectTaxTotal =>
      annualDomesticVat + annualDomesticConsumptionTax;

  /// 按时间比例推导"今天已收"的累计额。
  ///
  /// 推导语义：把 [dataYear] 的全年实际入库数线性摊到本年度进度上，
  /// 得到滚动展示值；[fractionOfYear] 为当前时间在一年中的进度（0~1）。
  /// 越界值会被钳制到 [0, 1]，即年初为 0、年末为全年合计。
  static double derivedSoFar({required double fractionOfYear}) {
    final clamped = fractionOfYear.clamp(0.0, 1.0);
    return annualIndirectTaxTotal * clamped;
  }

  /// 当前时刻在一年中的进度（0~1）
  static double fractionOfYear(DateTime now) {
    final startOfYear = DateTime(now.year, 1, 1);
    final endOfYear = DateTime(now.year + 1, 1, 1);
    final total = endOfYear.difference(startOfYear);
    final elapsed = now.difference(startOfYear);
    return elapsed.inSeconds / total.inSeconds;
  }
}
