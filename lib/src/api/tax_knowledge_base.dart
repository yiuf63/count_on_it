import 'dart:convert';

import 'policy_model.dart';

/// 本地税率知识库
///
/// 提供商品类别查询、税率匹配等功能。知识库自带版本号，使「税率变化」
/// 可被记录与追溯：每个税目带 [TaxCategory.effectiveFrom] 与
/// [TaxCategory.sourceUrl]，整表再挂一个 [schemaVersion]。
///
/// 现行口径依据《中华人民共和国增值税法》（主席令第四十一号，
/// 2026-01-01 起施行）：三档税率 13% / 9% / 6%，简易计税征收率 3%。
/// 消费税税目与税率另依据各专项文件（见每个税目的 legalBasis / sourceUrl）。
class TaxKnowledgeBase {
  /// 税率表版本号。
  ///
  /// 命名规则：`CN-VAT-<生效年份>.<修订号>`。口径变化（税率档次、
  /// 征收率、税目拆分）时必须递增修订号，历史版本可由
  /// [TaxCategory.effectiveFrom] + [TaxCategory.supersededBy] 追溯。
  static const String schemaVersion = 'CN-VAT-2026.0';

  /// 同一版本的别名，便于 UI / 序列化层按 version 读取。
  static const String version = schemaVersion;

  /// 本税率表的生效日期：2026-01-01（增值税法施行日）。
  static DateTime get effectiveFrom => DateTime(2026, 1, 1);

  /// 资产文件路径（由 `tool/dump_tax_categories.dart` 从 [defaultCategories] 导出）。
  static const String assetPath = 'assets/data/tax_categories.json';

  final List<TaxCategory> _categories;

  /// 实际使用的税率表版本号。
  ///
  /// 用 [TaxKnowledgeBase.fromJson] 载入资产文件时会换成文件里的版本；
  /// 用默认构造（内置常量）时等于 [schemaVersion]。
  final String tableVersion;

  /// 实际使用的税率表生效日期。
  final DateTime tableEffectiveFrom;

  /// 运行期默认实例：资产文件加载成功后由 [useRuntimeTable] 换成版本化表，
  /// 加载失败则保持内置常量。构造函数本身永远不读它，避免隐式全局状态
  /// 影响单测；只有明确写了 `TaxKnowledgeBase.current` 的调用点才会用。
  static TaxKnowledgeBase _current = TaxKnowledgeBase();

  /// 当前生效的税率表（默认 = 内置常量）。
  static TaxKnowledgeBase get current => _current;

  /// 安装运行期税率表（[TaxRateTable] 加载成功后调用）。
  static void useRuntimeTable(TaxKnowledgeBase kb) => _current = kb;

  /// 恢复为内置常量（测试用）。
  static void resetCurrentForTest() => _current = TaxKnowledgeBase();

  /// 用内置常量（[defaultCategories]）构造。
  TaxKnowledgeBase({List<TaxCategory>? categories})
      : _categories = categories ?? defaultCategories,
        tableVersion = schemaVersion,
        tableEffectiveFrom = effectiveFrom;

  /// 用外置版本化 JSON 构造。
  ///
  /// 校验：版本号非空、税目非空。任何格式问题抛 [FormatException]，
  /// 由调用方决定回落到内置常量（[TaxKnowledgeBase]）还是报错。
  factory TaxKnowledgeBase.fromJson(Map<String, dynamic> json) {
    final version = json['schema_version'];
    if (version is! String || version.trim().isEmpty) {
      throw const FormatException('税率知识库缺少 schema_version');
    }
    final rawCategories = json['categories'];
    if (rawCategories is! List || rawCategories.isEmpty) {
      throw const FormatException('税率知识库 categories 为空');
    }
    final categories = <TaxCategory>[];
    for (final item in rawCategories) {
      if (item is! Map) continue;
      categories.add(TaxCategory.fromJson(Map<String, dynamic>.from(item)));
    }
    if (categories.isEmpty) {
      throw const FormatException('税率知识库 categories 解析后为空');
    }
    final effective = json['effective_from'];
    return TaxKnowledgeBase._parsed(
      categories: categories,
      tableVersion: version,
      tableEffectiveFrom: effective is String
          ? (DateTime.tryParse(effective) ?? TaxKnowledgeBase.effectiveFrom)
          : TaxKnowledgeBase.effectiveFrom,
    );
  }

