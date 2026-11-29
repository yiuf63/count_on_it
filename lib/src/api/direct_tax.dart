/// 直接税（Direct Tax）申报与聚合模型。
///
/// 直接税是纳税人自己承担、无法转嫁的税。本项目此前只在工资侧算了个人所得税，
/// 用户自有的车辆购置税、房产税、契税、车船税、印花税、城镇土地使用税无处录入，
/// 纳税足迹因此严重偏小。本文件提供统一的"税种 + 条目 + 聚合"模型。
///
/// ## 设计取舍：为什么只有车辆购置税可以推算，其余只走用户申报
///
/// **车辆购置税能算，是因为只有它有"全国统一税率 + 明确计税价格口径"：**
/// - 税率 10%，《中华人民共和国车辆购置税法》第四条，2019-07-01 施行；
/// - 计税价格为"实际支付给销售者的全部价款，不包括增值税税款"（第六条第一项）；
/// - 机动车销售统一发票的增值税税率为 13%，故 计税价格 = 含税车价 ÷ 1.13。
///
/// 一个法定税率、一个法定口径，公式算出来的就是税法意义上的应纳额，
/// 因此 [DirectTaxCalculator.vehiclePurchaseTax] 可以做确定性推算。
///
/// **其余税种不算，是因为它们不是"一个税率"能算的，而是
/// "法定区间 + 地方选择 + 情形判定"：**
/// - 房产税：从价计征 1.2% 要乘以"房产原值一次减除 10%~30% 后的余值"，
///   扣除比例由省级政府确定；从租计征 12%；且个人所有非营业用的房产免征
///   （《房产税暂行条例》第五条）。同一套房子，自住、出租、经营三种情形税额完全不同，
///   用户不先说明"哪个城市、什么用途、原值多少"，任何默认值都只能靠猜。
/// - 契税：3%~5% 幅度税率由省级政府确定，家庭首套/二套还有按面积分档的优惠。
/// - 车船税：按排气量/整备质量分档定额，各省在法定幅度内确定具体适用税额。
/// - 印花税：按税目分比例税率（如买卖合同 0.3‰）或定额税率，取决于合同类型。
/// - 城镇土地使用税：按土地等级定额，等级划分与税额标准由市县政府确定。
/// - 个人所得税：工资薪金部分已由"工资透视"按综合所得税率表计算，
///   本条用于申报本工具未覆盖的部分（经营所得、财产租赁等）。
///
/// 用猜出来的地方税率去乘，产出的是"看似精确、实则可能相差数倍"的假数字。
/// 本项目的信任铁律是"无来源的数字不显示"，所以这些税只提供申报通道：
/// 用户从完税凭证、购房合同、保单上照抄真实税额，
/// 再用 [DirectTaxEntry.sourceUrl] 记录依据（政策原文、电子税务局、完税证明编号等）。
/// 数据的身份始终是"用户申报 + 可追溯依据"，而不是无依据的估算。
///
/// 车辆购置税的推算同样遵守这条规则：[DirectTaxCalculator.vehiclePurchaseTaxBreakdown]
/// 返回完整计算过程，界面可以如实展示"含税车价 300,000 元 ÷ 1.13 × 10% = 26,548.67 元"，
/// 而不是抛出一个没有解释的数字。
///
/// ## 政策时效
///
/// 车辆购置税的新能源减免（历史上 2024-2025 免征、2026-2027 减半）由财政部公告
/// 分期规定，可能延续或调整。本文件**不硬编码任何减免年限**，
/// 减免比例由调用方通过 `exemptionRatio` 传入，以当年财政部公告为准。
library;

import 'dart:convert';

