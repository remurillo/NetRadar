import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/app_config.dart';
import '../models/device.dart';
import '../models/history_event.dart';
import '../services/autostart_service.dart';
import '../services/import_export_service.dart';
import '../services/network_scanner.dart';
import '../services/notification_service.dart';
import '../services/oui_lookup.dart';
import '../services/ssh_monitor_service.dart';
import '../services/storage_service.dart';
import '../services/tray_service.dart';

class MacRotationSuggestion {
  const MacRotationSuggestion({
    required this.candidate,
    required this.confidencePercent,
    required this.reasons,
  });

  final NetworkDevice candidate;
  final int confidencePercent;
  final List<String> reasons;
}

class RadarController extends ChangeNotifier {
  RadarController({
    StorageService? storage,
    NetworkScannerService? scanner,
    NotificationService? notifications,
    ImportExportService? importExport,
    AutostartService? autostart,
    SshMonitorService? sshMonitor,
    TrayService? tray,
  })  : storage = storage ?? StorageService(),
        scanner = scanner ?? NetworkScannerService(),
        notifications = notifications ?? NotificationService(),
        importExport = importExport ?? ImportExportService(),
        autostart = autostart ?? AutostartService(),
        sshMonitor = sshMonitor ?? SshMonitorService(),
        tray = tray ?? TrayService();

  final StorageService storage;
  final NetworkScannerService scanner;
  final NotificationService notifications;
  final ImportExportService importExport;
  final AutostartService autostart;
  final SshMonitorService sshMonitor;
  final TrayService tray;

  bool _hasNotifiedHiddenToTray = false;

  static const Duration updatesAlertCooldown = Duration(hours: 24);

  AppConfig _config = const AppConfig();
  int _configVersion = 0;
  bool _autostartEnabled = false;
  final Map<String, NetworkDevice> _devicesByMac = {};
  final List<HistoryEvent> _history = [];
  final Map<String, DateTime> _recentlyConnectedUntil = {};
  Timer? _recentCleanupTimer;

  static const Duration recentHighlightDuration = Duration(seconds: 12);

  NetworkInterfaceInfo? _interfaceInfo;
  String? _selectedMac;
  bool _isScanning = false;
  double _scanProgress = 0;
  String _scanStatus = 'Listo para escanear';
  DateTime? _lastScanAt;
  Duration? _lastScanDuration;
  String? _lastWarning;
  bool _hasCompletedFirstScan = false;

  Timer? _countdownTimer;
  DateTime? _nextScanAt;

  AppConfig get config => _config;
  int get configVersion => _configVersion;
  bool get autostartEnabled => _autostartEnabled;
  NetworkInterfaceInfo? get interfaceInfo => _interfaceInfo;
  bool get isScanning => _isScanning;
  double get scanProgress => _scanProgress;
  String get scanStatus => _scanStatus;
  DateTime? get lastScanAt => _lastScanAt;
  Duration? get lastScanDuration => _lastScanDuration;
  String? get lastWarning => _lastWarning;
  DateTime? get nextScanAt => _nextScanAt;
  String? get selectedMac => _selectedMac;

  List<NetworkDevice> get devices {
    final list = _devicesByMac.values.toList();
    list.sort((a, b) {
      if (a.isGateway != b.isGateway) return a.isGateway ? -1 : 1;
      if (!a.isAuthorized && a.isOnline && (b.isAuthorized || !b.isOnline)) {
        return -1;
      }
      if (!b.isAuthorized && b.isOnline && (a.isAuthorized || !a.isOnline)) {
        return 1;
      }
      if (a.isOnline != b.isOnline) return a.isOnline ? -1 : 1;
      return _compareIps(a.ip, b.ip);
    });
    return list;
  }

  List<NetworkDevice> get onlineDevices =>
      devices.where((d) => d.isOnline).toList();

  List<NetworkDevice> get authorizedDevices =>
      devices.where((d) => d.isAuthorized).toList();

  List<NetworkDevice> get unknownOnlineDevices =>
      devices.where((d) => d.isOnline && !d.isAuthorized).toList();

  List<NetworkDevice> get unknownAllDevices =>
      devices.where((d) => !d.isAuthorized).toList();

  NetworkDevice? get selectedDevice =>
      _selectedMac != null ? _devicesByMac[_selectedMac] : null;

  List<HistoryEvent> get history => List.unmodifiable(_history);

  Set<String> get recentlyConnectedMacs {
    final now = DateTime.now();
    return _recentlyConnectedUntil.entries
        .where((e) => e.value.isAfter(now))
        .map((e) => e.key)
        .toSet();
  }

  List<NetworkDevice> get recentlyConnectedDevices {
    final macs = recentlyConnectedMacs;
    return macs
        .map((m) => _devicesByMac[m])
        .whereType<NetworkDevice>()
        .toList();
  }

  void _markRecentlyConnected(String mac) {
    final normalized = NetworkDevice.normalizeMac(mac);
    _recentlyConnectedUntil[normalized] =
        DateTime.now().add(recentHighlightDuration);
    _scheduleRecentCleanup();
  }