  TaxKnowledgeBase._parsed({
    required List<TaxCategory> categories,
    required this.tableVersion,
    required this.tableEffectiveFrom,
  }) : _categories = List.unmodifiable(categories);

  /// 从 JSON 字符串构造。
  factory TaxKnowledgeBase.fromJsonString(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('税率知识库不是合法 JSON');
    }
    if (decoded is! Map) {
      throw const FormatException('税率知识库根节点必须是对象');
    }
    return TaxKnowledgeBase.fromJson(Map<String, dynamic>.from(decoded));
  }

  /// 内置税率表（唯一真源）。
  ///
  /// [assets/data/tax_categories.json] 由 `tool/dump_tax_categories.dart`
  /// 从这里导出，并有测试保证两边一致；应用运行时优先读资产文件，
  /// 读不到时回落到本常量。
  static List<TaxCategory> get defaultCategories {
    return [
      // ========== 食品类 ==========
      TaxCategory(
        id: 'food_general',
        name: '一般食品',
        keywords: [
          '食品',
          '零食',
          '饮料',
          '糖果',
          '饼干',
          '方便面',
          '罐头',
          '矿泉水',
          '纯净水',
          '瓶装水',
          '农夫山泉',
          '怡宝',
          '可口可乐',
          '百事',
        ],
        examples: ['薯片', '饼干', '糖果', '方便面', '罐头', '可乐', '农夫山泉', '瓶装水'],
        vatRate: 0.13,
        consumptionTax: null,
        legalBasis: '财政部 税务总局公告 2026 年第 9 号（13% 一般货物税率）',
        effectiveFrom: DateTime(2026, 1, 1),
        sourceUrl:
            'https://www.gov.cn/zhengce/zhengceku/2019-10/17/content_5441139.htm',
        notes: '深加工食品（薯片、饮料、糖果等）适用 13%。'
            '注意：初级农产品（蔬菜、水果、鲜奶等）适用 9%，不在此列；'
            '蔬菜与鲜活肉蛋在流通环节可能免税，见 food_agricultural。',
        taxCode: '103',
      ),
      TaxCategory(
        id: 'food_agricultural',
        name: '农产品',
        keywords: [
          '农产品',
          '粮食',
          '食用油',
          '大米',
          '面粉',
          '蔬菜',
          '水果',
          '苹果',
          '白菜',
          '鲜奶',
          '纯牛奶',
          '巴氏杀菌乳',
          '灭菌乳',
          '鸡蛋',
          '猪肉',
          '牛肉',
          '鸡肉',
        ],
        examples: [
          '大米',
          '面粉',
          '大豆油',
          '玉米',
          '鲜牛奶',
          '纯牛奶',
          '苹果',
          '白菜',
          '鸡蛋',
          '猪肉',
        ],
        vatRate: 0.09,
        consumptionTax: null,
        legalBasis: '财政部 税务总局公告 2026 年第 9 号 附件1《适用9%增值税税率货物范围注释》',
        effectiveFrom: DateTime(2026, 1, 1),
        sourceUrl:
            'https://www.gov.cn/zhengce/zhengceku/2019-10/17/content_5441139.htm',
        notes: '初级农产品适用 9%。其中鲜奶指各种哺乳类动物的乳汁及'
            '经净化、杀菌等加工工序生产的乳汁：按 GB 19645 生产的巴氏杀菌乳、'
            '按 GB 25190 生产的灭菌乳属于本范围（9%）。'
            '另注：蔬菜批发零售（财税〔2011〕137 号）与鲜活肉蛋流通（财税〔2012〕75 号）'
            '在流通环节免征增值税，小票上可能显示为无税。',
        taxCode: '101',
      ),
      TaxCategory(
        id: 'food_dairy_processed',
        name: '乳制品（深加工）',
        keywords: ['酸奶', '奶酪', '奶油', '调制乳', '舒化奶', '零乳糖牛奶', '乳饮料'],
        examples: ['酸奶', '奶酪', '奶油', '舒化奶', '零乳糖牛奶', '调制乳'],
        vatRate: 0.13,
        consumptionTax: null,
        legalBasis: '财政部 税务总局公告 2026 年第 9 号 附件1 一、(二)、2.(4)',
        effectiveFrom: DateTime(2026, 1, 1),
        sourceUrl:
            'https://www.gov.cn/zhengce/zhengceku/2019-10/17/content_5441139.htm',
        notes: '用鲜奶加工的各种奶制品（酸奶、奶酪、奶油等）以及按 GB 25191 生产的'
            '调制乳，不属于初级农产品，适用 13%。'
            '超市里最易错的一类：纯牛奶 9%，舒化奶/酸奶 13%，同货架不同税率。',
        taxCode: '103',
      ),

      // ========== 酒类 ==========
      TaxCategory(
        id: 'alcohol_baijiu',
        name: '白酒',
        keywords: ['白酒', '茅台', '五粮液', '剑南春', '泸州老窖', '汾酒'],
        examples: ['53 度飞天茅台', '五粮液 52 度', '剑南春'],
        vatRate: 0.13,
        consumptionTax: ConsumptionTaxConfig(
          type: ConsumptionTaxType.composite,
          compositeRate: 0.20,
          compositeAmountPerUnit: 1.0,
          unit: '500ml',
        ),
        legalBasis: '财税 [2006]33 号',
        effectiveFrom: DateTime(2006, 4, 1),
        sourceUrl:
            'http://www.mof.gov.cn/zhengwuxinxi/zhengcefabu/2006zcfb/200805/t20080524_34758.htm',
        notes: '复合计税：20% 从价 + 1 元/500ml 从量',
        taxCode: '1030301',
      ),
      TaxCategory(
        id: 'alcohol_beer',
        name: '啤酒',
        keywords: ['啤酒', '青岛啤酒', '雪花啤酒', '百威'],
        examples: ['青岛啤酒', '雪花纯生', '百威啤酒'],
        vatRate: 0.13,
        consumptionTax: ConsumptionTaxConfig(
          type: ConsumptionTaxType.specific,
          amountPerUnit: 250,
          unit: 'ton',
        ),
        legalBasis: '财税 [2006]33 号',
        effectiveFrom: DateTime(2006, 4, 1),
        sourceUrl:
            'http://www.mof.gov.cn/zhengwuxinxi/zhengcefabu/2006zcfb/200805/t20080524_34758.htm',
        notes: '从量计征：250 元/吨',
        taxCode: '1030302',
      ),
      TaxCategory(
        id: 'alcohol_wine',
        name: '葡萄酒',
        keywords: ['葡萄酒', '红酒', '香槟', '张裕', '长城'],
        examples: ['张裕干红', '长城葡萄酒', '香槟'],
        vatRate: 0.13,
        consumptionTax: ConsumptionTaxConfig(
          type: ConsumptionTaxType.adValorem,
          rate: 0.10,
        ),
        legalBasis: '财税 [2006]33 号',
        effectiveFrom: DateTime(2006, 4, 1),
        sourceUrl:
            'http://www.mof.gov.cn/zhengwuxinxi/zhengcefabu/2006zcfb/200805/t20080524_34758.htm',
        notes: '从价计征：10%',
        taxCode: '1030303',
      ),

      // ========== 化妆品类 ==========
      TaxCategory(
        id: 'cosmetics_high',
        name: '高档化妆品',
        keywords: ['化妆品', '口红', '粉底', '香水', '精华', '面霜', '眼霜'],
        examples: ['迪奥口红', '兰蔻粉底', '雅诗兰黛精华', '香奈儿香水'],
        vatRate: 0.13,
        consumptionTax: ConsumptionTaxConfig(
          type: ConsumptionTaxType.adValorem,
          rate: 0.15,
        ),
        priceThreshold: PriceThreshold(
          pricePerUnit: 10.0,
          unit: 'ml 或 g',
          description: '单价≥10元/毫升或克',
        ),
        legalBasis: '财税 [2016]103 号',
        effectiveFrom: DateTime(2016, 10, 1),
        sourceUrl:
            'https://www.chinatax.gov.cn/chinatax/n810341/n810765/n1990035/201609/c2457669/content.html',
        notes: '高档化妆品需同时缴纳增值税（13%）和消费税（15%）；'
            '普通美容、修饰类化妆品自 2016-10-01 起不再征收消费税',
        taxCode: '1050101',
      ),
      TaxCategory(
        id: 'cosmetics_ordinary',
        name: '普通化妆品',
        keywords: ['护肤品', '洗面奶', '面膜', '护手霜'],
        examples: ['洗面奶', '补水面膜', '护手霜'],
        vatRate: 0.13,
        consumptionTax: null,
        legalBasis: '财税 [2016]103 号',
        effectiveFrom: DateTime(2016, 10, 1),
        sourceUrl:
            'https://www.chinatax.gov.cn/chinatax/n810341/n810765/n1990035/201609/c2457669/content.html',
        notes: '自 2016-10-01 起取消对普通美容、修饰类化妆品的消费税，'
            '只缴增值税',
        taxCode: '1050102',
      ),

      // ========== 燃油类 ==========
      TaxCategory(
        id: 'fuel_gasoline',
        name: '汽油',
        keywords: ['汽油', '92#', '95#', '98#', '加油'],
        examples: ['92 号汽油', '95 号汽油', '98 号汽油'],
        vatRate: 0.13,
        consumptionTax: ConsumptionTaxConfig(
          type: ConsumptionTaxType.specific,
          amountPerUnit: 1.52,
          unit: 'liter',
        ),
        legalBasis: '财税 [2015]11 号',
        effectiveFrom: DateTime(2015, 1, 13),
        sourceUrl:
            'https://fgk.chinatax.gov.cn/zcfgk/c102416/c5203976/content.html',
        notes: '从量计征，每升 1.52 元',
        taxCode: '10701',
      ),
      TaxCategory(
        id: 'fuel_diesel',
        name: '柴油',
        keywords: ['柴油', '0#', '-10#'],
        examples: ['0 号柴油', '-10 号柴油'],
        vatRate: 0.13,
        consumptionTax: ConsumptionTaxConfig(
          type: ConsumptionTaxType.specific,
          amountPerUnit: 1.2,
          unit: 'liter',
        ),
        legalBasis: '财税 [2015]11 号',
        effectiveFrom: DateTime(2015, 1, 13),
        sourceUrl:
            'https://fgk.chinatax.gov.cn/zcfgk/c102416/c5203976/content.html',
        notes: '从量计征，每升 1.2 元',
        taxCode: '10702',
      ),

      // ========== 烟草类 ==========
      TaxCategory(
        id: 'tobacco_cigarette',
        name: '卷烟',
        keywords: ['香烟', '卷烟', '烟草', '中华', '玉溪', '黄鹤楼'],
        examples: ['中华香烟', '玉溪', '黄鹤楼'],
        vatRate: 0.13,
        consumptionTax: ConsumptionTaxConfig(
          type: ConsumptionTaxType.composite,
          compositeRate: 0.56,
          compositeAmountPerUnit: 0.003,
          unit: 'piece',
        ),
        legalBasis: '财税 [2015]60 号',
        effectiveFrom: DateTime(2015, 5, 10),
        sourceUrl: 'https://12366.chinatax.gov.cn/bzds/016/016-5-3.html',
        notes: '复合计税：56% 从价 + 0.003 元/支从量',
        taxCode: '1030101',
      ),

      // ========== 餐饮服务 ==========
      TaxCategory(
        id: 'service_catering',
        name: '餐饮服务',
        keywords: [
          '餐厅',
          '饭店',
          '外卖',
          '美食',
          '餐饮',
          '小吃',
          '快餐',
          '拉面',
          '面馆',
          '米粉',
          '米线',
          '馄饨',
          '饺子',
          '麻辣烫',
          '火锅',
          '烧烤',
          '包子',
        ],
        examples: ['海底捞', '肯德基', '美团外卖', '麦当劳'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
        effectiveFrom: DateTime(2016, 5, 1),
        sourceUrl:
            'https://www.gov.cn/gongbao/content/2016/content_5088782.htm',
        notes: '餐饮服务适用 6% 税率，无消费税',
        taxCode: '3070401',
      ),
      TaxCategory(
        id: 'service_beverage_shop',
        name: '饮品店',
        keywords: ['奶茶', '咖啡', '饮品', '星巴克', '喜茶', '奈雪'],
        examples: ['星巴克', '喜茶', '奈雪的茶', '瑞幸咖啡'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
        effectiveFrom: DateTime(2016, 5, 1),
        sourceUrl:
            'https://www.gov.cn/gongbao/content/2016/content_5088782.htm',
        notes: '饮品制作销售按餐饮服务征税',
        taxCode: '3070401',
      ),

      // ========== 生活服务 ==========
      TaxCategory(
        id: 'service_haircut',
        name: '理发服务',
        keywords: ['理发', '美发', '造型', '剪发', '烫发', '染发'],
        examples: ['理发店', '造型工作室', '美发沙龙'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
        effectiveFrom: DateTime(2016, 5, 1),
        sourceUrl:
            'https://www.gov.cn/gongbao/content/2016/content_5088782.htm',
        taxCode: '3070501',
      ),
      TaxCategory(
        id: 'service_hotel',
        name: '住宿服务',
        keywords: ['酒店', '宾馆', '旅馆', '民宿', '住宿'],
        examples: ['如家酒店', '希尔顿', 'Airbnb 民宿'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
        effectiveFrom: DateTime(2016, 5, 1),
        sourceUrl:
            'https://www.gov.cn/gongbao/content/2016/content_5088782.htm',
        taxCode: '3070301',
      ),
      TaxCategory(
        id: 'service_taxi',
        name: '出租车/网约车',
        keywords: ['出租车', '滴滴', '网约车', '打车'],
        examples: ['滴滴出行', '出租车', 'Uber'],
        vatRate: 0.09,
        consumptionTax: null,
        legalBasis: '财政部 税务总局 海关总署公告 2019 年第 39 号',
        effectiveFrom: DateTime(2019, 4, 1),
        sourceUrl:
            'https://www.gov.cn/zhengce/zhengceku/2019-10/17/content_5441139.htm',
        notes: '出租车、网约车属「交通运输服务」（陆路运输服务），'
            '适用 9% 税率；6% 是现代服务（如平台信息服务费）的档次，'
            '票面若同时出现 6% 行，多为平台服务费而非客运服务本身',
        taxCode: '3070101',
      ),

      // ========== 零售百货 ==========
      TaxCategory(
        id: 'retail_supermarket',
        name: '超市零售',
        keywords: ['超市', '便利店', '便利店', '永辉', '沃尔玛', '家乐福'],
        examples: ['永辉超市', '7-11', '全家便利店'],
        vatRate: 0.13,
        consumptionTax: null,
        legalBasis: '财税 [2019]39 号',
        effectiveFrom: DateTime(2019, 4, 1),
        sourceUrl:
            'https://www.gov.cn/zhengce/zhengceku/2019-10/17/content_5441139.htm',
        notes: '综合零售，具体税率根据商品类型确定',
        taxCode: '10399',
      ),
      TaxCategory(
        id: 'retail_clothing',
        name: '服装零售',
        keywords: ['衣服', '服装', '鞋帽', '优衣库', 'ZARA', 'H&M'],
        examples: ['T 恤', '牛仔裤', '运动鞋', '帽子'],
        vatRate: 0.13,
        consumptionTax: null,
        legalBasis: '财税 [2019]39 号',
        effectiveFrom: DateTime(2019, 4, 1),
        sourceUrl:
            'https://www.gov.cn/zhengce/zhengceku/2019-10/17/content_5441139.htm',
        taxCode: '102',
      ),
      TaxCategory(
        id: 'retail_pharmacy',
        name: '药品零售',
        keywords: ['药店', '药品', '药房', '同仁堂', '大药房', '益丰', '老百姓'],
        examples: ['感冒药', '维生素', '创可贴'],
        vatRate: 0.13,
        consumptionTax: null,
        legalBasis: '财税 [2019]39 号',
        effectiveFrom: DateTime(2019, 4, 1),
        sourceUrl:
            'https://www.gov.cn/zhengce/zhengceku/2019-10/17/content_5441139.htm',
        notes: '药品零售适用 13% 税率',
        taxCode: '104',
      ),

      // ========== 娱乐服务 ==========
      TaxCategory(
        id: 'entertainment_movie',
        name: '电影放映',
        keywords: ['电影', '影院', '电影院', 'IMAX'],
        examples: ['万达影城', 'CGV 影城'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
        effectiveFrom: DateTime(2016, 5, 1),
        sourceUrl:
            'https://www.gov.cn/gongbao/content/2016/content_5088782.htm',
        taxCode: '3070601',
      ),
      TaxCategory(
        id: 'entertainment_ktv',
        name: 'KTV 娱乐',
        keywords: ['KTV', '唱歌', '量贩式 KTV'],
        examples: ['好乐迪', '钱柜 KTV'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
        effectiveFrom: DateTime(2016, 5, 1),
        sourceUrl:
            'https://www.gov.cn/gongbao/content/2016/content_5088782.htm',
        taxCode: '3070701',
      ),

      // ========== 教育服务 ==========
      TaxCategory(
        id: 'service_education',
        name: '教育培训',
        keywords: ['培训', '教育', '辅导', '课程', '新东方', '学而思'],
        examples: ['英语培训', '数学辅导', '技能培训'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
        effectiveFrom: DateTime(2016, 5, 1),
        sourceUrl:
            'https://www.gov.cn/gongbao/content/2016/content_5088782.htm',
        notes: '教育服务适用 6% 税率',
        taxCode: '3070801',
      ),

      // ========== 电信服务 ==========
      TaxCategory(
        id: 'service_telecom',
        name: '电信服务',
        keywords: ['电信', '移动', '联通', '通信', '运营商', '宽带', '话费'],
        examples: ['中国移动', '中国联通', '中国电信'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
        effectiveFrom: DateTime(2016, 5, 1),
        sourceUrl:
            'https://www.gov.cn/gongbao/content/2016/content_5088782.htm',
        notes: '增值电信服务（短信、流量、宽带上网等）适用 6%；'
            '基础电信服务（语音通话等）适用 9%',
        taxCode: '3070201',
      ),

      // ========== 公用事业 ==========
      // 公用事业在同一「电费/水费/燃气费」场景下税率并不同档，
      // 原先合并为一条 13% 是错的，故拆成电力 / 自来水 / 天然气三条。
      TaxCategory(
        id: 'service_utility_power',
        parent: 'service_utility',
        name: '电费',
        keywords: ['电费', '用电', '电力', '供电', '电网', '国网', '南方电网'],
        examples: ['电费', '国家电网', '居民用电', '商业用电'],
        vatRate: 0.13,
        consumptionTax: null,
        legalBasis: '财政部 税务总局 海关总署公告 2019 年第 39 号',
        effectiveFrom: DateTime(2019, 4, 1),
        sourceUrl:
            'https://www.gov.cn/zhengce/zhengceku/2019-10/17/content_5441139.htm',
        notes: '电力属于货物，适用 13% 税率',
        taxCode: '1100101',
      ),
      TaxCategory(
        id: 'service_utility_water',
        parent: 'service_utility',
        name: '自来水',
        keywords: ['水费', '自来水', '供水', '水务', '用水'],
        examples: ['水费', '自来水公司', '居民用水'],
        vatRate: 0.09,
        consumptionTax: null,
        legalBasis: '财政部 税务总局 海关总署公告 2019 年第 39 号',
        effectiveFrom: DateTime(2019, 4, 1),
        sourceUrl:
            'https://www.gov.cn/zhengce/zhengceku/2019-10/17/content_5441139.htm',
        notes: '自来水适用 9% 低税率；自来水公司销售自来水按简易办法'
            '依 3% 征收率计征（必须适用，不得抵扣进项），'
            '物业转售自来水可按 3% 简易计税，故票面可能为 3%',
        taxCode: '1100301',
      ),
      TaxCategory(
        id: 'service_utility_gas',
        parent: 'service_utility',
        name: '天然气',
        keywords: ['燃气', '燃气费', '天然气', '煤气', '液化气', '液化石油气'],
        examples: ['燃气费', '天然气', '居民用气'],
        vatRate: 0.09,
        consumptionTax: null,
        legalBasis: '财政部 税务总局 海关总署公告 2019 年第 39 号',
        effectiveFrom: DateTime(2019, 4, 1),
        sourceUrl:
            'https://www.gov.cn/zhengce/zhengceku/2019-10/17/content_5441139.htm',
        notes: '天然气、煤气、石油液化气、沼气等适用 9% 低税率',
        taxCode: '1100201',
      ),

      // ========== 健身服务 ==========
      TaxCategory(
        id: 'service_fitness',
        name: '健身服务',
        keywords: ['健身', '游泳', '瑜伽', '健身房', '威尔士', '一兆韦德'],
        examples: ['健身房', '瑜伽课', '游泳馆'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
        effectiveFrom: DateTime(2016, 5, 1),
        sourceUrl:
            'https://www.gov.cn/gongbao/content/2016/content_5088782.htm',
        notes: '文化体育服务适用 6% 税率',
        taxCode: '3070602',
      ),
    ];
  }

  /// 搜索税目类别
  ///
  /// [query] 查询关键词
  /// [category] 可选，限定类别范围
  Future<List<TaxCategory>> search(String query, {String? category}) async {
    final queryLower = query.toLowerCase();

    return _categories.where((c) {
      // 类别过滤
      if (category != null && c.id != category) {
        return false;
      }

      // 关键词匹配
      final matchKeywords =
          c.keywords.any((k) => k.toLowerCase().contains(queryLower));

      // 名称匹配
      final matchName = c.name.toLowerCase().contains(queryLower);

      // 示例商品匹配
      final matchExamples =
          c.examples.any((e) => e.toLowerCase().contains(queryLower));

      return matchKeywords || matchName || matchExamples;
    }).toList();
  }

  /// 根据 ID 获取税目类别
  TaxCategory? getById(String id) {
    try {
      return _categories.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }

  /// 获取所有类别
  List<TaxCategory> getAll() => List.unmodifiable(_categories);

  /// 根据商户名推断可能的类别
  Future<List<TaxCategory>> inferFromMerchant(String merchantName) async {
    final nameLower = merchantName.toLowerCase();

    // 精确匹配关键词 + 示例
    final results = <TaxCategory>[];
    for (final category in _categories) {
      bool matched = false;

      // 检查关键词
      for (final keyword in category.keywords) {
        if (nameLower.contains(keyword.toLowerCase())) {
          results.add(category);
          matched = true;
          break;
        }
      }

      // 如果关键词没匹配，检查示例
      if (!matched) {
        for (final example in category.examples) {
          if (nameLower.contains(example.toLowerCase())) {
            results.add(category);
            break;
          }
        }
      }
    }

    return results;
  }

  /// 获取默认附加税规则
  SurchargeRules getDefaultSurchargeRules() {
    return SurchargeRules(
      urbanMaintenance: {
        'urban': 0.07, // 市区
        'county': 0.05, // 县镇
        'rural': 0.01, // 乡村
      },
      education: 0.03,
      localEducation: 0.02,
    );
  }
}
