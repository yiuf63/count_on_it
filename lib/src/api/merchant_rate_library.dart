import 'database_service.dart';

/// 本地实测税率库：把已标注商户的发票记录聚合成"商户→实测税率"档案。
///
/// 这是众包实测税率库（V2 共识）的客户端版本：
/// - 数据只来自本机发票真值（TaxRecord），零估算
/// - 观测张数达到 [measuredThreshold] 的商户标记为"实测"，
///   可作为账单估算引擎的优先税率来源
class MerchantRateLibrary {
  /// 判定"实测"的最低发票张数（Q10 共识：N=10）。
  ///
  /// 这是**对外宣称"实测"**的门槛，不是"可以使用"的门槛。
  /// 小票/账单估算只需要 1 张发票就有真实证据：
  /// 使用 [evidenceCount] > 0 判断是否可用，用 [isMeasured] 判断是否够格标"实测"。
  static const int measuredThreshold = 10;

  /// 从发票记录聚合商户税率档案
  static List<MerchantRateProfile> aggregate(List<TaxRecord> records) {
    final byMerchant = <String, List<TaxRecord>>{};

    for (final record in records) {
      final name = record.merchantName?.trim();
      if (name == null || name.isEmpty) continue;
      byMerchant.putIfAbsent(name, () => []).add(record);
    }

    final profiles = <MerchantRateProfile>[];
    for (final entry in byMerchant.entries) {
      final list = entry.value;
      final totalAmount = list.fold<double>(0, (s, r) => s + r.totalAmount);
      // 用间接税合计（增值税 + 消费税 + 附加税）而非仅增值税，
      // 否则烟酒油类商户的有效税率会被系统性低估。
      final totalTax = list.fold<double>(0, (s, r) => s + r.indirectTaxTotal);

      profiles.add(MerchantRateProfile(
        merchantName: entry.key,
        invoiceCount: list.length,
        totalAmount: totalAmount,
        totalTax: totalTax,
        // 有效税率 = 税额合计 / 含税金额合计
        effectiveRate: totalAmount == 0 ? 0 : totalTax / totalAmount,
        isMeasured: list.length >= measuredThreshold,
      ));
    }

    profiles.sort((a, b) => b.invoiceCount.compareTo(a.invoiceCount));
    return profiles;
  }
}

/// 单个商户的实测税率档案
class MerchantRateProfile {
  final String merchantName;
  final int invoiceCount;
  final double totalAmount;
  final double totalTax;
  final double effectiveRate;

  /// 是否为"实测"（样本量达到 [MerchantRateLibrary.measuredThreshold]）
  final bool isMeasured;

  /// 证据强度：本机观测到的发票张数。
  ///
  /// 与 [isMeasured] 分开的原因：1 张发票已经是硬证据（票面真值），
  /// 足以用于估算；10 张只是"统计上足够稳"的宣称门槛。
  int get evidenceCount => invoiceCount;

  const MerchantRateProfile({
    required this.merchantName,
    required this.invoiceCount,
    required this.totalAmount,
    required this.totalTax,
    required this.effectiveRate,
    required this.isMeasured,
  });
}
