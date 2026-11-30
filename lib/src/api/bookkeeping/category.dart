/// 记账分类体系。
///
/// ## 为什么不能沿用「自由文本分类」
///
/// 现有 `Transaction.category` 是一个 `String?`，值来自 LLM 输出或硬编码
/// （`'图片识别'`、`'发票消费'`、`'其他'`、`'未分类调整'`）。这带来三个问题：
///
/// 1. **无法统计**：「餐饮」和「吃饭」是两条不同的分类，报表会碎成一地；
/// 2. **无法分层**：现代人的支出需要两级（餐饮 → 外卖 / 堂食 / 咖啡），
///    自由文本没有父子关系；
/// 3. **无法带语义**：分类要能挂「这笔支出里隐含什么税」（餐饮 6%、食品 13%/9%），
///    这条链是项目的核心，文本分类接不上。
///
/// 这里给出一套**两级中文分类树**，覆盖工薪族与自由职业者常见的收支结构，
/// 每个叶子节点带一个 `taxHint`（可空），用于把记账和税负推断打通。
///
/// 分类是**只读常量**，用户不能改（改了就没法跨用户统计）；
/// 需要个性化时用「标签」（tags），那是另一维度。
library;

/// 收支方向。
enum CategoryFlow {
  expense('支出'),
  income('收入');

  const CategoryFlow(this.label);
  final String label;
}

/// 一个记账分类（一级或二级）。
class Category {
  const Category({
    required this.id,
    required this.name,
    required this.flow,
    this.parentId,
    this.icon,
    this.taxHint,
    this.isSystem = true,
  });

  /// 稳定标识，落库用。**永远不要改**，改了历史数据就接不上。
  final String id;
  final String name;
  final CategoryFlow flow;

  /// 上级分类 id；一级分类为 null。
  final String? parentId;

  /// 图标名（由界面映射到 IconData，避免 domain 层依赖 Flutter）。
  final String? icon;

  /// 该分类的典型增值税区间提示，用于把记账与税负估算打通。
  ///
  /// 记为「典型税率描述 + 数值区间」，不是确定值：同一分类下
  /// 一般纳税人与小规模纳税人差别很大，界面必须按区间展示。
  final TaxHint? taxHint;

  bool get isTopLevel => parentId == null;

  /// 是否为系统内置（用户不可删）。
  final bool isSystem;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'flow': flow.name,
        if (parentId != null) 'parent_id': parentId,
        if (icon != null) 'icon': icon,
        if (taxHint != null) 'tax_hint': taxHint!.toJson(),
      };

  factory Category.fromJson(Map<String, dynamic> json) => Category(
        id: json['id'] as String,
        name: json['name'] as String,
        flow: CategoryFlow.values.firstWhere(
          (f) => f.name == json['flow'],
          orElse: () => CategoryFlow.expense,
        ),
        parentId: json['parent_id'] as String?,
        icon: json['icon'] as String?,
        taxHint: json['tax_hint'] != null
            ? TaxHint.fromJson(json['tax_hint'] as Map<String, dynamic>)
            : null,
      );
}

/// 分类的典型税率提示。
///
/// 只放**区间**与法规线索，不放确定值——分类只能说明「大概是这个档」，
/// 具体税率取决于商户纳税人身份，那要靠发票真值或小票估算补。
class TaxHint {
  const TaxHint({
    required this.vatRateLow,
    required this.vatRateHigh,
    required this.note,
    this.legalBasis,
  });

  /// 典型增值税率下界（一般情形，不含免征）。
  final double vatRateLow;

  /// 典型增值税率上界（一般纳税人）。
  final double vatRateHigh;

  /// 说明，例如「餐饮服务 6%；小规模减按 1%」。
  final String note;

  final String? legalBasis;

  String get rangeLabel {
    if (vatRateLow == vatRateHigh) {
      return '${(vatRateLow * 100).toStringAsFixed(0)}%';
    }
    return '${(vatRateLow * 100).toStringAsFixed(0)}%~'
        '${(vatRateHigh * 100).toStringAsFixed(0)}%';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'vat_rate_low': vatRateLow,
        'vat_rate_high': vatRateHigh,
        'note': note,
        if (legalBasis != null) 'legal_basis': legalBasis,
      };

