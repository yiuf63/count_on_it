import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:universal_io/io.dart';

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

/// 分享卡片启动器：截图生成卡片图片并直接分享。
///
/// 移动端：写入临时文件后经系统分享面板发出（微信/相册等）。
/// Web：经 Web Share API 分享（不支持时降级为复制文案）。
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

  /// 分享卡片图片；失败时降级为复制文案
  Future<void> _share(ScaffoldMessengerState messenger, Uint8List bytes) async {
    try {
      if (kIsWeb) {
        final xfile = XFile.fromData(
          bytes,
          mimeType: 'image/png',
          name: 'count-on-it.png',
        );
        await Share.shareXFiles([xfile], text: _shareText());
      } else {
        final dir = await getTemporaryDirectory();
        final path = p.join(dir.path,
            'count-on-it-${DateTime.now().millisecondsSinceEpoch}.png');
        await File(path).writeAsBytes(bytes);
        await Share.shareXFiles([XFile(path)], text: _shareText());
      }
    } catch (e) {
      debugPrint('图片分享失败，降级为复制文案: $e');
      await Clipboard.setData(ClipboardData(text: _shareText()));
      messenger.showSnackBar(const SnackBar(content: Text('卡片文案已复制，可截图分享')));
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
            await _share(messenger, bytes);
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
