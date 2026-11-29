/// 税率表在本地数据库中的存储记录。
///
/// 单独放一个文件而不是塞进 `database_service.dart`：
/// [DatabaseService] 与 [TaxRateTable] 都要用它，放在任何一边都会造成循环依赖。
///
/// ## 为什么税率表要进数据库，而不是留在资产文件
///
/// 资产文件（`assets/data/tax_categories.json`）是**随包发布的只读种子**，
/// 装到设备上就再也改不了——除非发新版。但税率是会变的：
///
/// - 小规模减按 1% 的政策执行到 2027-12-31，到期要恢复 3% 或等续期公告；
/// - 增值税法配套的税目注释还可能补充（如 2026 年第 9 号的 9% 货物范围注释）；
/// - 品类关键词需要随用户实际小票持续补充。
///
/// 存进数据库后可以做三件事：
/// 1. **热更新**：从远程拉一份新的税率表写库，不必发版；
/// 2. **版本共存**：新旧版本同时保留，出问题能切回上一版；
/// 3. **可追溯**：每条记录带安装时间与来源，界面能说清「这数字按哪版算的」。
///
/// 资产文件的角色因此变成「首次安装的初始种子」，而不是唯一真源。
library;

/// 一条税率表版本记录。
class TaxRateTableRecord {
  const TaxRateTableRecord({
    required this.version,
    required this.effectiveFrom,
    required this.payloadJson,
    required this.installedAt,
    this.legalBasis,
    this.sourceUrl,
    this.isActive = false,
  });

  /// 版本号，如 `CN-VAT-2026.0`。主键，同一版本号只能存在一份。
  final String version;

  /// 该版税率表生效日期。
  final DateTime effectiveFrom;

  /// 完整税率表 JSON（与资产文件同格式）。
  ///
  /// 整表存成一个 JSON blob 而不是拆成关系表：税率表的读取模式永远是
  /// 「一次性全量加载到内存做匹配」，没有按字段查询的需求，
  /// 拆表只会增加迁移负担而没有收益。
  final String payloadJson;

  /// 安装（写入本地库）的时间。
  final DateTime installedAt;

  /// 法规依据一句话说明。
  final String? legalBasis;

  /// 来源链接，便于用户核对。
  final String? sourceUrl;

  /// 是否为当前激活版本。
  ///
  /// 同一时刻只应有一行为 true；由 [DatabaseService.setActiveTaxRateTable] 维护。
  final bool isActive;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'version': version,
        'effective_from': effectiveFrom.toIso8601String(),
        'legal_basis': legalBasis,
        'source_url': sourceUrl,
        'payload_json': payloadJson,
        'installed_at': installedAt.toIso8601String(),
        'is_active': isActive ? 1 : 0,
      };

  factory TaxRateTableRecord.fromMap(Map<String, dynamic> map) {
    return TaxRateTableRecord(
      version: map['version'] as String,
      effectiveFrom: DateTime.parse(map['effective_from'] as String),
      payloadJson: map['payload_json'] as String,
      installedAt: DateTime.parse(map['installed_at'] as String),
      legalBasis: map['legal_basis'] as String?,
      sourceUrl: map['source_url'] as String?,
      isActive: (map['is_active'] as int? ?? 0) != 0,
    );
  }

  TaxRateTableRecord copyWith({
    String? version,
    DateTime? effectiveFrom,
    String? payloadJson,
    DateTime? installedAt,
    String? legalBasis,
    String? sourceUrl,
    bool? isActive,
  }) {
    return TaxRateTableRecord(
      version: version ?? this.version,
      effectiveFrom: effectiveFrom ?? this.effectiveFrom,
      payloadJson: payloadJson ?? this.payloadJson,
      installedAt: installedAt ?? this.installedAt,
      legalBasis: legalBasis ?? this.legalBasis,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      isActive: isActive ?? this.isActive,
    );
  }
}