/// 直接税税种。
///
/// 每个税种自带中文名 [label] 与默认计税说明 [basis]，便于界面直接展示"这条税是怎么来的"。
/// 注意 [basis] 是**政策口径说明**，不是本工具给出的计算结果：
/// 只有 [DirectTaxKind.vehiclePurchaseTax] 提供推算，见 [isDerivable]。
enum DirectTaxKind {
  incomeTax(
    label: '个人所得税',
    basis: '综合所得 3%~45% 超额累进（工资部分见"工资透视"）；'
        '经营所得 5%~35%；财产租赁、稿酬等按对应税目计算。',
  ),
  propertyTax(
    label: '房产税',
    basis: '从价计征：房产原值一次减除 10%~30% 后的余值 × 1.2%；'
        '从租计征：租金收入 × 12%；个人所有非营业用的房产免征。'
        '扣除比例由省级政府确定。',
  ),
  vehiclePurchaseTax(
    label: '车辆购置税',
    basis: '税率 10%，计税价格 = 含税车价 ÷ 1.13'
        '（机动车销售统一发票增值税率 13%，计税价格不含增值税），一次性征收。'
        '新能源汽车减免以当年财政部公告为准。',
  ),
  vehicleVesselTax(
    label: '车船税',
    basis: '按排气量或整备质量分档定额征收，'
        '具体适用税额由各省在法定幅度内确定，按年缴纳。',
  ),
  deedTax(
    label: '契税',
    basis: '税率 3%~5%（省级政府在幅度内确定）；'
        '家庭首套、二套住房等另有按面积分档的优惠政策。',
  ),
  stampDuty(
    label: '印花税',
    basis: '按税目分档：买卖合同 0.3‰、借款合同 0.05‰、'
        '产权转移书据 0.5‰ 等，部分税目为定额税率。',
  ),
  landUseTax(
    label: '城镇土地使用税',
    basis: '按土地等级定额征收（每平方米年税额），'
        '等级划分与税额标准由市县政府确定，按年缴纳。',
  ),
  other(
    label: '其他直接税',
    basis: '烟叶税、耕地占用税、环境保护税等未单列的税种，按完税凭证金额申报。',
  );

  const DirectTaxKind({required this.label, required this.basis});

  /// 税种中文名，用于界面展示。
  final String label;

  /// 默认计税说明（政策口径），用于向用户解释该税种怎么算、为什么本工具不给算。
  final String basis;

  /// 本工具是否能从交易事实推算该税种。
  ///
  /// 只有 [DirectTaxKind.vehiclePurchaseTax] 为 `true`（全国统一 10% 税率 +
  /// 法定计税价格口径）；其余税种一律只接受用户申报，原因见库级文档。
  bool get isDerivable => this == DirectTaxKind.vehiclePurchaseTax;
}

/// 一条直接税缴纳记录（用户申报）。
///
/// 金额一律使用**整数分** [amountCents]，不使用 `double` 元：
/// 浮点累加会漂移（0.1 + 0.2 != 0.3），而汇总后的总额必须是精确值。
class DirectTaxEntry {
  /// 创建一条申报记录。
  ///
  /// [amountCents] 为实缴税额，单位分，必须为非负整数；
  /// [paidAt] 为税款所属或实际缴纳日期，用于按年汇总；
  /// [note] 为自由备注（如车型、房号、合同类型）；
  /// [sourceUrl] 为**依据来源**，建议填完税证明、政策原文或电子税务局链接，
  /// 这是"无来源的数字不显示"在直接税上的落地。
  DirectTaxEntry({
    required this.kind,
    required this.amountCents,
    required this.paidAt,
    this.note,
    this.sourceUrl,
  }) {
    if (amountCents < 0) {
      throw ArgumentError.value(amountCents, 'amountCents', '税额不能为负数（分）');
    }
  }

  final DirectTaxKind kind;

  /// 实缴税额，单位：分（整数，避免浮点误差）。
  final int amountCents;

  /// 缴纳日期（用于按年过滤）。
  final DateTime paidAt;

  /// 备注，例如车型、房号、合同类型。
  final String? note;

  /// 依据来源 URL 或凭证编号，例如政策原文、电子税务局链接、完税证明编号。
  final String? sourceUrl;

  /// 所属年度。
  int get paidYear => paidAt.year;

  /// 税额的元文本，例如 `26548.67`。
  String get amountYuanText => _formatCentsAsYuan(amountCents);

  /// 序列化：用于本地持久化（SharedPreferences JSON）。
  ///
  /// 金额存整数分而不是元，避免往返精度损失。
  Map<String, dynamic> toJson() => <String, dynamic>{
        'kind': kind.name,
        'amount_cents': amountCents,
        'paid_at': paidAt.toIso8601String(),
        if (note != null) 'note': note,
        if (sourceUrl != null) 'source_url': sourceUrl,
      };