  factory TaxHint.fromJson(Map<String, dynamic> json) => TaxHint(
        vatRateLow: (json['vat_rate_low'] as num).toDouble(),
        vatRateHigh: (json['vat_rate_high'] as num).toDouble(),
        note: json['note'] as String,
        legalBasis: json['legal_basis'] as String?,
      );
}

/// 内置分类表。
///
/// 覆盖范围按「现代城市居民的收支结构」设计：
/// 住房（含房贷、房租、物业）、交通（含网约车、加油、停车）、
/// 餐饮、日用、医疗、教育、娱乐、人情往来、
/// 以及自由职业者特有的收入类型（经营所得、劳务报酬、稿酬）。
class CategoryCatalog {
  const CategoryCatalog._();

  /// 全部内置分类（一级 + 二级）。
  static const List<Category> all = <Category>[
    // ===================== 支出 · 一级 =====================
    Category(
      id: 'exp_food',
      name: '餐饮',
      flow: CategoryFlow.expense,
      icon: 'restaurant',
    ),
    Category(
      id: 'exp_food_meal',
      name: '堂食',
      flow: CategoryFlow.expense,
      parentId: 'exp_food',
      icon: 'restaurant',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.06,
        note: '餐饮服务 6%；小规模纳税人减按 1%',
        legalBasis: '财税〔2016〕36 号',
      ),
    ),
    Category(
      id: 'exp_food_takeout',
      name: '外卖',
      flow: CategoryFlow.expense,
      parentId: 'exp_food',
      icon: 'delivery_dining',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.06,
        note: '餐饮服务 6%；平台配送费另属物流辅助服务',
        legalBasis: '财税〔2016〕36 号',
      ),
    ),
    Category(
      id: 'exp_food_coffee',
      name: '咖啡饮品',
      flow: CategoryFlow.expense,
      parentId: 'exp_food',
      icon: 'local_cafe',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.06,
        note: '饮品制作销售按餐饮服务 6%',
        legalBasis: '财税〔2016〕36 号',
      ),
    ),
    Category(
      id: 'exp_food_grocery',
      name: '买菜',
      flow: CategoryFlow.expense,
      parentId: 'exp_food',
      icon: 'shopping_basket',
      taxHint: TaxHint(
        vatRateLow: 0.0,
        vatRateHigh: 0.09,
        note: '初级农产品 9%；蔬菜与鲜活肉蛋流通环节免征',
        legalBasis: '财税〔2011〕137 号、财税〔2012〕75 号',
      ),
    ),
    Category(
      id: 'exp_food_snack',
      name: '零食烟酒',
      flow: CategoryFlow.expense,
      parentId: 'exp_food',
      icon: 'local_bar',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.13,
        note: '一般食品 13%；烟酒另有消费税（价内税）',
        legalBasis: '财政部 税务总局公告 2026 年第 9 号',
      ),
    ),

    Category(
      id: 'exp_transport',
      name: '交通出行',
      flow: CategoryFlow.expense,
      icon: 'directions_car',
    ),
    Category(
      id: 'exp_transport_public',
      name: '公交地铁',
      flow: CategoryFlow.expense,
      parentId: 'exp_transport',
      icon: 'subway',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.09,
        note: '交通运输服务 9%',
        legalBasis: '财政部 税务总局 海关总署公告 2019 年第 39 号',
      ),
    ),
    Category(
      id: 'exp_transport_taxi',
      name: '打车网约车',
      flow: CategoryFlow.expense,
      parentId: 'exp_transport',
      icon: 'local_taxi',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.09,
        note: '陆路运输服务 9%；平台信息服务费 6%',
        legalBasis: '财政部 税务总局 海关总署公告 2019 年第 39 号',
      ),
    ),
    Category(
      id: 'exp_transport_fuel',
      name: '加油充电',
      flow: CategoryFlow.expense,
      parentId: 'exp_transport',
      icon: 'local_gas_station',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.13,
        note: '成品油 13%；汽油另征消费税 1.52 元/升',
        legalBasis: '财税〔2015〕11 号',
      ),
    ),
    Category(
      id: 'exp_transport_park',
      name: '停车过路',
      flow: CategoryFlow.expense,
      parentId: 'exp_transport',
      icon: 'local_parking',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.09,
        note: '不动产经营租赁 9%；通行费另有简易计税档',
      ),
    ),
    Category(
      id: 'exp_transport_repair',
      name: '车辆养护',
      flow: CategoryFlow.expense,
      parentId: 'exp_transport',
      icon: 'build',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.13,
        note: '修理修配劳务 13%',
      ),
    ),

    Category(
      id: 'exp_housing',
      name: '住房',
      flow: CategoryFlow.expense,
      icon: 'home',
    ),
    Category(
      id: 'exp_housing_rent',
      name: '房租',
      flow: CategoryFlow.expense,
      parentId: 'exp_housing',
      icon: 'apartment',
      taxHint: TaxHint(
        vatRateLow: 0.015,
        vatRateHigh: 0.09,
        note: '个人出租住房减按 1.5%；一般纳税人不动产租赁 9%',
        legalBasis: '财政部 税务总局公告 2022 年第 24 号',
      ),
    ),
    Category(
      id: 'exp_housing_mortgage',
      name: '房贷',
      flow: CategoryFlow.expense,
      parentId: 'exp_housing',
      icon: 'account_balance',
      taxHint: TaxHint(
        vatRateLow: 0.06,
        vatRateHigh: 0.06,
        note: '贷款服务利息 6%（进项不得抵扣，实际由借款人承担）',
        legalBasis: '财税〔2016〕36 号',
      ),
    ),
    Category(
      id: 'exp_housing_utility',
      name: '水电燃气',
      flow: CategoryFlow.expense,
      parentId: 'exp_housing',
      icon: 'bolt',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.13,
        note: '电力 13%；自来水与天然气 9%',
      ),
    ),
    Category(
      id: 'exp_housing_property',
      name: '物业',
      flow: CategoryFlow.expense,
      parentId: 'exp_housing',
      icon: 'domain',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.06,
        note: '物业管理服务 6%',
      ),
    ),

    Category(
      id: 'exp_shopping',
      name: '购物',
      flow: CategoryFlow.expense,
      icon: 'shopping_bag',
    ),
    Category(
      id: 'exp_shopping_daily',
      name: '日用百货',
      flow: CategoryFlow.expense,
      parentId: 'exp_shopping',
      icon: 'local_mall',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.13,
        note: '一般货物 13%',
      ),
    ),
    Category(
      id: 'exp_shopping_clothes',
      name: '服饰鞋包',
      flow: CategoryFlow.expense,
      parentId: 'exp_shopping',
      icon: 'checkroom',
      taxHint: TaxHint(vatRateLow: 0.01, vatRateHigh: 0.13, note: '服装零售 13%'),
    ),
    Category(
      id: 'exp_shopping_digital',
      name: '数码家电',
      flow: CategoryFlow.expense,
      parentId: 'exp_shopping',
      icon: 'devices',
      taxHint: TaxHint(vatRateLow: 0.01, vatRateHigh: 0.13, note: '电子产品 13%'),
    ),
    Category(
      id: 'exp_shopping_cosmetic',
      name: '美妆护肤',
      flow: CategoryFlow.expense,
      parentId: 'exp_shopping',
      icon: 'spa',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.13,
        note: '13%；高档化妆品另征消费税 15%',
        legalBasis: '财税〔2016〕103 号',
      ),
    ),

    Category(
      id: 'exp_health',
      name: '医疗健康',
      flow: CategoryFlow.expense,
      icon: 'local_hospital',
    ),
    Category(
      id: 'exp_health_medical',
      name: '看病买药',
      flow: CategoryFlow.expense,
      parentId: 'exp_health',
      icon: 'medical_services',
      taxHint: TaxHint(
        vatRateLow: 0.0,
        vatRateHigh: 0.13,
        note: '医疗服务免征增值税；药品 13%（部分中药 9%）',
      ),
    ),
    Category(
      id: 'exp_health_fitness',
      name: '健身运动',
      flow: CategoryFlow.expense,
      parentId: 'exp_health',
      icon: 'fitness_center',
      taxHint: TaxHint(vatRateLow: 0.01, vatRateHigh: 0.06, note: '文化体育服务 6%'),
    ),
    Category(
      id: 'exp_health_insurance',
      name: '商业保险',
      flow: CategoryFlow.expense,
      parentId: 'exp_health',
      icon: 'health_and_safety',
      taxHint: TaxHint(
        vatRateLow: 0.0,
        vatRateHigh: 0.06,
        note: '一年期以上人身保险免征增值税',
      ),
    ),

    Category(
      id: 'exp_edu',
      name: '教育',
      flow: CategoryFlow.expense,
      icon: 'school',
      taxHint: TaxHint(
        vatRateLow: 0.0,
        vatRateHigh: 0.06,
        note: '学历教育免征；培训服务 6%',
      ),
    ),
    Category(
      id: 'exp_entertainment',
      name: '娱乐',
      flow: CategoryFlow.expense,
      icon: 'movie',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.06,
        note: '电影放映、文化体育 6%',
      ),
    ),
    Category(
      id: 'exp_social',
      name: '人情往来',
      flow: CategoryFlow.expense,
      icon: 'card_giftcard',
    ),
    Category(
      id: 'exp_social_gift',
      name: '送礼红包',
      flow: CategoryFlow.expense,
      parentId: 'exp_social',
      icon: 'redeem',
    ),
    Category(
      id: 'exp_social_redpacket',
      name: '红包支出',
      flow: CategoryFlow.expense,
      parentId: 'exp_social',
      icon: 'send',
    ),
    Category(
      id: 'exp_debt',
      name: '债务与还款',
      flow: CategoryFlow.expense,
      icon: 'credit_card',
    ),
    Category(
      id: 'exp_debt_repay',
      name: '信用卡还款',
      flow: CategoryFlow.expense,
      parentId: 'exp_debt',
      icon: 'credit_card',
    ),
    Category(
      id: 'exp_debt_loan',
      name: '贷款还款',
      flow: CategoryFlow.expense,
      parentId: 'exp_debt',
      icon: 'account_balance_wallet',
    ),
    Category(
      id: 'exp_tax',
      name: '税费',
      flow: CategoryFlow.expense,
      icon: 'gavel',
    ),
    Category(
      id: 'exp_other',
      name: '其他支出',
      flow: CategoryFlow.expense,
      icon: 'more_horiz',
    ),

    // ===================== 收入 · 一级 =====================
    Category(
      id: 'inc_salary',
      name: '工资薪金',
      flow: CategoryFlow.income,
      icon: 'payments',
      taxHint: TaxHint(
        vatRateLow: 0,
        vatRateHigh: 0,
        note: '工资不缴增值税；按综合所得 3%~45% 缴个人所得税',
      ),
    ),
    Category(
      id: 'inc_business',
      name: '经营所得',
      flow: CategoryFlow.income,
      icon: 'storefront',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.13,
        note: '按经营所得 5%~35% 缴个税；另按货物/服务档次缴增值税',
      ),
    ),
    Category(
      id: 'inc_labor',
      name: '劳务报酬',
      flow: CategoryFlow.income,
      icon: 'work',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.06,
        note: '预扣 20%~40%；年度并入综合所得汇算',
      ),
    ),
    Category(
      id: 'inc_royalty',
      name: '稿酬版税',
      flow: CategoryFlow.income,
      icon: 'menu_book',
      taxHint: TaxHint(
        vatRateLow: 0.01,
        vatRateHigh: 0.06,
        note: '稿酬所得按 70% 计入综合所得',
      ),
    ),
    Category(
      id: 'inc_investment',
      name: '投资收益',
      flow: CategoryFlow.income,
      icon: 'trending_up',
      taxHint: TaxHint(
        vatRateLow: 0,
        vatRateHigh: 0,
        note: '存款利息免税；股票差价暂免个税；股息红利 20%',
      ),
    ),
    Category(
      id: 'inc_rental',
      name: '房租收入',
      flow: CategoryFlow.income,
      icon: 'home_work',
      taxHint: TaxHint(
        vatRateLow: 0.015,
        vatRateHigh: 0.09,
        note: '个人出租住房减按 1.5%；按财产租赁所得缴个税',
      ),
    ),
    Category(
      id: 'inc_reimburse',
      name: '报销退款',
      flow: CategoryFlow.income,
      icon: 'receipt',
      taxHint: TaxHint(
        vatRateLow: 0,
        vatRateHigh: 0,
        note: '报销不是收入，通常转回原支出分类更准确',
      ),
    ),
    Category(
      id: 'inc_transfer_in',
      name: '转入',
      flow: CategoryFlow.income,
      icon: 'swap_horiz',
      taxHint: TaxHint(
        vatRateLow: 0,
        vatRateHigh: 0,
        note: '账户内划转，不是收入',
      ),
    ),
    Category(
      id: 'inc_other',
      name: '其他收入',
      flow: CategoryFlow.income,
      icon: 'more_horiz',
    ),
  ];

  static final Map<String, Category> _byId = {
    for (final c in all) c.id: c,
  };

  /// 全部支出分类。
  static List<Category> get expenseCategories =>
      all.where((c) => c.flow == CategoryFlow.expense).toList();

  /// 全部收入分类。
  static List<Category> get incomeCategories =>
      all.where((c) => c.flow == CategoryFlow.income).toList();

  /// 指定方向的一级分类。
  static List<Category> topLevel(CategoryFlow flow) =>
      all.where((c) => c.flow == flow && c.isTopLevel).toList();

  /// 指定父级的二级分类。
  static List<Category> childrenOf(String parentId) =>
      all.where((c) => c.parentId == parentId).toList();

  static Category? byId(String id) => _byId[id];

  /// 分类的完整路径，例如「餐饮 / 外卖」。
  static String pathLabel(String id) {
    final category = _byId[id];
    if (category == null) return id;
    final parent = category.parentId == null ? null : _byId[category.parentId];
    return parent == null ? category.name : '${parent.name} / ${category.name}';
  }

  /// 把历史自由文本分类映射到新分类 id。
  ///
  /// 旧数据里 `category` 是「餐饮」「图片识别」「其他」这类字符串。
  /// 迁移时不丢弃信息：能映射的映射，映射不了的落到 `exp_other` / `inc_other`，
  /// 并保留原始文本在 `legacyCategoryLabel`（由调用方决定存哪）。
  static String? mapLegacyLabel(String? label) {
    if (label == null) return null;
    final text = label.trim();
    if (text.isEmpty) return null;

    const mapping = <String, String>{
      '餐饮': 'exp_food_meal',
      '早餐': 'exp_food_meal',
      '午餐': 'exp_food_meal',
      '晚餐': 'exp_food_meal',
      '外卖': 'exp_food_takeout',
      '咖啡': 'exp_food_coffee',
      '奶茶': 'exp_food_coffee',
      '买菜': 'exp_food_grocery',
      '超市': 'exp_shopping_daily',
      '交通': 'exp_transport_public',
      '打车': 'exp_transport_taxi',
      '地铁': 'exp_transport_public',
      '公交': 'exp_transport_public',
      '加油': 'exp_transport_fuel',
      '停车': 'exp_transport_park',
      '房租': 'exp_housing_rent',
      '房贷': 'exp_housing_mortgage',
      '水电': 'exp_housing_utility',
      '物业': 'exp_housing_property',
      '购物': 'exp_shopping_daily',
      '服饰': 'exp_shopping_clothes',
      '数码': 'exp_shopping_digital',
      '美妆': 'exp_shopping_cosmetic',
      '医疗': 'exp_health_medical',
      '药品': 'exp_health_medical',
      '健身': 'exp_health_fitness',
      '保险': 'exp_health_insurance',
      '教育': 'exp_edu',
      '培训': 'exp_edu',
      '娱乐': 'exp_entertainment',
      '电影': 'exp_entertainment',
      '红包': 'exp_social_redpacket',
      '礼物': 'exp_social_gift',
      '还款': 'exp_debt_repay',
      '税': 'exp_tax',
      '工资': 'inc_salary',
      '薪资': 'inc_salary',
      '经营': 'inc_business',
      '劳务': 'inc_labor',
      '稿费': 'inc_royalty',
      '稿酬': 'inc_royalty',
      '理财': 'inc_investment',
      '投资收益': 'inc_investment',
      '房租收入': 'inc_rental',
      '报销': 'inc_reimburse',
      '转入': 'inc_transfer_in',
      // 旧记账流的两个技术性分类
      '图片识别': 'exp_other',
      '发票消费': 'exp_other',
      '未分类调整': 'exp_other',
      '其他': 'exp_other',
    };

    // 先精确匹配，再做包含匹配（「超市购物」→ 超市）
    final exact = mapping[text];
    if (exact != null) return exact;
    for (final entry in mapping.entries) {
      if (text.contains(entry.key)) return entry.value;
    }
    return null;
  }
}
