import 'package:material_ui/material_ui.dart';

enum DeviceCategory {
  router('router', 'Router / Red', Icons.router_rounded),
  computer('computer', 'PC / Portátil', Icons.laptop_mac_rounded),
  phone('phone', 'Móvil', Icons.smartphone_rounded),
  tablet('tablet', 'Tablet', Icons.tablet_mac_rounded),
  tv('tv', 'TV / Streaming', Icons.tv_rounded),
  camera('camera', 'Cámara IP', Icons.videocam_rounded),
  bulb('bulb', 'Iluminación', Icons.lightbulb_rounded),
  speaker('speaker', 'Altavoz / Asistente', Icons.speaker_rounded),
  iot('iot', 'Domótica / IoT', Icons.sensors_rounded),
  server('server', 'Servidor / NAS', Icons.dns_rounded),
  printer('printer', 'Impresora', Icons.print_rounded),
  unknown('unknown', 'Sin categoría', Icons.device_unknown_rounded);

  const DeviceCategory(this.id, this.label, this.icon);

  final String id;
  final String label;
  final IconData icon;

  static DeviceCategory fromId(String? id) {
    if (id == null) return DeviceCategory.unknown;
    for (final cat in DeviceCategory.values) {
      if (cat.id == id.toLowerCase()) return cat;
    }
    return DeviceCategory.unknown;
  }
}

enum UnattendedUpgradesStatus {
  unknown('unknown', 'Sin comprobar'),
  enabled('enabled', 'Activo'),
  disabled('disabled', 'Instalado pero desactivado'),
  notInstalled('not_installed', 'No instalado');

  const UnattendedUpgradesStatus(this.id, this.label);

  final String id;
  final String label;

  static UnattendedUpgradesStatus fromId(String? id) {
    for (final s in UnattendedUpgradesStatus.values) {
      if (s.id == id) return s;
    }
    return UnattendedUpgradesStatus.unknown;
  }
}

class NetworkDevice {
  const NetworkDevice({
    required this.mac,
    required this.name,
    this.ip = '',
    this.vendor = 'Desconocido',
    this.category = DeviceCategory.unknown,
    this.isAuthorized = false,
    this.isOnline = false,
    this.isGateway = false,
    this.isLocalHost = false,
    this.isCritical = false,
    this.muteAlerts = false,
    this.notifyOnConnect = false,
    this.notifyOnDisconnect = false,
    this.notifyViaTelegram = true,
    this.notifyViaEmail = true,
    this.notifyViaDesktop = true,
    this.sshMonitorEnabled = false,
    this.sshTarget = '',
    this.sshPort = 22,
    this.notifyOnUpdates = false,
    this.updatesAlertThreshold = 10,
    this.updatesNotifyViaTelegram = true,
    this.updatesNotifyViaEmail = true,
    this.updatesNotifyViaDesktop = true,
    this.lastUpdatesAlertedAt,
    this.pendingUpdatesCount,
    this.securityUpdatesCount = 0,
    this.rebootRequired = false,
    this.unattendedUpgradesStatus = UnattendedUpgradesStatus.unknown,
    this.lastUpdateCheck,
    this.sshLastError,
    this.notes = '',
    this.latencyMs,
    this.firstSeen,
    this.lastSeen,
    this.lastAlertedAt,
    this.missedScans = 0,
  });

  final String mac;
  final String name;
  final String ip;
  final String vendor;
  final DeviceCategory category;
  final bool isAuthorized;
  final bool isOnline;
  final bool isGateway;
  final bool isLocalHost;
  final bool isCritical;
  final bool muteAlerts;
  final bool notifyOnConnect;
  final bool notifyOnDisconnect;
  final bool notifyViaTelegram;
  final bool notifyViaEmail;
  final bool notifyViaDesktop;
  final bool sshMonitorEnabled;
  final String sshTarget;
  final int sshPort;
  final bool notifyOnUpdates;
  final int updatesAlertThreshold;
  final bool updatesNotifyViaTelegram;
  final bool updatesNotifyViaEmail;
  final bool updatesNotifyViaDesktop;
  final DateTime? lastUpdatesAlertedAt;
  final int? pendingUpdatesCount;
  final int securityUpdatesCount;
  final bool rebootRequired;
  final UnattendedUpgradesStatus unattendedUpgradesStatus;
  final DateTime? lastUpdateCheck;
  final String? sshLastError;
  final String notes;
  final double? latencyMs;
  final DateTime? firstSeen;
  final DateTime? lastSeen;
  final DateTime? lastAlertedAt;
  final int missedScans;