  /// 反序列化。
  ///
  /// 未知税种回落为 [DirectTaxKind.other]，缺字段抛 [FormatException]，
  /// 让调用方（[DirectTaxLedger.parseAll]）能跳过坏数据而不炸整个列表。
  factory DirectTaxEntry.fromJson(Map<String, dynamic> json) {
    final kindName = json['kind'];
    final cents = json['amount_cents'];
    final paidAt = json['paid_at'];
    if (kindName is! String || cents is! num || paidAt is! String) {
      throw const FormatException('直接税条目缺少必填字段');
    }
    final parsedAt = DateTime.tryParse(paidAt);
    if (parsedAt == null) {
      throw const FormatException('直接税条目日期格式非法');
    }
    return DirectTaxEntry(
      kind: DirectTaxKind.values.firstWhere(
        (k) => k.name == kindName,
        orElse: () => DirectTaxKind.other,
      ),
      amountCents: cents.toInt(),
      paidAt: parsedAt,
      note: json['note'] as String?,
      sourceUrl: json['source_url'] as String?,
    );
  }
}

/// 直接税汇总结果。
class DirectTaxSummary {
  const DirectTaxSummary({
    required this.totalCents,
    required this.byKind,
    required this.count,
  });

  /// 空汇总（无申报记录）。
  static const DirectTaxSummary empty = DirectTaxSummary(
    totalCents: 0,
    byKind: <DirectTaxKind, int>{},
    count: 0,
  );

  /// 合计税额，单位分（整数）。
  final int totalCents;

  /// 按税种分组的税额（分）。只包含实际出现过的税种，不会补 0。
  final Map<DirectTaxKind, int> byKind;

  /// 条目数量。
  final int count;

  /// 是否没有任何记录。
  bool get isEmpty => count == 0;

  /// 指定税种的合计（分）；未出现时返回 0。
  int centsOf(DirectTaxKind kind) => byKind[kind] ?? 0;

  /// 合计税额的元文本，例如 `26548.67`。
  String get totalYuanText => _formatCentsAsYuan(totalCents);
}

/// 车辆购置税的计算过程与结果。
///
/// 不止给一个数字，而是带上每一步的口径，便于界面如实展示推导
/// （信任铁律：无来源的数字不显示）。
class VehiclePurchaseTaxBreakdown {
  const VehiclePurchaseTaxBreakdown({
    required this.priceIncludingVatCents,
    required this.netPriceCents,
    required this.taxBeforeExemptionCents,
    required this.exemptionRatio,
    required this.taxCents,
  });

  /// 含增值税车价（分）。
  final int priceIncludingVatCents;

  /// 计税价格 = 含税车价 ÷ 1.13（分）。
  final int netPriceCents;

  /// 减免前的应纳车辆购置税（分）= 计税价格 × 10%。
  final int taxBeforeExemptionCents;

  /// 调用方传入的减免比例（0~1），0 表示无减免。
  final double exemptionRatio;

  /// 减免后应实缴的车辆购置税（分）。
  final int taxCents;

  /// 减免掉的税额（分）。
  int get exemptionCents => taxBeforeExemptionCents - taxCents;

  /// 计算过程说明，每行一步，可直接展示给用户。
  List<String> get derivation => <String>[
        '含税车价 ${_formatCentsAsYuan(priceIncludingVatCents)} 元',
        '计税价格 = 含税车价 ÷ (1 + 13%) = ${_formatCentsAsYuan(netPriceCents)} 元'
            '（车辆购置税法第六条：不含增值税）',
        '法定税率 10%（车辆购置税法第四条）',
        '减免前应纳车辆购置税 = ${_formatCentsAsYuan(netPriceCents)} × 10% = '
            '${_formatCentsAsYuan(taxBeforeExemptionCents)} 元',
        if (exemptionRatio > 0)
          '减免比例 ${(exemptionRatio * 100).toStringAsFixed(2)}%，'
              '实缴 ${_formatCentsAsYuan(taxCents)} 元'
              '（减免依据以当年财政部公告为准，由调用方传入）'
        else
          '无减免，实缴 ${_formatCentsAsYuan(taxCents)} 元',
      ];
}

/// 直接税计算器。
///
/// 目前只有车辆购置税可以推算（全国统一 10% 税率 + 法定计税价格口径）；
/// 其余税种一律走用户申报，理由见库级文档。
class DirectTaxCalculator {
  const DirectTaxCalculator._();

