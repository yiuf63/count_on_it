import 'database_service.dart';

/// 本地实测税率库：把已标注商户的发票记录聚合成"商户→实测税率"档案。
///
/// 这是众包实测税率库（V2 共识）的客户端版本：
/// - 数据只来自本机发票真值（TaxRecord），零估算
/// - 观测张数达到 [measuredThreshold] 的商户标记为"实测"，
///   可作为账单估算引擎的优先税率来源
class MerchantRateLibrary {
  /// 判定"实测"的最低发票张数（Q10 共识：N=10）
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
      final totalTax = list.fold<double>(0, (s, r) => s + r.vatAmount);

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
  final bool isMeasured;

  const MerchantRateProfile({
    required this.merchantName,
    required this.invoiceCount,
    required this.totalAmount,
    required this.totalTax,
    required this.effectiveRate,
    required this.isMeasured,
  });
}