  bool get hasStatusAlerts =>
      !muteAlerts && (notifyOnConnect || notifyOnDisconnect);

  bool get hasPendingUpdatesBadge =>
      sshMonitorEnabled &&
      isOnline &&
      ((pendingUpdatesCount ?? 0) > 0 || rebootRequired);

  bool get isRandomizedMac {
    final cleaned = mac.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (cleaned.length < 2) return false;
    final firstByte = int.tryParse(cleaned.substring(0, 2), radix: 16);
    if (firstByte == null) return false;
    return (firstByte & 0x02) != 0;
  }

  String get displayName {
    if (name.trim().isNotEmpty) return name.trim();
    if (isGateway) return 'Router (_gateway)';
    if (vendor.isNotEmpty && vendor != 'Desconocido' && vendor != 'Unknown') {
      return vendor;
    }
    if (ip.isNotEmpty) return 'Dispositivo $ip';
    return mac;
  }

  NetworkDevice copyWith({
    String? mac,
    String? name,
    String? ip,
    String? vendor,
    DeviceCategory? category,
    bool? isAuthorized,
    bool? isOnline,
    bool? isGateway,
    bool? isLocalHost,
    bool? isCritical,
    bool? muteAlerts,
    bool? notifyOnConnect,
    bool? notifyOnDisconnect,
    bool? notifyViaTelegram,
    bool? notifyViaEmail,
    bool? notifyViaDesktop,
    bool? sshMonitorEnabled,
    String? sshTarget,
    int? sshPort,
    bool? notifyOnUpdates,
    int? updatesAlertThreshold,
    bool? updatesNotifyViaTelegram,
    bool? updatesNotifyViaEmail,
    bool? updatesNotifyViaDesktop,
    DateTime? lastUpdatesAlertedAt,
    bool clearLastUpdatesAlertedAt = false,
    int? pendingUpdatesCount,
    bool clearPendingUpdates = false,
    int? securityUpdatesCount,
    bool? rebootRequired,
    UnattendedUpgradesStatus? unattendedUpgradesStatus,
    DateTime? lastUpdateCheck,
    String? sshLastError,
    bool clearSshError = false,
    String? notes,
    double? latencyMs,
    bool clearLatency = false,
    DateTime? firstSeen,
    DateTime? lastSeen,
    DateTime? lastAlertedAt,
    int? missedScans,
  }) {
    return NetworkDevice(
      mac: mac ?? this.mac,
      name: name ?? this.name,
      ip: ip ?? this.ip,
      vendor: vendor ?? this.vendor,
      category: category ?? this.category,
      isAuthorized: isAuthorized ?? this.isAuthorized,
      isOnline: isOnline ?? this.isOnline,
      isGateway: isGateway ?? this.isGateway,
      isLocalHost: isLocalHost ?? this.isLocalHost,
      isCritical: isCritical ?? this.isCritical,
      muteAlerts: muteAlerts ?? this.muteAlerts,
      notifyOnConnect: notifyOnConnect ?? this.notifyOnConnect,
      notifyOnDisconnect: notifyOnDisconnect ?? this.notifyOnDisconnect,
      notifyViaTelegram: notifyViaTelegram ?? this.notifyViaTelegram,
      notifyViaEmail: notifyViaEmail ?? this.notifyViaEmail,
      notifyViaDesktop: notifyViaDesktop ?? this.notifyViaDesktop,
      sshMonitorEnabled: sshMonitorEnabled ?? this.sshMonitorEnabled,
      sshTarget: sshTarget ?? this.sshTarget,
      sshPort: sshPort ?? this.sshPort,
      notifyOnUpdates: notifyOnUpdates ?? this.notifyOnUpdates,
      updatesAlertThreshold:
          updatesAlertThreshold ?? this.updatesAlertThreshold,
      updatesNotifyViaTelegram:
          updatesNotifyViaTelegram ?? this.updatesNotifyViaTelegram,
      updatesNotifyViaEmail:
          updatesNotifyViaEmail ?? this.updatesNotifyViaEmail,
      updatesNotifyViaDesktop:
          updatesNotifyViaDesktop ?? this.updatesNotifyViaDesktop,
      lastUpdatesAlertedAt: clearLastUpdatesAlertedAt
          ? null
          : (lastUpdatesAlertedAt ?? this.lastUpdatesAlertedAt),
      pendingUpdatesCount: clearPendingUpdates
          ? null
          : (pendingUpdatesCount ?? this.pendingUpdatesCount),
      securityUpdatesCount: securityUpdatesCount ?? this.securityUpdatesCount,
      rebootRequired: rebootRequired ?? this.rebootRequired,
      unattendedUpgradesStatus:
          unattendedUpgradesStatus ?? this.unattendedUpgradesStatus,
      lastUpdateCheck: lastUpdateCheck ?? this.lastUpdateCheck,
      sshLastError:
          clearSshError ? null : (sshLastError ?? this.sshLastError),
      notes: notes ?? this.notes,
      latencyMs: clearLatency ? null : (latencyMs ?? this.latencyMs),
      firstSeen: firstSeen ?? this.firstSeen,
      lastSeen: lastSeen ?? this.lastSeen,
      lastAlertedAt: lastAlertedAt ?? this.lastAlertedAt,
      missedScans: missedScans ?? this.missedScans,
    );
  }

