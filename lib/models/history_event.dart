import 'package:material_ui/material_ui.dart';

enum EventType {
  intruderDetected('intruder', 'Intruso detectado', Icons.warning_amber_rounded),
  deviceOnline('online', 'Dispositivo conectado', Icons.wifi_rounded),
  deviceOffline('offline', 'Dispositivo desconectado', Icons.wifi_off_rounded),
  criticalOffline('critical_offline', 'Crítico sin conexión', Icons.error_outline_rounded),
  ipChanged('ip_changed', 'Cambio de IP', Icons.swap_horiz_rounded),
  alertSent('alert_sent', 'Alerta enviada', Icons.notifications_active_rounded),
  alertError('alert_error', 'Error de alerta', Icons.notification_important_rounded),
  system('system', 'Sistema', Icons.info_outline_rounded);

  const EventType(this.id, this.label, this.icon);

  final String id;
  final String label;
  final IconData icon;

  static EventType fromId(String? id) {
    for (final t in EventType.values) {
      if (t.id == id) return t;
    }
    return EventType.system;
  }
}

class HistoryEvent {
  const HistoryEvent({
    required this.id,
    required this.timestamp,
    required this.type,
    required this.title,
    required this.details,
    this.mac,
    this.ip,
  });

  final String id;
  final DateTime timestamp;
  final EventType type;
  final String title;
  final String details;
  final String? mac;
  final String? ip;

  Map<String, dynamic> toJson() => {
        'id': id,
        'timestamp': timestamp.toIso8601String(),
        'type': type.id,
        'title': title,
        'details': details,
        'mac': mac,
        'ip': ip,
      };

  factory HistoryEvent.fromJson(Map<String, dynamic> json) {
    return HistoryEvent(
      id: (json['id'] ?? '').toString(),
      timestamp:
          DateTime.tryParse(json['timestamp']?.toString() ?? '') ?? DateTime.now(),
      type: EventType.fromId(json['type']?.toString()),
      title: (json['title'] ?? '').toString(),
      details: (json['details'] ?? '').toString(),
      mac: json['mac']?.toString(),
      ip: json['ip']?.toString(),
    );
  }
}
