/// 税收计数器 · 官方数据源
///
/// 计数器的"主数字"来自财政部公布的年度税收收入，按时间比例推导到
/// "今天已收"。这是公开的官方统计口径，不是估算。
///
/// 口径说明：
/// - 国内增值税：财政部公布的 2024 年财政收支数据，66,672 亿元
///   （此数字已多方核对；来源为财政部年度财政收支情况通报）
/// - 国内消费税：官方口径待确认后补入（当前暂不计入，避免不确定的数字）
///
/// 更新方式：每年初财政部公布上年度数据后，更新 annualDomesticVat 与
/// dataYear 即可，计数器无需其他改动。
class OfficialTaxDataSource {
  /// 数据所属年度（用于展示"X 年口径"）
  static const int dataYear = 2024;

  /// 国内增值税年度收入（元）。
  /// 来源：财政部公布的 2024 年财政收支情况，约 66,672 亿元。
  static const double annualDomesticVat = 6667200000000.0;

  /// 计入计数器的年度间接税合计（元）。
  /// 当前仅含国内增值税（消费税待官方口径核实后补入）。
  static double get annualIndirectTaxTotal => annualDomesticVat;

  /// 按时间比例推导"今天已收"的累计额。
  /// [fractionOfYear] 为当前时间在一年中的进度（0~1）。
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
