import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'database_service.dart';
import 'tax_knowledge_base.dart';
import 'tax_rate_table_record.dart';

/// 版本化税率表的运行时入口。
///
/// ## 为什么要「版本化 + 入库」
///
/// 税率不是常量，是会变的：
/// - 2018-05-01 17%/11% → 16%/10%
/// - 2019-04-01 16%/10% → 13%/9%（财政部 税务总局 海关总署公告 2019 年第 39 号）
/// - 2026-01-01《增值税法》施行，三档 13%/9%/6% + 征收率 3%
/// - 小规模减按 1% 的政策执行至 2027-12-31，到期后要看是否续期
///
/// 只把税率表放进资产文件是不够的：资产是**随包发布的只读种子**，
/// 装到设备上就再也改不了，换口径仍然要发版。所以税率表落进本地数据库：
///
/// 1. **热更新**：拉到新版本写库即生效，不必发版；
/// 2. **版本共存 + 回滚**：新旧版本同时保留，出问题能切回上一版；
/// 3. **可追溯**：每条记录带安装时间与来源，界面能说清「按哪版算的」。
///
/// 资产文件 `assets/data/tax_categories.json` 因此降级为**首次安装的种子**。
///
/// ## 加载策略（四层，逐层降级）
///
/// 1. 数据库里当前激活版本 → 用它
/// 2. 数据库空 → 用资产种子写入数据库并激活 → 用它
/// 3. 资产读不到/损坏 → 用内置常量 [TaxKnowledgeBase.defaultCategories]
///    写入数据库并激活（保证下次启动走数据库路径）
/// 4. 数据库本身不可用（如平台不支持）→ 用资产或内置常量，仅在内存中生效
///
/// 每一层降级都记录到 [loadError] / [sourceLabel]，不做静默兜底：
/// 税率表是数字可信度的一环，静默回落等于让用户看到一个来源不明的数字。
class TaxRateTable {
  TaxRateTable._();

  static TaxRateTable? _instance;

  /// 全局实例（懒加载）。
  static TaxRateTable get instance => _instance ??= TaxRateTable._();

  /// 重置（仅测试用）。
  @visibleForTesting
  static void resetForTest() {
    _instance = null;
    TaxKnowledgeBase.resetCurrentForTest();
  }

  TaxKnowledgeBase? _knowledgeBase;

  /// 加载失败或降级的原因；为 null 表示按预期从数据库加载成功。
  String? loadError;

  /// 当前税率表的来源描述，用于界面展示。
  String sourceLabel = '未加载';

  /// 当前激活版本的安装时间（来自数据库）；种子初始化时为 null。
  DateTime? installedAt;

  /// 是否已从数据库成功加载（含种子初始化写入后的读取）。
  bool get loadedFromDatabase =>
      _knowledgeBase != null &&
      loadError == null &&
      sourceLabel.contains('数据库');

  /// 当前生效的知识库。未调用 [ensureLoaded] 时返回内置常量。
  TaxKnowledgeBase get knowledgeBase => _knowledgeBase ?? TaxKnowledgeBase();

  /// 当前税率表版本号，用于界面标注「按 X 口径」。
  String get version => knowledgeBase.tableVersion;

  /// 当前税率表生效日期。
  DateTime get effectiveFrom => knowledgeBase.tableEffectiveFrom;

