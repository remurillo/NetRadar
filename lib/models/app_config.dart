enum ScanEngine {
  nativeLinux('native', 'Nativo Linux (sin sudo)', 'Usa barrido rápido UDP/ping + tabla ARP del kernel'),
  nmap('nmap', 'Nmap', 'Requiere nmap instalado (mejor con setcap)'),
  arpScan('arp_scan', 'arp-scan', 'Requiere arp-scan instalado con permisos cap_net_raw');

  const ScanEngine(this.id, this.label, this.description);

  final String id;
  final String label;
  final String description;

  static ScanEngine fromId(String? id) {
    for (final e in ScanEngine.values) {
      if (e.id == id) return e;
    }
    return ScanEngine.nativeLinux;
  }
}

class TelegramConfig {
  const TelegramConfig({
    this.enabled = false,
    this.botToken = '',
    this.chatId = '',
    this.includeConnectedSummary = true,
  });

  final bool enabled;
  final String botToken;
  final String chatId;
  final bool includeConnectedSummary;

  bool get isConfigured => botToken.trim().isNotEmpty && chatId.trim().isNotEmpty;

  TelegramConfig copyWith({
    bool? enabled,
    String? botToken,
    String? chatId,
    bool? includeConnectedSummary,
  }) {
    return TelegramConfig(
      enabled: enabled ?? this.enabled,
      botToken: botToken ?? this.botToken,
      chatId: chatId ?? this.chatId,
      includeConnectedSummary:
          includeConnectedSummary ?? this.includeConnectedSummary,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'botToken': botToken,
        'chatId': chatId,
        'includeConnectedSummary': includeConnectedSummary,
      };

  factory TelegramConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const TelegramConfig();
    return TelegramConfig(
      enabled: json['enabled'] == true,
      botToken: (json['botToken'] ?? '').toString(),
      chatId: (json['chatId'] ?? '').toString(),
      includeConnectedSummary: json['includeConnectedSummary'] != false,
    );
  }
}

class SmtpConfig {
  const SmtpConfig({
    this.enabled = false,
    this.host = '',
    this.port = 587,
    this.useSsl = false,
    this.allowInsecure = false,
    this.username = '',
    this.password = '',
    this.fromAddress = '',
    this.recipients = '',
  });

  final bool enabled;
  final String host;
  final int port;
  final bool useSsl;
  final bool allowInsecure;
  final String username;
  final String password;
  final String fromAddress;
  final String recipients;

  bool get isConfigured =>
      host.trim().isNotEmpty &&
      recipients.trim().isNotEmpty &&
      (fromAddress.trim().isNotEmpty || username.trim().isNotEmpty);

  List<String> get recipientList => recipients
      .split(RegExp(r'[,;\s]+'))
      .map((e) => e.trim())
      .where((e) => e.contains('@'))
      .toList();

  SmtpConfig copyWith({
    bool? enabled,
    String? host,
    int? port,
    bool? useSsl,
    bool? allowInsecure,
    String? username,
    String? password,
    String? fromAddress,
    String? recipients,
  }) {
    return SmtpConfig(
      enabled: enabled ?? this.enabled,
      host: host ?? this.host,
      port: port ?? this.port,
      useSsl: useSsl ?? this.useSsl,
      allowInsecure: allowInsecure ?? this.allowInsecure,
      username: username ?? this.username,
      password: password ?? this.password,
      fromAddress: fromAddress ?? this.fromAddress,
      recipients: recipients ?? this.recipients,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'host': host,
        'port': port,
        'useSsl': useSsl,
        'allowInsecure': allowInsecure,
        'username': username,
        'password': password,
        'fromAddress': fromAddress,
        'recipients': recipients,
      };

  factory SmtpConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const SmtpConfig();
    return SmtpConfig(
      enabled: json['enabled'] == true,
      host: (json['host'] ?? '').toString(),
      port: (json['port'] is int)
          ? json['port'] as int
          : int.tryParse(json['port']?.toString() ?? '') ?? 587,
      useSsl: json['useSsl'] == true,
      allowInsecure: json['allowInsecure'] == true,
      username: (json['username'] ?? '').toString(),
      password: (json['password'] ?? '').toString(),
      fromAddress: (json['fromAddress'] ?? '').toString(),
      recipients: (json['recipients'] ?? '').toString(),
    );
  }
}

class AppConfig {
  const AppConfig({
    this.autoScanEnabled = true,
    this.scanIntervalMinutes = 5,
    this.alertCooldownMinutes = 60,
    this.sshUpdateCheckMinutes = 30,
    this.closeToTray = true,
    this.startMinimizedOnBoot = true,
    this.desktopNotificationsEnabled = true,
    this.alertOnCriticalOffline = true,
    this.alertOnIpChange = false,
    this.showOfflineOnRadar = true,
    this.customSubnet = '',
    this.scanEngine = ScanEngine.nativeLinux,
    this.telegram = const TelegramConfig(),
    this.smtp = const SmtpConfig(),
  });