  Map<String, dynamic> toJson({bool includeTransient = true}) {
    final map = <String, dynamic>{
      'mac': mac,
      'name': name,
      'ip': ip,
      'vendor': vendor,
      'category': category.id,
      'isAuthorized': isAuthorized,
      'isCritical': isCritical,
      'muteAlerts': muteAlerts,
      'notifyOnConnect': notifyOnConnect,
      'notifyOnDisconnect': notifyOnDisconnect,
      'notifyViaTelegram': notifyViaTelegram,
      'notifyViaEmail': notifyViaEmail,
      'notifyViaDesktop': notifyViaDesktop,
      'sshMonitorEnabled': sshMonitorEnabled,
      'sshTarget': sshTarget,
      'sshPort': sshPort,
      'notifyOnUpdates': notifyOnUpdates,
      'updatesAlertThreshold': updatesAlertThreshold,
      'updatesNotifyViaTelegram': updatesNotifyViaTelegram,
      'updatesNotifyViaEmail': updatesNotifyViaEmail,
      'updatesNotifyViaDesktop': updatesNotifyViaDesktop,
      'notes': notes,
    };
    if (includeTransient) {
      map['isGateway'] = isGateway;
      map['firstSeen'] = firstSeen?.toIso8601String();
      map['lastSeen'] = lastSeen?.toIso8601String();
      map['lastAlertedAt'] = lastAlertedAt?.toIso8601String();
      map['lastUpdatesAlertedAt'] = lastUpdatesAlertedAt?.toIso8601String();
      map['pendingUpdatesCount'] = pendingUpdatesCount;
      map['securityUpdatesCount'] = securityUpdatesCount;
      map['rebootRequired'] = rebootRequired;
      map['unattendedUpgradesStatus'] = unattendedUpgradesStatus.id;
      map['lastUpdateCheck'] = lastUpdateCheck?.toIso8601String();
    }
    return map;
  }