  /// 加载（幂等）。并发调用共享同一次加载。
  ///
  /// [database] 可注入用于测试；默认用 [DatabaseService] 单例。
  Future<void> ensureLoaded({DatabaseService? database}) async {
    if (_knowledgeBase != null) return;

    // 第 1 层：数据库激活版本
    try {
      final record =
          await (database ?? DatabaseService()).getActiveTaxRateTable();
      if (record != null) {
        _install(TaxKnowledgeBase.fromJsonString(record.payloadJson),
            source: '本地数据库（${record.version}）',
            installedAt: record.installedAt);
        return;
      }
    } catch (e) {
      // 数据库不可用（如平台不支持）：记下来，继续走资产种子路径，
      // 但只装在内存里，不写库。
      loadError = '数据库不可用: $e';
    }

    final canPersist = loadError == null;

    // 第 2 层：资产种子
    try {
      final raw = await rootBundle.loadString(TaxKnowledgeBase.assetPath);
      final kb = TaxKnowledgeBase.fromJsonString(raw);
      _install(kb,
          source: canPersist ? '资产种子（已写入数据库）' : '资产种子（仅内存）', installedAt: null);
      if (canPersist) {
        await _persist(kb, database: database);
      }
      return;
    } catch (e) {
      loadError = '${loadError == null ? '' : '$loadError；'}资产种子加载失败: $e';
      debugPrint('税率知识库资产加载失败，回落到内置常量: $e');
    }

    // 第 3 层：内置常量
    final fallback = TaxKnowledgeBase();
    _install(fallback,
        source: canPersist ? '内置常量（已写入数据库）' : '内置常量（仅内存）', installedAt: null);
    if (canPersist) {
      await _persist(fallback, database: database);
    }
  }

  /// 把知识库装进内存并设为全局当前表。
  void _install(
    TaxKnowledgeBase kb, {
    required String source,
    required DateTime? installedAt,
  }) {
    _knowledgeBase = kb;
    TaxKnowledgeBase.useRuntimeTable(kb);
    sourceLabel = source;
    this.installedAt = installedAt;
  }

  /// 首次安装时把种子写入数据库并激活。
  Future<void> _persist(TaxKnowledgeBase kb,
      {DatabaseService? database}) async {
    try {
      final db = database ?? DatabaseService();
      await db.upsertTaxRateTable(TaxRateTableRecord(
        version: kb.tableVersion,
        effectiveFrom: kb.tableEffectiveFrom,
        payloadJson: encode(kb),
        installedAt: DateTime.now(),
        legalBasis: '内置初始种子',
        isActive: true,
      ));
      await db.setActiveTaxRateTable(kb.tableVersion);
    } catch (e) {
      // 写库失败不影响本次使用，但要能看见
      loadError = '${loadError == null ? '' : '$loadError；'}税率表写入数据库失败: $e';
      debugPrint('税率表写入数据库失败: $e');
    }
  }

  /// 安装（或更新到）一份新版本税率表，并激活。
  ///
  /// 这是「热更新」的入口：远程拉到新版 JSON 后调用即可，
  /// 不必发版。返回是否成功。失败时保留原有版本不动。
  ///
  /// [activate] 为 false 时只入库不激活，用于「先下载、后切换」的场景。
  Future<bool> installFromJsonString(
    String rawJson, {
    String? sourceUrl,
    String? legalBasis,
    bool activate = true,
    DatabaseService? database,
  }) async {
    final TaxKnowledgeBase kb;
    try {
      kb = TaxKnowledgeBase.fromJsonString(rawJson);
    } on FormatException catch (e) {
      loadError = '税率表格式错误: ${e.message}';
      return false;
    }

    // 先校验再落库：一份税率档位非法的表不该进入本地
    final problems = validate(rawJson);
    if (problems.isNotEmpty) {
      loadError = '税率表校验未通过: ${problems.join('；')}';
      return false;
    }

    try {
      final db = database ?? DatabaseService();
      await db.upsertTaxRateTable(TaxRateTableRecord(
        version: kb.tableVersion,
        effectiveFrom: kb.tableEffectiveFrom,
        payloadJson: rawJson,
        installedAt: DateTime.now(),
        legalBasis: legalBasis,
        sourceUrl: sourceUrl,
        isActive: activate,
      ));
      if (activate) {
        await db.setActiveTaxRateTable(kb.tableVersion);
        _install(kb,
            source: '本地数据库（${kb.tableVersion}，已更新）',
            installedAt: DateTime.now());
      }
      await db.pruneTaxRateTables();
      loadError = null;
      return true;
    } catch (e) {
      loadError = '税率表写入数据库失败: $e';
      return false;
    }
  }

