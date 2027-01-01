import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class TrayService {
  TrayService();

  static const MethodChannel _channel = MethodChannel('com.netradar.tray');

  void registerHandlers({
    required VoidCallback onScanNow,
    required VoidCallback onHiddenToTray,
    VoidCallback? onWindowShown,
  }) {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'scanNow':
          onScanNow();
        case 'hiddenToTray':
          onHiddenToTray();
        case 'windowShown':
          WidgetsBinding.instance.scheduleForcedFrame();
          onWindowShown?.call();
      }
    });
  }

  Future<void> setCloseToTray(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setCloseToTray', enabled);
    } catch (_) {}
  }

  Future<void> updateTrayStatus(String text) async {
    try {
      await _channel.invokeMethod<void>('updateTrayStatus', text);
    } catch (_) {}
  }

  Future<void> quitApp() async {
    try {
      await _channel.invokeMethod<void>('quitApp');
    } catch (_) {}
  }
}
