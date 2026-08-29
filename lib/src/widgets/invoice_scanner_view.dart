import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:count_on_it/src/api/invoice_parser.dart';

/// 发票二维码扫描界面
class InvoiceScannerView extends StatefulWidget {
  const InvoiceScannerView({super.key});

  @override
  State<InvoiceScannerView> createState() => _InvoiceScannerViewState();
}

class _InvoiceScannerViewState extends State<InvoiceScannerView> {
  MobileScannerController? _controller;
  bool _isProcessing = false;
  final TorchState _torchState = TorchState.off;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('扫描发票二维码'),
        centerTitle: true,
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: Icon(
              _torchState == TorchState.off ? Icons.flash_off : Icons.flash_on,
              color: Colors.white,
            ),
            onPressed: () async {
              await _controller?.toggleTorch();
            },
            tooltip: '闪光灯',
          ),
        ],
      ),
      body: Stack(
        children: [
          // 扫描器
          MobileScanner(
            onDetect: (BarcodeCapture capture) {
              if (_isProcessing) return;

              final barcodes = capture.barcodes;
              for (final barcode in barcodes) {
                _handleScan(barcode.displayValue ?? barcode.rawValue);
              }
            },
            errorBuilder: (context, exception, child) {
              return _buildCameraError(context, exception, child);
            },
            controller: _controller ??= MobileScannerController(
              detectionSpeed: DetectionSpeed.normal,
              torchEnabled: false,
              facing: CameraFacing.back,
            ),
          ),

          // 扫描框覆盖层
          Positioned.fill(
            child: CustomPaint(
              painter: ScannerOverlayPainter(),
            ),
          ),

          // 提示信息
          Positioned(
            bottom: 100,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      '将二维码放入框内，即可自动扫描',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.8),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      '发票二维码格式：01,发票代码，发票号码，金额，税额，日期，校验码',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 处理中遮罩
          if (_isProcessing)
            Positioned.fill(
              child: Container(
                color: Colors.black54,
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: Colors.white),
                      SizedBox(height: 16),
                      Text(
                        '正在解析发票信息...',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 相机不可用时的兜底（Web 权限拒绝、无摄像头设备等）
  Widget _buildCameraError(
      BuildContext context, MobileScannerException exception, Widget? child) {
    return Container(
      color: Colors.black,
      padding: const EdgeInsets.all(32),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off, color: Colors.white54, size: 48),
            const SizedBox(height: 16),
            const Text(
              '无法打开相机',
              style: TextStyle(color: Colors.white, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              '请检查相机权限设置，或改用"粘贴电子发票内容"入口。',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 13,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('返回'),
            ),
          ],
        ),
      ),
    );
  }

  void _handleScan(String? code) async {
    if (code == null || _isProcessing) return;

    setState(() {
      _isProcessing = true;
    });

    // 解析发票二维码
    final parser = InvoiceParser();
    final invoiceData = parser.parse(code);

    if (!mounted) return;

    if (invoiceData != null) {
      // 成功解析，返回结果
      Navigator.pop(context, invoiceData);
    } else {
      // 解析失败
      setState(() {
        _isProcessing = false;
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('无法识别的发票格式，请确保是增值税发票二维码'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}

/// 扫描框覆盖层绘制器
class ScannerOverlayPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: 0.5)
      ..style = PaintingStyle.fill;

    // 绘制半透明遮罩
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), paint);

    // 计算扫描框位置（居中，250x250）
    final frameSize = 250.0;
    final frameLeft = (size.width - frameSize) / 2;
    final frameTop = (size.height - frameSize) / 2;

    // 使用混合模式挖空中间区域
    final frameRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(frameLeft, frameTop, frameSize, frameSize),
      const Radius.circular(12),
    );

    // 创建挖空的 path
    final backgroundPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRRect(frameRect);

    backgroundPath.fillType = PathFillType.evenOdd;

    canvas.drawPath(backgroundPath, paint);

    // 绘制扫描框边框
    final borderPaint = Paint()
      ..color = Colors.green
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0;

    canvas.drawRRect(frameRect, borderPaint);

    // 绘制四个角的装饰线
    final cornerPaint = Paint()
      ..color = Colors.green
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.0;

    const cornerLength = 20.0;

    // 左上角
    canvas.drawLine(
      Offset(frameLeft, frameTop + cornerLength),
      Offset(frameLeft, frameTop),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(frameLeft, frameTop),
      Offset(frameLeft + cornerLength, frameTop),
      cornerPaint,
    );

    // 右上角
    canvas.drawLine(
      Offset(frameLeft + frameSize - cornerLength, frameTop),
      Offset(frameLeft + frameSize, frameTop),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(frameLeft + frameSize, frameTop),
      Offset(frameLeft + frameSize, frameTop + cornerLength),
      cornerPaint,
    );

    // 左下角
    canvas.drawLine(
      Offset(frameLeft, frameTop + frameSize - cornerLength),
      Offset(frameLeft, frameTop + frameSize),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(frameLeft, frameTop + frameSize),
      Offset(frameLeft + cornerLength, frameTop + frameSize),
      cornerPaint,
    );

    // 右下角
    canvas.drawLine(
      Offset(frameLeft + frameSize - cornerLength, frameTop + frameSize),
      Offset(frameLeft + frameSize, frameTop + frameSize),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(frameLeft + frameSize, frameTop + frameSize - cornerLength),
      Offset(frameLeft + frameSize, frameTop + frameSize),
      cornerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