  /// 车辆购置税法定税率：10%（《中华人民共和国车辆购置税法》第四条）。
  static const double vehiclePurchaseTaxRate = 0.10;

  /// 机动车销售统一发票的增值税税率：13%。
  ///
  /// 用于把含税车价还原为计税价格（税法第六条：计税价格不含增值税）。
  static const double motorVehicleInvoiceVatRate = 0.13;

  /// 车辆购置税法原文（国家法律法规数据库）。
  static const String vehiclePurchaseTaxLawUrl =
      'https://flk.npc.gov.cn/detail?title='
      '%E4%B8%AD%E5%8D%8E%E4%BA%BA%E6%B0%91%E5%85%B1%E5%92%8C%E5%9B%BD'
      '%E8%BD%A6%E8%BE%86%E8%B4%AD%E7%BD%AE%E7%A8%8E%E6%B3%95'
      '&id=ff8080816f135f46016f2147561d18ed';

  /// 新能源汽车车辆购置税减免政策（财政部 税务总局 工业和信息化部公告 2023 年第 10 号）。
  ///
  /// 仅作为"去哪查减免比例"的线索：本工具**不内置**任何减免年限或固定比例，
  /// 调用方须按完税凭证开具日期所在的当年公告决定 [vehiclePurchaseTax] 的 `exemptionRatio`。
  static const String newEnergyVehiclePolicyUrl =
      'http://m.mof.gov.cn/zcfb/202306/t20230620_3891500.htm';

  /// 推算车辆购置税，返回应实缴税额（单位：分）。
  ///
  /// 计算过程：
  /// 1. 计税价格 = 含税车价 ÷ (1 + 13%)，四舍五入到分（税法第六条：不含增值税）；
  /// 2. 应纳额 = 计税价格 × 10%（税法第四条）；
  /// 3. 减免额 = 应纳额 × [exemptionRatio]（四舍五入到分），实缴额 = 应纳额 − 减免额。
  ///
  /// [priceIncludingVatCents] 为机动车销售统一发票上的价税合计（分）。
  ///
  /// [exemptionRatio] 为**税额减免比例**（0~1，默认 0 即不减免），由调用方传入：
  /// - 具体减免以**当年财政部公告**为准，本函数不硬编码减免年限（2024-2025 免征、
  ///   2026-2027 减半是财政部 税务总局 工业和信息化部公告 2023 年第 10 号的口径，
  ///   该政策可能延续或调整，见 [newEnergyVehiclePolicyUrl]）；
  /// - 公告里的"每辆新能源乘用车免税额/减税额不超过 3 万元 / 1.5 万元"是**上限**，
  ///   本函数不处理上限，调用方需按公告口径自行截断（见 [vehiclePurchaseTaxBreakdown]）。
  ///
  /// 需要展示推导过程时用 [vehiclePurchaseTaxBreakdown]。
  static int vehiclePurchaseTax({
    required int priceIncludingVatCents,
    double exemptionRatio = 0,
  }) {
    return vehiclePurchaseTaxBreakdown(
      priceIncludingVatCents: priceIncludingVatCents,
      exemptionRatio: exemptionRatio,
    ).taxCents;
  }

  /// 推算车辆购置税，并返回每一步的计算过程。
  ///
  /// 与 [vehiclePurchaseTax] 使用同一套整数分算法，区别只是多返回 [VehiclePurchaseTaxBreakdown]，
  /// 便于界面展示"含税车价 → 计税价格 → 应纳额 → 减免后实缴"的推导。
  ///
  /// 参数与减免政策说明同 [vehiclePurchaseTax]。
  static VehiclePurchaseTaxBreakdown vehiclePurchaseTaxBreakdown({
    required int priceIncludingVatCents,
    double exemptionRatio = 0,
  }) {
    if (priceIncludingVatCents < 0) {
      throw ArgumentError.value(
        priceIncludingVatCents,
        'priceIncludingVatCents',
        '含税车价不能为负数（分）',
      );
    }
    if (!exemptionRatio.isFinite || exemptionRatio < 0 || exemptionRatio > 1) {
      throw ArgumentError.value(
        exemptionRatio,
        'exemptionRatio',
        '减免比例必须在 0~1 之间',
      );
    }

    // 计税价格 = 含税车价 / 1.13 = 含税车价 × 100 / 113，整数运算四舍五入到分。
    final netPriceCents = _roundDiv(priceIncludingVatCents * 100, 113);
    // 应纳额 = 计税价格 × 10% = 计税价格 × 10 / 100。
    final taxBeforeExemptionCents = _roundDiv(netPriceCents * 10, 100);
    // 减免额四舍五入到分后退税，实缴额 = 应纳额 − 减免额（与申报表"应纳税额-减免税额"一致）。
    final exemptionCents = (taxBeforeExemptionCents * exemptionRatio).round();
    final taxCents = taxBeforeExemptionCents - exemptionCents;

    return VehiclePurchaseTaxBreakdown(
      priceIncludingVatCents: priceIncludingVatCents,
      netPriceCents: netPriceCents,
      taxBeforeExemptionCents: taxBeforeExemptionCents,
      exemptionRatio: exemptionRatio,
      taxCents: taxCents,
    );
  }
}

