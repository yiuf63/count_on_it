import 'dart:async';
import 'dart:io';

/// 网络状态检查器
class NetworkChecker {
  static final NetworkChecker _instance = NetworkChecker._internal();

  final StreamController<bool> _statusController =
      StreamController<bool>.broadcast();
  bool? _lastKnownStatus;

  factory NetworkChecker() => _instance;

  NetworkChecker._internal() {
    // 监听网络状态变化
    _InternetConnectionChecker().onStatusChange.listen((status) {
      final isOnline = status == InternetConnectionStatus.connected;
      if (_lastKnownStatus != isOnline) {
        _lastKnownStatus = isOnline;
        _statusController.add(isOnline);
      }
    });
  }

  /// 检查当前是否在线
  Future<bool> isOnline() async {
    try {
      final result = await _InternetConnectionChecker().hasConnection;
      _lastKnownStatus = result;
      return result;
    } catch (e) {
      return false;
    }
  }

  /// 监听网络状态变化的流
  Stream<bool> get onStatusChange => _statusController.stream;

  /// 获取最后一次已知状态
  bool? get lastKnownStatus => _lastKnownStatus;

  void dispose() {
    _statusController.close();
  }
}

/// 内部网络连接检查器
class _InternetConnectionChecker {
  static final _InternetConnectionChecker _instance =
      _InternetConnectionChecker._internal();

  factory _InternetConnectionChecker() => _instance;

  _InternetConnectionChecker._internal();

  /// 检查是否有网络连接
  Future<bool> get hasConnection async {
    try {
      final result = await InternetAddress.lookup('www.baidu.com');
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (e) {
      return false;
    }
  }

  /// 网络状态变化流
  Stream<InternetConnectionStatus> get onStatusChange async* {
    // 简单实现：每 30 秒检查一次
    while (true) {
      await Future.delayed(const Duration(seconds: 30));
      final isConnected = await hasConnection;
      yield isConnected
          ? InternetConnectionStatus.connected
          : InternetConnectionStatus.disconnected;
    }
  }
}

enum InternetConnectionStatus {
  connected,
  disconnected,
}
