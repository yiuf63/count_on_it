// 把内置税率知识库导出为带版本元数据的 JSON 资产。
//
// 用法：dart run tool/dump_tax_categories.dart
// 输出：assets/data/tax_categories.json
//
// 之所以不手工维护 JSON：内置知识库是唯一真源（有测试覆盖），
// 导出脚本保证两边永远一致；改税率只需改 Dart 再重跑一次。
//
// 直接写文件而不是 print 到 stdout：`dart run` 会往 stdout 里混入
// "Running build hooks..." 之类的构建日志，重定向会污染 JSON。
import 'dart:convert';
import 'dart:io';

import 'package:count_on_it/src/api/tax_knowledge_base.dart';

void main() {
  final kb = TaxKnowledgeBase();
  final payload = <String, dynamic>{
    'schema_version': TaxKnowledgeBase.schemaVersion,
    'effective_from': TaxKnowledgeBase.effectiveFrom.toIso8601String(),
    'legal_basis': '《中华人民共和国增值税法》（2026-01-01 施行）及配套公告',
    'source_url':
        'https://www.gov.cn/yaowen/liebiao/202412/content_6994557.htm',
    'categories': kb.getAll().map((c) => c.toJson()).toList(),
  };
  const encoder = JsonEncoder.withIndent('  ');
  final file = File('assets/data/tax_categories.json');
  file.writeAsStringSync('${encoder.convert(payload)}\n');
  stderr.writeln('已写入 ${file.path}（${kb.getAll().length} 个税目）');
}