/// 直接税台账：把用户申报的条目汇总成纳税足迹的一侧。
class DirectTaxLedger {
  const DirectTaxLedger._();

  /// 汇总直接税申报记录。
  ///
  /// [year] 不为空时，只统计 [DirectTaxEntry.paidAt] 落在该自然年的条目；
  /// 为空时统计全部。
  ///
  /// 金额全程按整数分累加，无浮点漂移；返回的 [DirectTaxSummary.byKind] 为只读 Map，
  /// 且只包含实际出现过的税种。
  static DirectTaxSummary summarize(
    List<DirectTaxEntry> entries, {
    int? year,
  }) {
    var totalCents = 0;
    var count = 0;
    final byKind = <DirectTaxKind, int>{};

    for (final entry in entries) {
      if (year != null && entry.paidYear != year) {
        continue;
      }
      totalCents += entry.amountCents;
      count += 1;
      byKind.update(
        entry.kind,
        (existing) => existing + entry.amountCents,
        ifAbsent: () => entry.amountCents,
      );
    }

    return DirectTaxSummary(
      totalCents: totalCents,
      byKind: Map.unmodifiable(byKind),
      count: count,
    );
  }
}

/// 直接税条目的本地持久化编解码。
///
/// 只做 JSON 列表 ↔ 条目列表的转换，不涉及存储介质；
/// 存哪里由调用方决定（当前计划走 SharedPreferences，与工资画像一致，
/// 属于「纯本地」数据）。
class DirectTaxLedgerStorage {
  const DirectTaxLedgerStorage._();

  /// 序列化成 JSON 字符串。
  static String encode(List<DirectTaxEntry> entries) {
    final list = entries.map((e) => e.toJson()).toList();
    return jsonEncode(list);
  }

  /// 反序列化。
  ///
  /// 单条坏数据会被跳过而不是让整个列表读取失败——用户的申报记录
  /// 不应该因为一条脏数据全部丢失。
  static List<DirectTaxEntry> decode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      // 非法 JSON（含空串、被截断的写入）一律当作"没有申报记录"，
      // 不向上抛异常：申报数据损坏不应该让纳税足迹页整个崩掉。
      return const [];
    }
    if (decoded is! List) return const [];
    final entries = <DirectTaxEntry>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      try {
        entries.add(DirectTaxEntry.fromJson(Map<String, dynamic>.from(item)));
      } on FormatException {
        continue;
      } catch (_) {
        continue;
      }
    }
    entries.sort((a, b) => b.paidAt.compareTo(a.paidAt));
    return entries;
  }
}

/// 四舍五入的整数除法（half away from zero），避免浮点参与金额计算。
int _roundDiv(int numerator, int denominator) {
  if (denominator <= 0) {
    throw ArgumentError.value(denominator, 'denominator', '除数必须为正数');
  }
  if (numerator < 0) {
    return -_roundDiv(-numerator, denominator);
  }
  return (2 * numerator + denominator) ~/ (2 * denominator);
}

/// 分 → 元文本（两位小数），纯整数运算，不引入浮点误差。
String _formatCentsAsYuan(int cents) {
  final sign = cents < 0 ? '-' : '';
  final absolute = cents.abs();
  final yuan = absolute ~/ 100;
  final fraction = (absolute % 100).toString().padLeft(2, '0');
  return '$sign$yuan.$fraction';
}