  final bool autoScanEnabled;
  final int scanIntervalMinutes;
  final int alertCooldownMinutes;
  final int sshUpdateCheckMinutes;
  final bool closeToTray;
  final bool startMinimizedOnBoot;
  final bool desktopNotificationsEnabled;
  final bool alertOnCriticalOffline;
  final bool alertOnIpChange;
  final bool showOfflineOnRadar;
  final String customSubnet;
  final ScanEngine scanEngine;
  final TelegramConfig telegram;
  final SmtpConfig smtp;

  AppConfig copyWith({
    bool? autoScanEnabled,
    int? scanIntervalMinutes,
    int? alertCooldownMinutes,
    int? sshUpdateCheckMinutes,
    bool? closeToTray,
    bool? startMinimizedOnBoot,
    bool? desktopNotificationsEnabled,
    bool? alertOnCriticalOffline,
    bool? alertOnIpChange,
    bool? showOfflineOnRadar,
    String? customSubnet,
    ScanEngine? scanEngine,
    TelegramConfig? telegram,
    SmtpConfig? smtp,
  }) {
    return AppConfig(
      autoScanEnabled: autoScanEnabled ?? this.autoScanEnabled,
      scanIntervalMinutes: scanIntervalMinutes ?? this.scanIntervalMinutes,
      alertCooldownMinutes: alertCooldownMinutes ?? this.alertCooldownMinutes,
      sshUpdateCheckMinutes:
          sshUpdateCheckMinutes ?? this.sshUpdateCheckMinutes,
      closeToTray: closeToTray ?? this.closeToTray,
      startMinimizedOnBoot: startMinimizedOnBoot ?? this.startMinimizedOnBoot,
      desktopNotificationsEnabled:
          desktopNotificationsEnabled ?? this.desktopNotificationsEnabled,
      alertOnCriticalOffline:
          alertOnCriticalOffline ?? this.alertOnCriticalOffline,
      alertOnIpChange: alertOnIpChange ?? this.alertOnIpChange,
      showOfflineOnRadar: showOfflineOnRadar ?? this.showOfflineOnRadar,
      customSubnet: customSubnet ?? this.customSubnet,
      scanEngine: scanEngine ?? this.scanEngine,
      telegram: telegram ?? this.telegram,
      smtp: smtp ?? this.smtp,
    );
  }

  Map<String, dynamic> toJson() => {
        'autoScanEnabled': autoScanEnabled,
        'scanIntervalMinutes': scanIntervalMinutes,
        'alertCooldownMinutes': alertCooldownMinutes,
        'sshUpdateCheckMinutes': sshUpdateCheckMinutes,
        'closeToTray': closeToTray,
        'startMinimizedOnBoot': startMinimizedOnBoot,
        'desktopNotificationsEnabled': desktopNotificationsEnabled,
        'alertOnCriticalOffline': alertOnCriticalOffline,
        'alertOnIpChange': alertOnIpChange,
        'showOfflineOnRadar': showOfflineOnRadar,
        'customSubnet': customSubnet,
        'scanEngine': scanEngine.id,
        'telegram': telegram.toJson(),
        'smtp': smtp.toJson(),
      };

  factory AppConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AppConfig();
    return AppConfig(
      autoScanEnabled: json['autoScanEnabled'] != false,
      scanIntervalMinutes: (json['scanIntervalMinutes'] is int)
          ? (json['scanIntervalMinutes'] as int).clamp(1, 120)
          : 5,
      alertCooldownMinutes: (json['alertCooldownMinutes'] is int)
          ? (json['alertCooldownMinutes'] as int).clamp(1, 1440)
          : 60,
      sshUpdateCheckMinutes: (json['sshUpdateCheckMinutes'] is int)
          ? (json['sshUpdateCheckMinutes'] as int).clamp(5, 1440)
          : 30,
      closeToTray: json['closeToTray'] != false,
      startMinimizedOnBoot: json['startMinimizedOnBoot'] != false,
      desktopNotificationsEnabled: json['desktopNotificationsEnabled'] != false,
      alertOnCriticalOffline: json['alertOnCriticalOffline'] != false,
      alertOnIpChange: json['alertOnIpChange'] == true,
      showOfflineOnRadar: json['showOfflineOnRadar'] != false,
      customSubnet: (json['customSubnet'] ?? '').toString(),
      scanEngine: ScanEngine.fromId(json['scanEngine']?.toString()),
      telegram: TelegramConfig.fromJson(
        json['telegram'] is Map<String, dynamic>
            ? json['telegram'] as Map<String, dynamic>
            : null,
      ),
      smtp: SmtpConfig.fromJson(
        json['smtp'] is Map<String, dynamic>
            ? json['smtp'] as Map<String, dynamic>
            : null,
      ),
    );
  }
}
