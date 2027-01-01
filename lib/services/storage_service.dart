import 'dart:convert';
import 'dart:io';

import '../models/app_config.dart';
import '../models/device.dart';
import '../models/history_event.dart';

class StorageService {
  StorageService();

  static const int maxHistoryItems = 300;

  Directory get configDirectory {
    final xdgConfig = Platform.environment['XDG_CONFIG_HOME'];
    final home = Platform.environment['HOME'] ?? '/tmp';
    final base = (xdgConfig != null && xdgConfig.trim().isNotEmpty)
        ? xdgConfig.trim()
        : '$home/.config';
    return Directory('$base/net_radar');
  }

  File get _configFile => File('${configDirectory.path}/config.json');
  File get _devicesFile => File('${configDirectory.path}/devices.json');
  File get _historyFile => File('${configDirectory.path}/history.json');

  Future<void> _ensureDir() async {
    if (!await configDirectory.exists()) {
      await configDirectory.create(recursive: true);
    }
  }

  Future<AppConfig> loadConfig() async {
    try {
      if (!await _configFile.exists()) return const AppConfig();
      final content = await _configFile.readAsString();
      final decoded = jsonDecode(content);
      if (decoded is Map<String, dynamic>) {
        return AppConfig.fromJson(decoded);
      }
    } catch (_) {}
    return const AppConfig();
  }

  Future<void> saveConfig(AppConfig config) async {
    await _ensureDir();
    const encoder = JsonEncoder.withIndent('  ');
    await _configFile.writeAsString(encoder.convert(config.toJson()));
  }

  Future<List<NetworkDevice>> loadDevices() async {
    try {
      if (!await _devicesFile.exists()) return [];
      final content = await _devicesFile.readAsString();
      final decoded = jsonDecode(content);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(NetworkDevice.fromJson)
            .where((d) => d.mac.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> saveDevices(List<NetworkDevice> devices) async {
    await _ensureDir();
    const encoder = JsonEncoder.withIndent('  ');
    final data = devices.map((d) => d.toJson(includeTransient: true)).toList();
    await _devicesFile.writeAsString(encoder.convert(data));
  }

  Future<List<HistoryEvent>> loadHistory() async {
    try {
      if (!await _historyFile.exists()) return [];
      final content = await _historyFile.readAsString();
      final decoded = jsonDecode(content);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(HistoryEvent.fromJson)
            .toList();
      }
    } catch (_) {}
    return [];
  }

  Future<void> saveHistory(List<HistoryEvent> events) async {
    await _ensureDir();
    const encoder = JsonEncoder.withIndent('  ');
    final trimmed = events.take(maxHistoryItems).toList();
    await _historyFile.writeAsString(
      encoder.convert(trimmed.map((e) => e.toJson()).toList()),
    );
  }
}