  void _scheduleRecentCleanup() {
    _recentCleanupTimer?.cancel();
    if (_recentlyConnectedUntil.isEmpty) return;
    final now = DateTime.now();
    DateTime? earliest;
    for (final until in _recentlyConnectedUntil.values) {
      if (earliest == null || until.isBefore(earliest)) {
        earliest = until;
      }
    }
    if (earliest == null) return;
    final wait = earliest.difference(now);
    _recentCleanupTimer = Timer(
      wait.isNegative ? const Duration(milliseconds: 50) : wait + const Duration(milliseconds: 80),
      () {
        final checkNow = DateTime.now();
        _recentlyConnectedUntil.removeWhere((_, until) => !until.isAfter(checkNow));
        notifyListeners();
        _scheduleRecentCleanup();
      },
    );
  }

  Duration? get timeUntilNextScan {
    if (!_config.autoScanEnabled || _nextScanAt == null) return null;
    final diff = _nextScanAt!.difference(DateTime.now());
    return diff.isNegative ? Duration.zero : diff;
  }

  Future<void> initialize({bool startInitialScan = true}) async {
    _config = await storage.loadConfig();
    _autostartEnabled = await autostart.isEnabled();
    _configVersion++;
    _devicesByMac.clear();
    final loadedDevices = await storage.loadDevices();
    for (final d in loadedDevices) {
      _devicesByMac[d.mac] = d.copyWith(isOnline: false, clearLatency: true);
    }
    _history
      ..clear()
      ..addAll(await storage.loadHistory());
    _interfaceInfo = await scanner.detectNetworkInterface(
      customSubnet: _config.customSubnet,
    );
    _scheduleAutoScan();
    notifyListeners();

    if (startInitialScan) {
      startMonitoring();
    }
  }

  void startMonitoring() {
    tray.registerHandlers(
      onScanNow: () => unawaited(runScan(reason: 'Escaneo desde bandeja')),
      onHiddenToTray: _onHiddenToTray,
    );
    unawaited(tray.setCloseToTray(_config.closeToTray));
    _syncTrayStatusLabel();
    unawaited(runScan(reason: 'Escaneo inicial'));
  }

  void _onHiddenToTray() {
    if (_hasNotifiedHiddenToTray || !_config.desktopNotificationsEnabled) {
      return;
    }
    _hasNotifiedHiddenToTray = true;
    unawaited(
      notifications.sendDesktopNotification(
        title: 'NetRadar sigue vigilando en segundo plano',
        body:
            'Usa el icono en la barra superior de Ubuntu para abrir la ventana o salir.',
        critical: false,
      ),
    );
  }

  void _syncTrayStatusLabel() {
    final online = onlineDevices.length;
    final intruders = unknownOnlineDevices.length;
    final label = intruders > 0
        ? '⚠️ $online online • $intruders intruso(s)'
        : '✓ $online online • 0 intrusos';
    unawaited(tray.updateTrayStatus(label));
  }

  Future<void> quitApplication() async {
    await tray.quitApp();
  }

  void selectDevice(String? mac) {
    _selectedMac = mac;
    notifyListeners();
  }