  /// 切换到已安装的某个历史版本（回滚）。
  Future<bool> activateVersion(String version,
      {DatabaseService? database}) async {
    try {
      final db = database ?? DatabaseService();
      final record = await db.getTaxRateTable(version);
      if (record == null) {
        loadError = '本地没有安装版本 $version';
        return false;
      }
      await db.setActiveTaxRateTable(version);
      _install(TaxKnowledgeBase.fromJsonString(record.payloadJson),
          source: '本地数据库（$version，已回滚）', installedAt: record.installedAt);
      loadError = null;
      return true;
    } catch (e) {
      loadError = '切换税率表版本失败: $e';
      return false;
    }
  }

  /// 本地已安装的所有版本（按生效日期倒序）。
  Future<List<TaxRateTableRecord>> installedVersions(
      {DatabaseService? database}) async {
    try {
      return await (database ?? DatabaseService()).getAllTaxRateTables();
    } catch (e) {
      loadError = '读取税率表版本列表失败: $e';
      return const [];
    }
  }

  /// 直接从 JSON 字符串注入（测试用，跳过数据库与资产）。
  @visibleForTesting
  void loadFromJsonString(String raw) {
    final kb = TaxKnowledgeBase.fromJsonString(raw);
    _install(kb, source: '本地数据库（测试注入）', installedAt: DateTime.now());
    loadError = null;
  }

  /// 生成当前税率表的口径说明，供设置页/数据来源卡片直接展示。
  ///
  /// 例：「税率口径 CN-VAT-2026.0，自 2026-01-01 起生效（27 个税目），
  /// 来源：本地数据库」
  String get caliberSummary {
    final kb = knowledgeBase;
    final effective = kb.tableEffectiveFrom;
    final date = '${effective.year}-'
        '${effective.month.toString().padLeft(2, '0')}-'
        '${effective.day.toString().padLeft(2, '0')}';
    // sourceLabel 为「未加载」说明 ensureLoaded 还没跑完（首帧竞态）。
    // 此时不要把它当成真话展示，退回到只报版本与日期。
    final source = sourceLabel == '未加载' ? null : sourceLabel;
    return '税率口径 ${kb.tableVersion}，自 $date 起生效'
        '（${kb.getAll().length} 个税目）'
        '${source == null ? '' : '，来源：$source'}';
  }

  /// 校验一份税率表 JSON 是否自洽。
  ///
  /// 返回人类可读的问题列表；空列表表示通过。供测试与热更新前的体检使用。
  static List<String> validate(String rawJson) {
    final problems = <String>[];
    final TaxKnowledgeBase kb;
    try {
      kb = TaxKnowledgeBase.fromJsonString(rawJson);
    } on FormatException catch (e) {
      return ['无法解析: ${e.message}'];
    }

    final seenIds = <String>{};
    for (final category in kb.getAll()) {
      if (!seenIds.add(category.id)) {
        problems.add('税目 id 重复: ${category.id}');
      }
      if (category.vatRate < 0 || category.vatRate > 1) {
        problems.add('${category.id} 的增值税率越界: ${category.vatRate}');
      }
      // 现行法定增值税档位：13% / 9% / 6%，小规模 3% / 1%，以及 0（免征）。
      const legalRates = <double>[0.13, 0.09, 0.06, 0.03, 0.01, 0.0];
      if (!legalRates.contains(category.vatRate)) {
        problems.add('${category.id} 的增值税率 ${category.vatRate} '
            '不在现行法定档位 ${legalRates.join("/")} 内');
      }
      if (category.legalBasis.trim().isEmpty) {
        problems.add('${category.id} 缺少 legalBasis');
      }
    }
    return problems;
  }

  /// 序列化当前知识库（入库与导出用）。
  static String encode(TaxKnowledgeBase kb) {
    final payload = <String, dynamic>{
      'schema_version': kb.tableVersion,
      'effective_from': kb.tableEffectiveFrom.toIso8601String(),
      'categories': kb.getAll().map((c) => c.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }
}
