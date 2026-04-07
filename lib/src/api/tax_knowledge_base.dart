import 'policy_model.dart';

/// 本地税率知识库
///
/// 提供商品类别查询、税率匹配等功能
class TaxKnowledgeBase {
  final List<TaxCategory> _categories;

  TaxKnowledgeBase({List<TaxCategory>? categories})
      : _categories = categories ?? _loadDefault();

  /// 加载默认知识库
  static List<TaxCategory> _loadDefault() {
    return [
      // ========== 食品类 ==========
      TaxCategory(
        id: 'food_general',
        name: '一般食品',
        keywords: ['食品', '零食', '饮料', '水果', '蔬菜', '糖果', '饼干'],
        examples: ['薯片', '饼干', '苹果', '白菜', '牛奶'],
        vatRate: 0.13,
        consumptionTax: null,
        legalBasis: '财税 [2019]39 号',
        notes: '一般食品适用 13% 增值税率',
        taxCode: '103',
      ),
      TaxCategory(
        id: 'food_agricultural',
        name: '农产品',
        keywords: ['农产品', '粮食', '食用油', '大米', '面粉'],
        examples: ['大米', '面粉', '大豆油', '玉米'],
        vatRate: 0.09,
        consumptionTax: null,
        legalBasis: '财税 [2019]39 号',
        notes: '初级农产品适用低税率 9%',
        taxCode: '101',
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
        legalBasis: '财税 [2016]129 号',
        notes: '高档化妆品需同时缴纳增值税和消费税',
        taxCode: '1050101',
      ),
      TaxCategory(
        id: 'cosmetics_ordinary',
        name: '普通化妆品',
        keywords: ['护肤品', '洗面奶', '面膜', '护手霜'],
        examples: ['洗面奶', '补水面膜', '护手霜'],
        vatRate: 0.13,
        consumptionTax: null,
        legalBasis: '财税 [2016]129 号',
        notes: '普通化妆品不征收消费税',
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
        notes: '复合计税：56% 从价 + 0.003 元/支从量',
        taxCode: '1030101',
      ),

      // ========== 餐饮服务 ==========
      TaxCategory(
        id: 'service_catering',
        name: '餐饮服务',
        keywords: ['餐厅', '饭店', '外卖', '美食', '餐饮', '小吃', '快餐'],
        examples: ['海底捞', '肯德基', '美团外卖', '麦当劳'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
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
        taxCode: '3070301',
      ),
      TaxCategory(
        id: 'service_taxi',
        name: '出租车/网约车',
        keywords: ['出租车', '滴滴', '网约车', '打车'],
        examples: ['滴滴出行', '出租车', 'Uber'],
        vatRate: 0.06,
        consumptionTax: null,
        legalBasis: '财税 [2016]36 号',
        notes: '陆路运输服务适用 6% 税率',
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
        notes: '基础电信服务适用 6% 税率',
        taxCode: '3070201',
      ),

      // ========== 公用事业 ==========
      TaxCategory(
        id: 'service_utility',
        name: '公用事业',
        keywords: ['电费', '水电', '燃气', '天然气', '自来水'],
        examples: ['电费', '水费', '燃气费'],
        vatRate: 0.13,
        consumptionTax: null,
        legalBasis: '财税 [2019]39 号',
        notes: '电力、燃气等适用 13% 税率',
        taxCode: '10801',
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