  void _scheduleAutoScan() {
    _countdownTimer?.cancel();
    if (!_config.autoScanEnabled) {
      _nextScanAt = null;
      return;
    }
    _nextScanAt = DateTime.now().add(
      Duration(minutes: _config.scanIntervalMinutes),
    );
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isScanning || !_config.autoScanEnabled) return;
      if (_nextScanAt != null && DateTime.now().isAfter(_nextScanAt!)) {
        unawaited(runScan(reason: 'Escaneo automático'));
      } else {
        notifyListeners();
      }
    });
  }

  Future<void> runScan({String reason = 'Escaneo manual'}) async {
    if (_isScanning) return;

    _isScanning = true;
    _scanProgress = 0.02;
    _scanStatus = 'Iniciando $reason...';
    _lastWarning = null;
    notifyListeners();

    try {
      final result = await scanner.scanNetwork(
        preferredEngine: _config.scanEngine,
        customSubnet: _config.customSubnet,
        onProgress: (progress, status) {
          _scanProgress = progress;
          _scanStatus = status;
          notifyListeners();
        },
      );

      _interfaceInfo = result.interfaceInfo;
      _lastScanDuration = result.duration;
      _lastWarning = result.warning;
      final now = DateTime.now();
      _lastScanAt = now;

      final seenMacs = <String>{};
      final newIntrudersToAlert = <NetworkDevice>[];
      final criticalOfflineToAlert = <NetworkDevice>[];
      final statusChangeAlerts = <({NetworkDevice device, bool connected})>[];

      for (final host in result.hosts) {
        final mac = NetworkDevice.normalizeMac(host.mac);
        seenMacs.add(mac);
        final existing = _devicesByMac[mac];

        if (existing == null) {
          final isAutoGateway = host.isGateway;
          final newDevice = NetworkDevice(
            mac: mac,
            name: host.isLocalHost
                ? 'Este equipo (${host.hostname ?? "Ubuntu"})'
                : (host.isGateway
                    ? 'Router (_gateway)'
                    : (host.hostname ?? '')),
            ip: host.ip,
            vendor: (host.vendor != null && host.vendor!.isNotEmpty)
                ? host.vendor!
                : OuiLookup.lookup(mac),
            category: host.isGateway
                ? DeviceCategory.router
                : (host.isLocalHost
                    ? DeviceCategory.computer
                    : DeviceCategory.unknown),
            isAuthorized: host.isLocalHost || isAutoGateway,
            isOnline: true,
            isGateway: host.isGateway,
            isLocalHost: host.isLocalHost,
            latencyMs: host.latencyMs,
            firstSeen: now,
            lastSeen: now,
            missedScans: 0,
          );
          _devicesByMac[mac] = newDevice;

          if (_hasCompletedFirstScan) {
            _markRecentlyConnected(newDevice.mac);
          }

          if (!newDevice.isAuthorized) {
            _addHistoryEvent(
              type: EventType.intruderDetected,
              title: 'Nuevo dispositivo NO autorizado',
              details:
                  'IP ${newDevice.ip} • MAC ${newDevice.mac} (${newDevice.vendor})',
              mac: newDevice.mac,
              ip: newDevice.ip,
            );
            newIntrudersToAlert.add(newDevice);
          } else {
            _addHistoryEvent(
              type: EventType.deviceOnline,
              title: '${newDevice.displayName} detectado',
              details: 'IP ${newDevice.ip} • MAC ${newDevice.mac}',
              mac: newDevice.mac,
              ip: newDevice.ip,
            );
          }
        } else {
          final wasOffline = !existing.isOnline;
          final oldIp = existing.ip;
          final ipChanged =
              oldIp.isNotEmpty && host.ip.isNotEmpty && oldIp != host.ip;
          final vendor = (existing.vendor == 'Desconocido' ||
                  existing.vendor == 'Unknown' ||
                  existing.vendor.isEmpty)
              ? ((host.vendor != null && host.vendor!.isNotEmpty)
                  ? host.vendor!
                  : OuiLookup.lookup(mac))
              : existing.vendor;

          final updated = existing.copyWith(
            ip: host.ip,
            vendor: vendor,
            isOnline: true,
            isGateway: host.isGateway || existing.isGateway,
            isLocalHost: host.isLocalHost || existing.isLocalHost,
            latencyMs: host.latencyMs,
            firstSeen: existing.firstSeen ?? now,
            lastSeen: now,
            missedScans: 0,
          );
          _devicesByMac[mac] = updated;

          if (_hasCompletedFirstScan && wasOffline) {
            _markRecentlyConnected(updated.mac);
            _addHistoryEvent(
              type: updated.isAuthorized
                  ? EventType.deviceOnline
                  : EventType.intruderDetected,
              title: updated.isAuthorized
                  ? '${updated.displayName} se conectó'
                  : 'Intruso reconectado: ${updated.displayName}',
              details: 'IP ${updated.ip} • MAC ${updated.mac}',
              mac: updated.mac,
              ip: updated.ip,
            );
            if (updated.notifyOnConnect && !updated.muteAlerts) {
              statusChangeAlerts.add((device: updated, connected: true));
            }
          }

          if (_hasCompletedFirstScan && ipChanged && _config.alertOnIpChange) {
            _addHistoryEvent(
              type: EventType.ipChanged,
              title: 'Cambio de IP en ${updated.displayName}',
              details: '$oldIp → ${updated.ip} (${updated.mac})',
              mac: updated.mac,
              ip: updated.ip,
            );
          }

          if (!updated.isAuthorized && !updated.muteAlerts) {
            final cooldown = Duration(minutes: _config.alertCooldownMinutes);
            final canAlert = updated.lastAlertedAt == null ||
                now.difference(updated.lastAlertedAt!) >= cooldown;
            if (canAlert) {
              newIntrudersToAlert.add(updated);
            }
          }
        }
      }

      // Mark devices not seen in this scan as offline
      for (final mac in _devicesByMac.keys.toList()) {
        if (seenMacs.contains(mac)) continue;
        final existing = _devicesByMac[mac]!;
        final nextMissed = existing.missedScans + 1;
        final wasOnline = existing.isOnline;

        final updated = existing.copyWith(
          isOnline: false,
          clearLatency: true,
          missedScans: nextMissed,
        );
        _devicesByMac[mac] = updated;

        if (_hasCompletedFirstScan && wasOnline) {
          _addHistoryEvent(
            type: EventType.deviceOffline,
            title: '${updated.displayName} se desconectó',
            details: 'Última IP ${updated.ip} • MAC ${updated.mac}',
            mac: updated.mac,
            ip: updated.ip,
          );
          if (updated.notifyOnDisconnect && !updated.muteAlerts) {
            statusChangeAlerts.add((device: updated, connected: false));
          }
        }

        if (_hasCompletedFirstScan &&
            _config.alertOnCriticalOffline &&
            updated.isCritical &&
            !updated.muteAlerts &&
            nextMissed == 2) {
          _addHistoryEvent(
            type: EventType.criticalOffline,
            title: 'Dispositivo crítico sin respuesta',
            details: '${updated.displayName} (${updated.ip})',
            mac: updated.mac,
            ip: updated.ip,
          );
          criticalOfflineToAlert.add(updated);
        }
      }

      _hasCompletedFirstScan = true;

      // Dispatch alerts for unknown devices respecting cooldown
      final currentOnline = onlineDevices;
      for (final intruder in newIntrudersToAlert) {
        final suggestions = suggestRotationMatches(intruder);
        final topHint = (suggestions.isNotEmpty &&
                suggestions.first.confidencePercent >= 55)
            ? '${suggestions.first.candidate.displayName} (${suggestions.first.confidencePercent}% — ${suggestions.first.reasons.join(", ")})'
            : null;
        final deliveryResults = await notifications.notifyIntruder(
          config: _config,
          intruder: intruder,
          onlineDevices: currentOnline,
          subnet: result.interfaceInfo.subnetCidr,
          possibleMatchHint: topHint,
        );
        _devicesByMac[intruder.mac] =
            _devicesByMac[intruder.mac]!.copyWith(lastAlertedAt: now);

        for (final r in deliveryResults) {
          _addHistoryEvent(
            type: r.success ? EventType.alertSent : EventType.alertError,
            title: '${r.channel}: ${r.success ? "Alerta enviada" : "Error"}',
            details: '${r.message} (${intruder.mac})',
            mac: intruder.mac,
            ip: intruder.ip,
          );
        }
      }

      for (final crit in criticalOfflineToAlert) {
        final deliveryResults = await notifications.notifyCriticalOffline(
          config: _config,
          device: crit,
        );
        for (final r in deliveryResults) {
          _addHistoryEvent(
            type: r.success ? EventType.alertSent : EventType.alertError,
            title: '${r.channel}: crítico offline',
            details: '${r.message} (${crit.displayName})',
            mac: crit.mac,
            ip: crit.ip,
          );
        }
      }

      for (final change in statusChangeAlerts) {
        final deliveryResults = await notifications.notifyDeviceStatusChange(
          config: _config,
          device: change.device,
          connected: change.connected,
        );
        final verb = change.connected ? 'conectado' : 'desconectado';
        for (final r in deliveryResults) {
          _addHistoryEvent(
            type: r.success ? EventType.alertSent : EventType.alertError,
            title: '${r.channel}: ${change.device.displayName} $verb',
            details: r.message,
            mac: change.device.mac,
            ip: change.device.ip,
          );
        }
      }

      _scanStatus =
          '${result.hosts.length} activos (${unknownOnlineDevices.length} desconocidos) • ${result.duration.inSeconds}s';
      await _persistAll();
      _syncTrayStatusLabel();

      // Trigger background SSH update checks for online SSH-monitored devices (throttled to every 30 min)
      unawaited(_checkDueSshUpdates());
    } catch (e) {
      _scanStatus = 'Error en escaneo: $e';
      _addHistoryEvent(
        type: EventType.system,
        title: 'Error durante escaneo',
        details: e.toString(),
      );
    } finally {
      _isScanning = false;
      _scanProgress = 0;
      if (_config.autoScanEnabled) {
        _nextScanAt = DateTime.now().add(
          Duration(minutes: _config.scanIntervalMinutes),
        );
      }
      notifyListeners();
    }
  }

  Future<void> updateConfig(AppConfig newConfig) async {
    final intervalChanged =
        newConfig.scanIntervalMinutes != _config.scanIntervalMinutes ||
            newConfig.autoScanEnabled != _config.autoScanEnabled;
    final subnetChanged = newConfig.customSubnet != _config.customSubnet;

    _config = newConfig;
    _configVersion++;
    await storage.saveConfig(_config);
    await tray.setCloseToTray(_config.closeToTray);

    if (subnetChanged) {
      _interfaceInfo = await scanner.detectNetworkInterface(
        customSubnet: _config.customSubnet,
      );
    }
    if (intervalChanged) {
      _scheduleAutoScan();
    }
    notifyListeners();
  }

  Future<void> setAutostartEnabled(
    bool enabled, {
    bool startMinimized = true,
  }) async {
    await autostart.setEnabled(enabled, startMinimized: startMinimized);
    _autostartEnabled = await autostart.isEnabled();
    _configVersion++;
    notifyListeners();
  }

  Future<void> toggleAutoScan() async {
    await updateConfig(
      _config.copyWith(autoScanEnabled: !_config.autoScanEnabled),
    );
  }

  Future<void> upsertDevice(NetworkDevice device) async {
    final normalizedMac = NetworkDevice.normalizeMac(device.mac);
    final existing = _devicesByMac[normalizedMac];
    final merged = existing == null
        ? device.copyWith(
            mac: normalizedMac,
            vendor: (device.vendor.isEmpty || device.vendor == 'Desconocido')
                ? OuiLookup.lookup(normalizedMac)
                : device.vendor,
          )
        : existing.copyWith(
            name: device.name,
            ip: device.ip.isNotEmpty ? device.ip : existing.ip,
            vendor: device.vendor.isNotEmpty ? device.vendor : existing.vendor,
            category: device.category,
            isAuthorized: device.isAuthorized,
            isCritical: device.isCritical,
            muteAlerts: device.muteAlerts,
            notifyOnConnect: device.notifyOnConnect,
            notifyOnDisconnect: device.notifyOnDisconnect,
            notifyViaTelegram: device.notifyViaTelegram,
            notifyViaEmail: device.notifyViaEmail,
            notifyViaDesktop: device.notifyViaDesktop,
            sshMonitorEnabled: device.sshMonitorEnabled,
            sshTarget: device.sshTarget,
            sshPort: device.sshPort,
            notifyOnUpdates: device.notifyOnUpdates,
            updatesAlertThreshold: device.updatesAlertThreshold,
            updatesNotifyViaTelegram: device.updatesNotifyViaTelegram,
            updatesNotifyViaEmail: device.updatesNotifyViaEmail,
            updatesNotifyViaDesktop: device.updatesNotifyViaDesktop,
            clearPendingUpdates: !device.sshMonitorEnabled,
            clearLastUpdatesAlertedAt:
                !device.sshMonitorEnabled || !device.notifyOnUpdates,
            clearSshError: true,
            notes: device.notes,
          );

    _devicesByMac[normalizedMac] = merged;
    await storage.saveDevices(_devicesByMac.values.toList());
    notifyListeners();

    if (merged.sshMonitorEnabled &&
        merged.isOnline &&
        merged.sshTarget.trim().isNotEmpty) {
      unawaited(checkSshUpdatesForDevice(merged));
    }
  }

  Future<void> authorizeDevice(
    String mac, {
    String? name,
    DeviceCategory? category,
  }) async {
    final normalized = NetworkDevice.normalizeMac(mac);
    final existing = _devicesByMac[normalized];
    if (existing == null) return;

    _devicesByMac[normalized] = existing.copyWith(
      isAuthorized: true,
      name: (name != null && name.trim().isNotEmpty) ? name.trim() : existing.name,
      category: category ?? existing.category,
    );
    _addHistoryEvent(
      type: EventType.system,
      title: 'Dispositivo autorizado',
      details:
          '${_devicesByMac[normalized]!.displayName} (${existing.mac})',
      mac: existing.mac,
      ip: existing.ip,
    );
    await _persistAll();
    notifyListeners();
  }

  Future<void> revokeAuthorization(String mac) async {
    final normalized = NetworkDevice.normalizeMac(mac);
    final existing = _devicesByMac[normalized];
    if (existing == null) return;

    _devicesByMac[normalized] = existing.copyWith(isAuthorized: false);
    await storage.saveDevices(_devicesByMac.values.toList());
    notifyListeners();
  }

  Future<void> deleteDevice(String mac) async {
    final normalized = NetworkDevice.normalizeMac(mac);
    _devicesByMac.remove(normalized);
    if (_selectedMac == normalized) {
      _selectedMac = null;
    }
    await storage.saveDevices(_devicesByMac.values.toList());
    notifyListeners();
  }

  /// Correlates an unknown device against offline authorized devices using
  /// disconnect/connect time proximity, private/randomized MAC flags,
  /// portable categories, and IP reuse.
  List<MacRotationSuggestion> suggestRotationMatches(NetworkDevice unknown) {
    if (unknown.isAuthorized) return const [];
    return computeRotationSuggestions(
      unknown: unknown,
      allDevices: _devicesByMac.values,
      history: _history,
      referenceTime: unknown.firstSeen ?? DateTime.now(),
    );
  }

  static List<MacRotationSuggestion> computeRotationSuggestions({
    required NetworkDevice unknown,
    required Iterable<NetworkDevice> allDevices,
    required List<HistoryEvent> history,
    required DateTime referenceTime,
  }) {
    final offlineAtByMac = <String, DateTime>{};
    for (final ev in history) {
      if (ev.type == EventType.deviceOffline &&
          ev.mac != null &&
          !offlineAtByMac.containsKey(ev.mac)) {
        offlineAtByMac[ev.mac!] = ev.timestamp;
      }
    }

    final suggestions = <MacRotationSuggestion>[];

    for (final candidate in allDevices) {
      if (!candidate.isAuthorized ||
          candidate.isOnline ||
          candidate.mac == unknown.mac ||
          candidate.isGateway) {
        continue;
      }

      int score = 0;
      final reasons = <String>[];

      // 1. Temporal proximity between candidate going offline and unknown appearing
      final offlineTime = offlineAtByMac[candidate.mac] ?? candidate.lastSeen;
      if (offlineTime != null) {
        final diffMin = referenceTime.difference(offlineTime).inMinutes.abs();
        if (diffMin <= 10) {
          score += 48;
          reasons.add(
            diffMin <= 1
                ? 'Se desconectó justo en el mismo momento'
                : 'Se desconectó hace ~$diffMin min (mismo tramo)',
          );
        } else if (diffMin <= 30) {
          score += 32;
          reasons.add('Se desconectó hace ~$diffMin min');
        } else if (diffMin <= 120) {
          score += 16;
          reasons.add('Visto activo hace < 2 h');
        }
      }

      // 2. Same IP address reused by DHCP
      if (unknown.ip.isNotEmpty &&
          candidate.ip.isNotEmpty &&
          unknown.ip == candidate.ip) {
        score += 42;
        reasons.add('Misma IP local (${unknown.ip})');
      }

      // 3. Both use randomized / private Wi-Fi MAC addresses
      if (unknown.isRandomizedMac && candidate.isRandomizedMac) {
        score += 26;
        reasons.add('Ambos usan MAC privada/aleatoria');
      } else if (unknown.isRandomizedMac) {
        // Still possible if the user enabled Private MAC on a previously fixed-MAC phone
        score += 8;
      }

      // 4. Portable device categories most likely to rotate MAC addresses
      if (candidate.category == DeviceCategory.phone ||
          candidate.category == DeviceCategory.tablet) {
        score += 16;
        reasons.add('Dispositivo móvil (${candidate.category.label})');
      } else if (candidate.category == DeviceCategory.computer) {
        score += 8;
        reasons.add('Portátil / PC');
      }

      // 5. Same non-generic vendor
      if (!unknown.isRandomizedMac &&
          unknown.vendor.isNotEmpty &&
          unknown.vendor != 'Desconocido' &&
          unknown.vendor == candidate.vendor) {
        score += 20;
        reasons.add('Mismo fabricante (${candidate.vendor})');
      }

      // Require meaningful evidence (temporal, IP, or private-MAC + mobile)
      final threshold = unknown.isRandomizedMac ? 34 : 42;
      if (score >= threshold && reasons.isNotEmpty) {
        suggestions.add(
          MacRotationSuggestion(
            candidate: candidate,
            confidencePercent: score.clamp(35, 98),
            reasons: reasons,
          ),
        );
      }
    }

    suggestions.sort(
      (a, b) => b.confidencePercent.compareTo(a.confidencePercent),
    );
    return suggestions.take(3).toList();
  }

  /// Replaces an offline authorized device's MAC with the newly detected MAC,
  /// preserving its name, category, notes, critical flag, and status alert settings.
  Future<void> mergeUnknownIntoAuthorized({
    required String unknownMac,
    required String targetAuthorizedMac,
  }) async {
    final newMac = NetworkDevice.normalizeMac(unknownMac);
    final oldMac = NetworkDevice.normalizeMac(targetAuthorizedMac);
    final unknown = _devicesByMac[newMac];
    final target = _devicesByMac[oldMac];
    if (unknown == null || target == null) return;

    final updated = target.copyWith(
      mac: newMac,
      ip: unknown.ip.isNotEmpty ? unknown.ip : target.ip,
      vendor: (unknown.vendor.isNotEmpty &&
              unknown.vendor != 'Desconocido' &&
              unknown.vendor != 'MAC Privada / Aleatoria')
          ? unknown.vendor
          : target.vendor,
      isAuthorized: true,
      isOnline: unknown.isOnline,
      latencyMs: unknown.latencyMs,
      lastSeen: unknown.lastSeen ?? DateTime.now(),
      missedScans: 0,
    );

    _devicesByMac.remove(oldMac);
    _devicesByMac[newMac] = updated;
    if (_selectedMac == oldMac || _selectedMac == newMac) {
      _selectedMac = newMac;
    }

    _addHistoryEvent(
      type: EventType.system,
      title: 'MAC actualizada por rotación',
      details: '${updated.displayName}: $oldMac → $newMac (${updated.ip})',
      mac: newMac,
      ip: updated.ip,
    );
    await _persistAll();
    notifyListeners();
  }

  Future<int> applyImportedDevices(
    List<NetworkDevice> imported, {
    bool replaceExistingAuthorized = false,
  }) async {
    if (replaceExistingAuthorized) {
      _devicesByMac.removeWhere((_, d) => d.isAuthorized && !d.isOnline);
      for (final mac in _devicesByMac.keys.toList()) {
        final d = _devicesByMac[mac]!;
        if (d.isAuthorized && d.isOnline) {
          _devicesByMac[mac] = d.copyWith(isAuthorized: false);
        }
      }
    }

    int count = 0;
    for (final item in imported) {
      final mac = NetworkDevice.normalizeMac(item.mac);
      if (!NetworkDevice.isValidMac(mac)) continue;
      final existing = _devicesByMac[mac];
      if (existing != null) {
        _devicesByMac[mac] = existing.copyWith(
          name: item.name.isNotEmpty ? item.name : existing.name,
          ip: existing.isOnline
              ? existing.ip
              : (item.ip.isNotEmpty ? item.ip : existing.ip),
          vendor: (item.vendor.isNotEmpty && item.vendor != 'Desconocido')
              ? item.vendor
              : existing.vendor,
          category: item.category != DeviceCategory.unknown
              ? item.category
              : existing.category,
          isAuthorized: item.isAuthorized,
          isCritical: item.isCritical || existing.isCritical,
          notes: item.notes.isNotEmpty ? item.notes : existing.notes,
        );
      } else {
        _devicesByMac[mac] = item.copyWith(
          mac: mac,
          vendor: item.vendor.isEmpty ? OuiLookup.lookup(mac) : item.vendor,
        );
      }
      count++;
    }

    _addHistoryEvent(
      type: EventType.system,
      title: 'Importación completada',
      details: 'Se importaron $count dispositivos autorizados.',
    );
    await _persistAll();
    notifyListeners();
    return count;
  }

  Future<double?> pingDevice(NetworkDevice device) async {
    if (device.ip.isEmpty) return null;
    final ms = await scanner.pingHost(device.ip, timeoutSeconds: 2);
    final existing = _devicesByMac[device.mac];
    if (existing != null) {
      final cameOnline = !existing.isOnline && ms != null;
      _devicesByMac[device.mac] = existing.copyWith(
        isOnline: ms != null ? true : existing.isOnline,
        latencyMs: ms,
        lastSeen: ms != null ? DateTime.now() : existing.lastSeen,
      );
      if (cameOnline) {
        _markRecentlyConnected(device.mac);
      }
      notifyListeners();
    }
    return ms;
  }

  Future<List<PortCheckResult>> scanDevicePorts(NetworkDevice device) async {
    if (device.ip.isEmpty) return [];
    return scanner.scanCommonPorts(device.ip);
  }

  Future<DeviceFingerprint> identifyDevice(NetworkDevice device) async {
    final fp = await scanner.identifyDevice(device);
    final existing = _devicesByMac[device.mac];
    if (existing != null && fp.latencyMs != null) {
      _devicesByMac[device.mac] = existing.copyWith(
        isOnline: true,
        latencyMs: fp.latencyMs,
        lastSeen: DateTime.now(),
      );
      notifyListeners();
    }
    return fp;
  }

  Future<void> _checkDueSshUpdates() async {
    final now = DateTime.now();
    final checkInterval = Duration(minutes: _config.sshUpdateCheckMinutes);
    final due = _devicesByMac.values.where((d) {
      if (!d.sshMonitorEnabled || !d.isOnline) return false;
      if (d.sshTarget.trim().isEmpty) return false;
      if (d.lastUpdateCheck == null) return true;
      return now.difference(d.lastUpdateCheck!) >= checkInterval;
    }).toList();

    for (final d in due) {
      await checkSshUpdatesForDevice(d);
    }
  }

  Future<SshUpdatesResult> checkSshUpdatesForDevice(NetworkDevice device) async {
    final res = await sshMonitor.checkPendingUpdates(device);
    final existing = _devicesByMac[device.mac];
    if (existing != null) {
      final now = DateTime.now();
      if (res.success) {
        final belowThreshold =
            res.totalUpdates < existing.updatesAlertThreshold;
        var updated = existing.copyWith(
          pendingUpdatesCount: res.totalUpdates,
          securityUpdatesCount: res.securityUpdates,
          rebootRequired: res.rebootRequired,
          unattendedUpgradesStatus: res.unattendedStatus,
          lastUpdateCheck: now,
          clearLastUpdatesAlertedAt: belowThreshold,
          clearSshError: true,
        );

        final shouldNotify = updated.notifyOnUpdates &&
            !updated.muteAlerts &&
            res.totalUpdates >= updated.updatesAlertThreshold &&
            (updated.lastUpdatesAlertedAt == null ||
                now.difference(updated.lastUpdatesAlertedAt!) >=
                    updatesAlertCooldown);

        if (shouldNotify) {
          final deliveryResults = await notifications.notifyPendingUpdates(
            config: _config,
            device: updated,
            totalUpdates: res.totalUpdates,
            securityUpdates: res.securityUpdates,
            rebootRequired: res.rebootRequired,
          );
          if (deliveryResults.isNotEmpty) {
            updated = updated.copyWith(lastUpdatesAlertedAt: now);
            for (final r in deliveryResults) {
              _addHistoryEvent(
                type: r.success ? EventType.alertSent : EventType.alertError,
                title:
                    '${r.channel}: ${updated.displayName} (${res.totalUpdates} updates)',
                details: r.message,
                mac: updated.mac,
                ip: updated.ip,
              );
            }
          }
        }

        _devicesByMac[device.mac] = updated;
      } else {
        _devicesByMac[device.mac] = existing.copyWith(
          lastUpdateCheck: now,
          sshLastError: res.errorMessage,
        );
      }
      await _persistAll();
      notifyListeners();
    }
    return res;
  }

  Future<SshPowerActionResult> rebootDeviceViaSsh(NetworkDevice device) async {
    final res = await sshMonitor.rebootHost(device);
    _addHistoryEvent(
      type: EventType.system,
      title: 'SSH Reinicio ${res.success ? "enviado" : "falló"}',
      details: '${device.displayName} (${device.sshTarget}): ${res.message}',
      mac: device.mac,
      ip: device.ip,
    );
    await storage.saveHistory(_history);
    notifyListeners();
    return res;
  }

  Future<SshPowerActionResult> shutdownDeviceViaSsh(NetworkDevice device) async {
    final res = await sshMonitor.shutdownHost(device);
    _addHistoryEvent(
      type: EventType.system,
      title: 'SSH Apagado ${res.success ? "enviado" : "falló"}',
      details: '${device.displayName} (${device.sshTarget}): ${res.message}',
      mac: device.mac,
      ip: device.ip,
    );
    await storage.saveHistory(_history);
    notifyListeners();
    return res;
  }

  Future<SshPowerActionResult> openSshTerminal(
    NetworkDevice device, {
    bool runUpgrade = false,
  }) async {
    final res = await sshMonitor.openInteractiveTerminal(
      device,
      runUpgrade: runUpgrade,
    );
    _addHistoryEvent(
      type: EventType.system,
      title: runUpgrade ? 'Terminal de actualización SSH' : 'Terminal SSH abierta',
      details: '${device.displayName} (${device.sshTarget})',
      mac: device.mac,
      ip: device.ip,
    );
    await storage.saveHistory(_history);
    notifyListeners();
    return res;
  }

  Future<SshPowerActionResult> openUnattendedUpgradesSetup(
    NetworkDevice device,
  ) async {
    final res = await sshMonitor.openUnattendedUpgradesSetupTerminal(device);
    _addHistoryEvent(
      type: EventType.system,
      title: 'Activar unattended-upgrades por SSH',
      details: '${device.displayName} (${device.sshTarget})',
      mac: device.mac,
      ip: device.ip,
    );
    await storage.saveHistory(_history);
    notifyListeners();
    return res;
  }

  Future<bool> wakeDevice(NetworkDevice device) async {
    final prefix = _interfaceInfo?.networkPrefix;
    final broadcast = prefix != null ? '$prefix.255' : '255.255.255.255';
    final ok = await scanner.sendWakeOnLan(device.mac, broadcastIp: broadcast);
    _addHistoryEvent(
      type: EventType.system,
      title: 'Wake-on-LAN ${ok ? "enviado" : "falló"}',
      details: '${device.displayName} (${device.mac}) vía $broadcast',
      mac: device.mac,
      ip: device.ip,
    );
    await storage.saveHistory(_history);
    notifyListeners();
    return ok;
  }

  Future<NotificationDeliveryResult> testTelegram(TelegramConfig cfg) {
    return notifications.sendTelegramMessage(
      config: cfg,
      htmlMessage:
          '<b>✅ NetRadar — Prueba de conexión</b>\n\nLas alertas por Telegram están funcionando correctamente en tu equipo Ubuntu.',
    );
  }

  Future<NotificationDeliveryResult> testSmtp(SmtpConfig cfg) {
    return notifications.sendSmtpEmail(
      config: cfg,
      subject: '[NetRadar] Prueba de correo SMTP',
      plainText:
          'Hola,\n\nEste es un correo de prueba enviado desde NetRadar. La configuración SMTP funciona correctamente.',
      htmlBody:
          '<div style="font-family:sans-serif;"><h2 style="color:#059669;">✅ NetRadar — Prueba SMTP</h2><p>Tu servidor SMTP está correctamente configurado para recibir alertas de red.</p></div>',
    );
  }

  Future<NotificationDeliveryResult> testDesktopNotification() {
    return notifications.sendDesktopNotification(
      title: 'NetRadar — Prueba de escritorio',
      body: 'Las notificaciones nativas de Ubuntu están activas.',
      critical: false,
    );
  }

  Future<void> clearHistory() async {
    _history.clear();
    await storage.saveHistory(_history);
    notifyListeners();
  }

  void _addHistoryEvent({
    required EventType type,
    required String title,
    required String details,
    String? mac,
    String? ip,
  }) {
    final now = DateTime.now();
    _history.insert(
      0,
      HistoryEvent(
        id: '${now.microsecondsSinceEpoch}_${type.id}',
        timestamp: now,
        type: type,
        title: title,
        details: details,
        mac: mac,
        ip: ip,
      ),
    );
    if (_history.length > StorageService.maxHistoryItems) {
      _history.removeRange(StorageService.maxHistoryItems, _history.length);
    }
  }

  Future<void> _persistAll() async {
    await storage.saveDevices(_devicesByMac.values.toList());
    await storage.saveHistory(_history);
  }

  static int _compareIps(String a, String b) {
    final pa = a.split('.').map(int.tryParse).toList();
    final pb = b.split('.').map(int.tryParse).toList();
    if (pa.length == 4 && pb.length == 4) {
      for (int i = 0; i < 4; i++) {
        final va = pa[i] ?? 999;
        final vb = pb[i] ?? 999;
        if (va != vb) return va.compareTo(vb);
      }
    }
    return a.compareTo(b);
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _recentCleanupTimer?.cancel();
    super.dispose();
  }
}
