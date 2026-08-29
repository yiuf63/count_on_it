import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../api/salary_tax_calculator.dart';

/// "纳税贡献"分享卡片：把税负光谱浓缩成一张可转发的图。
///
/// 叙事框架为"纳税光荣"——强调贡献与看见，而非控诉。
class ShareCard extends StatelessWidget {
  final SalaryTaxBreakdown breakdown;

  const ShareCard({super.key, required this.breakdown});

  @override
  Widget build(BuildContext context) {
    final r = breakdown;
    final year = DateTime.now().year;

    return Container(
      width: 320,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1E3A5F), Color(0xFF2E5A8F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '我的纳税足迹',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 14,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '原来我今年已经\n默默贡献了这么多',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 16,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '¥${r.annualTotalBurden.toStringAsFixed(0)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 40,
              fontWeight: FontWeight.bold,
            ),
          ),
          Text(
            '$year 年度 · 个税 + 社保 + 公积金（含单位缴纳）',
            style: const TextStyle(color: Colors.white60, fontSize: 11),
          ),
          const SizedBox(height: 20),
          _cardRow('个人所得税', r.annualPersonalIncomeTax),
          _cardRow('我缴纳的社保与公积金', r.annualPersonalContributions),
          _cardRow('单位为我缴纳的（隐藏层）', r.annualEmployerContributions),
          const SizedBox(height: 16),
          const Text(
            '税收无处不在，看见就是意识的开始。',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
          const SizedBox(height: 8),
          const Text(
            '— Count On It · 你的税负透视',
            style: TextStyle(color: Colors.white54, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _cardRow(String label, double value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
          Text('¥${value.toStringAsFixed(0)}',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// 分享卡片启动器：截图 + 分享/保存。
///
/// 移动端：截图后复制到剪贴板并提示保存（避免引入额外原生分享依赖）。
/// Web：提示用户截图（浏览器沙箱限制）。
class ShareCardLauncher extends StatelessWidget {
  final Widget child;
  final SalaryTaxBreakdown breakdown;

  const ShareCardLauncher({
    super.key,
    required this.child,
    required this.breakdown,
  });

  Future<Uint8List?> _capture(GlobalKey key) async {
    try {
      final boundary = key.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) return null;
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } catch (e) {
      debugPrint('卡片截图失败: $e');
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final boundaryKey = GlobalKey();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: RepaintBoundary(key: boundaryKey, child: child),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            final bytes = await _capture(boundaryKey);
            if (bytes == null) {
              messenger.showSnackBar(
                const SnackBar(content: Text('生成卡片失败，请重试')),
              );
              return;
            }
            await Clipboard.setData(ClipboardData(text: _shareText()));
            messenger.showSnackBar(
              SnackBar(
                content: Text(kIsWeb ? '请长按/右键保存卡片图片后分享' : '卡片文字已复制，可截图分享'),
              ),
            );
          },
          icon: const Icon(Icons.share),
          label: const Text('分享我的纳税足迹'),
        ),
      ],
    );
  }

  String _shareText() {
    final r = breakdown;
    final year = DateTime.now().year;
    return '原来我 $year 年已经默默贡献了 '
        '¥${r.annualTotalBurden.toStringAsFixed(0)} 的税与社保'
        '（含单位为我缴纳的隐藏部分）。'
        '税收无处不在，看见就是意识的开始。—— Count On It';
  }
}