  factory NetworkDevice.fromJson(Map<String, dynamic> json) {
    final rawMac = (json['mac'] ?? '').toString().trim().toUpperCase();
    return NetworkDevice(
      mac: rawMac,
      name: (json['name'] ?? '').toString().trim(),
      ip: (json['ip'] ?? '').toString().trim(),
      vendor: (json['vendor'] ?? 'Desconocido').toString().trim(),
      category: DeviceCategory.fromId(json['category']?.toString()),
      isAuthorized: json['isAuthorized'] == true,
      isGateway: json['isGateway'] == true,
      isCritical: json['isCritical'] == true,
      muteAlerts: json['muteAlerts'] == true,
      notifyOnConnect: json['notifyOnConnect'] == true,
      notifyOnDisconnect: json['notifyOnDisconnect'] == true,
      notifyViaTelegram: json['notifyViaTelegram'] != false,
      notifyViaEmail: json['notifyViaEmail'] != false,
      notifyViaDesktop: json['notifyViaDesktop'] != false,
      sshMonitorEnabled: json['sshMonitorEnabled'] == true,
      sshTarget: (json['sshTarget'] ?? '').toString().trim(),
      sshPort: (json['sshPort'] is int)
          ? (json['sshPort'] as int).clamp(1, 65535)
          : (int.tryParse(json['sshPort']?.toString() ?? '') ?? 22)
              .clamp(1, 65535),
      notifyOnUpdates: json['notifyOnUpdates'] == true,
      updatesAlertThreshold: (json['updatesAlertThreshold'] is int)
          ? (json['updatesAlertThreshold'] as int).clamp(1, 500)
          : (int.tryParse(json['updatesAlertThreshold']?.toString() ?? '') ?? 10)
              .clamp(1, 500),
      updatesNotifyViaTelegram: json['updatesNotifyViaTelegram'] != false,
      updatesNotifyViaEmail: json['updatesNotifyViaEmail'] != false,
      updatesNotifyViaDesktop: json['updatesNotifyViaDesktop'] != false,
      lastUpdatesAlertedAt: _parseDate(json['lastUpdatesAlertedAt']),
      pendingUpdatesCount: json['pendingUpdatesCount'] is int
          ? json['pendingUpdatesCount'] as int
          : int.tryParse(json['pendingUpdatesCount']?.toString() ?? ''),
      securityUpdatesCount: json['securityUpdatesCount'] is int
          ? json['securityUpdatesCount'] as int
          : int.tryParse(json['securityUpdatesCount']?.toString() ?? '') ?? 0,
      rebootRequired: json['rebootRequired'] == true,
      unattendedUpgradesStatus: UnattendedUpgradesStatus.fromId(
        json['unattendedUpgradesStatus']?.toString(),
      ),
      lastUpdateCheck: _parseDate(json['lastUpdateCheck']),
      notes: (json['notes'] ?? '').toString(),
      firstSeen: _parseDate(json['firstSeen']),
      lastSeen: _parseDate(json['lastSeen']),
      lastAlertedAt: _parseDate(json['lastAlertedAt']),
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value == null || value.toString().isEmpty) return null;
    return DateTime.tryParse(value.toString());
  }

  static String normalizeMac(String input) {
    final cleaned = input.trim().toUpperCase().replaceAll('-', ':');
    final hexOnly = cleaned.replaceAll(RegExp(r'[^0-9A-F]'), '');
    if (hexOnly.length != 12) return cleaned;
    final parts = <String>[];
    for (int i = 0; i < 12; i += 2) {
      parts.add(hexOnly.substring(i, i + 2));
    }
    return parts.join(':');
  }

  static bool isValidMac(String input) {
    final normalized = normalizeMac(input);
    return RegExp(r'^([0-9A-F]{2}:){5}[0-9A-F]{2}$').hasMatch(normalized);
  }
}

class ScannedHost {
  const ScannedHost({
    required this.mac,
    required this.ip,
    this.vendor,
    this.hostname,
    this.latencyMs,
    this.isGateway = false,
    this.isLocalHost = false,
  });

  final String mac;
  final String ip;
  final String? vendor;
  final String? hostname;
  final double? latencyMs;
  final bool isGateway;
  final bool isLocalHost;
}

class NetworkInterfaceInfo {
  const NetworkInterfaceInfo({
    required this.interfaceName,
    required this.localIp,
    required this.localMac,
    required this.subnetCidr,
    required this.gatewayIp,
  });

  final String interfaceName;
  final String localIp;
  final String localMac;
  final String subnetCidr;
  final String gatewayIp;

  String get networkPrefix {
    final ipPart = subnetCidr.split('/').first;
    final octets = ipPart.split('.');
    if (octets.length == 4) {
      return '${octets[0]}.${octets[1]}.${octets[2]}';
    }
    return '192.168.1';
  }
}
