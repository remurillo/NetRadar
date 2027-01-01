import 'package:material_ui/material_ui.dart';

import '../controllers/radar_controller.dart';
import '../models/app_config.dart';
import '../theme/app_theme.dart';
import '../widgets/about_netradar_dialog.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.controller});

  final RadarController controller;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late bool _autoScanEnabled;
  late bool _autostartEnabled;
  late bool _closeToTray;
  late bool _startMinimizedOnBoot;
  late int _scanIntervalMinutes;
  late int _cooldownMinutes;
  late int _sshUpdateCheckMinutes;
  late bool _desktopNotifications;
  late bool _alertCriticalOffline;
  late bool _alertIpChange;
  late ScanEngine _scanEngine;
  late TextEditingController _subnetCtrl;

  // Telegram
  late bool _tgEnabled;
  late bool _tgSummary;
  late TextEditingController _tgTokenCtrl;
  late TextEditingController _tgChatIdCtrl;
  bool _obscureTgToken = true;
  bool _testingTelegram = false;

  // SMTP
  late bool _smtpEnabled;
  late bool _smtpSsl;
  late bool _smtpAllowInsecure;
  late TextEditingController _smtpHostCtrl;
  late TextEditingController _smtpPortCtrl;
  late TextEditingController _smtpUserCtrl;
  late TextEditingController _smtpPassCtrl;
  late TextEditingController _smtpFromCtrl;
  late TextEditingController _smtpToCtrl;
  bool _obscureSmtpPass = true;
  bool _testingSmtp = false;
  bool _hasUnsavedChanges = false;
  int _syncedConfigVersion = -1;

  @override
  void initState() {
    super.initState();
    _subnetCtrl = TextEditingController();
    _tgTokenCtrl = TextEditingController();
    _tgChatIdCtrl = TextEditingController();
    _smtpHostCtrl = TextEditingController();
    _smtpPortCtrl = TextEditingController();
    _smtpUserCtrl = TextEditingController();
    _smtpPassCtrl = TextEditingController();
    _smtpFromCtrl = TextEditingController();
    _smtpToCtrl = TextEditingController();
    _syncFromConfig(widget.controller.config, widget.controller.configVersion);
    widget.controller.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (widget.controller.configVersion != _syncedConfigVersion &&
        !_hasUnsavedChanges) {
      setState(() {
        _syncFromConfig(
          widget.controller.config,
          widget.controller.configVersion,
        );
      });
    }
  }

  void _syncFromConfig(AppConfig c, int version) {
    _syncedConfigVersion = version;
    _autoScanEnabled = c.autoScanEnabled;
    _autostartEnabled = widget.controller.autostartEnabled;
    _closeToTray = c.closeToTray;
    _startMinimizedOnBoot = c.startMinimizedOnBoot;
    _scanIntervalMinutes = c.scanIntervalMinutes;
    _cooldownMinutes = c.alertCooldownMinutes;
    _sshUpdateCheckMinutes = c.sshUpdateCheckMinutes;
    _desktopNotifications = c.desktopNotificationsEnabled;
    _alertCriticalOffline = c.alertOnCriticalOffline;
    _alertIpChange = c.alertOnIpChange;
    _scanEngine = c.scanEngine;
    _subnetCtrl.text = c.customSubnet;

    _tgEnabled = c.telegram.enabled;
    _tgSummary = c.telegram.includeConnectedSummary;
    _tgTokenCtrl.text = c.telegram.botToken;
    _tgChatIdCtrl.text = c.telegram.chatId;

    _smtpEnabled = c.smtp.enabled;
    _smtpSsl = c.smtp.useSsl;
    _smtpAllowInsecure = c.smtp.allowInsecure;
    _smtpHostCtrl.text = c.smtp.host;
    _smtpPortCtrl.text = '${c.smtp.port}';
    _smtpUserCtrl.text = c.smtp.username;
    _smtpPassCtrl.text = c.smtp.password;
    _smtpFromCtrl.text = c.smtp.fromAddress;
    _smtpToCtrl.text = c.smtp.recipients;
    _hasUnsavedChanges = false;
  }

  void _markDirty([VoidCallback? fn]) {
    setState(() {
      fn?.call();
      _hasUnsavedChanges = true;
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _subnetCtrl.dispose();
    _tgTokenCtrl.dispose();
    _tgChatIdCtrl.dispose();
    _smtpHostCtrl.dispose();
    _smtpPortCtrl.dispose();
    _smtpUserCtrl.dispose();
    _smtpPassCtrl.dispose();
    _smtpFromCtrl.dispose();
    _smtpToCtrl.dispose();
    super.dispose();
  }

  AppConfig _buildConfig() {
    return widget.controller.config.copyWith(
      autoScanEnabled: _autoScanEnabled,
      scanIntervalMinutes: _scanIntervalMinutes,
      alertCooldownMinutes: _cooldownMinutes,
      sshUpdateCheckMinutes: _sshUpdateCheckMinutes,
      closeToTray: _closeToTray,
      startMinimizedOnBoot: _startMinimizedOnBoot,
      desktopNotificationsEnabled: _desktopNotifications,
      alertOnCriticalOffline: _alertCriticalOffline,
      alertOnIpChange: _alertIpChange,
      customSubnet: _subnetCtrl.text.trim(),
      scanEngine: _scanEngine,
      telegram: TelegramConfig(
        enabled: _tgEnabled,
        botToken: _tgTokenCtrl.text.trim(),
        chatId: _tgChatIdCtrl.text.trim(),
        includeConnectedSummary: _tgSummary,
      ),
      smtp: SmtpConfig(
        enabled: _smtpEnabled,
        host: _smtpHostCtrl.text.trim(),
        port: int.tryParse(_smtpPortCtrl.text.trim()) ?? 587,
        useSsl: _smtpSsl,
        allowInsecure: _smtpAllowInsecure,
        username: _smtpUserCtrl.text.trim(),
        password: _smtpPassCtrl.text,
        fromAddress: _smtpFromCtrl.text.trim(),
        recipients: _smtpToCtrl.text.trim(),
      ),
    );
  }

  Future<void> _save() async {
    final prevMinimized = widget.controller.config.startMinimizedOnBoot;
    await widget.controller.updateConfig(_buildConfig());
    if (_autostartEnabled != widget.controller.autostartEnabled ||
        (_autostartEnabled && _startMinimizedOnBoot != prevMinimized)) {
      await widget.controller.setAutostartEnabled(
        _autostartEnabled,
        startMinimized: _startMinimizedOnBoot,
      );
    }
    if (!mounted) return;
    setState(() {
      _autostartEnabled = widget.controller.autostartEnabled;
      _syncedConfigVersion = widget.controller.configVersion;
      _hasUnsavedChanges = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Configuración guardada en ~/.config/net_radar/config.json'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final configPath = widget.controller.storage.configDirectory.path;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Configuración de NetRadar',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    'Las credenciales se guardan localmente fuera del proyecto',
                    style:
                        TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                ],
              ),
              const Spacer(),
              if (_hasUnsavedChanges) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.amber.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppTheme.amber.withValues(alpha: 0.5),
                    ),
                  ),
                  child: const Text(
                    'Cambios sin guardar',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.amber,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              ElevatedButton.icon(
                icon: const Icon(Icons.save_rounded, size: 18),
                label: const Text('Guardar cambios'),
                onPressed: _save,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ListView(
              children: [
                // 1. Network Scanner section
                _SectionCard(
                  icon: Icons.radar_rounded,
                  title: 'Escaneo de red y vigilancia',
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Escaneo automático periódico'),
                      subtitle: Text(
                        'Ejecuta un barrido cada $_scanIntervalMinutes minutos en segundo plano',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      value: _autoScanEnabled,
                      onChanged: (v) => _markDirty(() => _autoScanEnabled = v),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Intervalo de escaneo: $_scanIntervalMinutes min',
                                style: const TextStyle(fontSize: 13),
                              ),
                              Slider(
                                min: 1,
                                max: 30,
                                divisions: 29,
                                value: _scanIntervalMinutes.toDouble(),
                                onChanged: (v) => _markDirty(
                                  () => _scanIntervalMinutes = v.round(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Anti-spam entre alertas por MAC: $_cooldownMinutes min',
                                style: const TextStyle(fontSize: 13),
                              ),
                              Slider(
                                min: 5,
                                max: 240,
                                divisions: 47,
                                value: _cooldownMinutes.toDouble().clamp(5, 240),
                                onChanged: (v) => _markDirty(
                                  () => _cooldownMinutes = v.round(),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Comprobación automática de actualizaciones SSH (global):',
                          style: TextStyle(fontSize: 13),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: const [
                            (15, '15 min'),
                            (30, '30 min'),
                            (60, '1 hora'),
                            (120, '2 horas'),
                            (360, '6 horas'),
                            (720, '12 horas'),
                            (1440, '24 horas'),
                          ].map((opt) {
                            final minutes = opt.$1;
                            final label = opt.$2;
                            return ChoiceChip(
                              label: Text(label),
                              selected: _sshUpdateCheckMinutes == minutes,
                              onSelected: (_) => _markDirty(
                                () => _sshUpdateCheckMinutes = minutes,
                              ),
                              selectedColor:
                                  AppTheme.amber.withValues(alpha: 0.22),
                              side: BorderSide(
                                color: _sshUpdateCheckMinutes == minutes
                                    ? AppTheme.amber.withValues(alpha: 0.65)
                                    : AppTheme.border,
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Aplica a todos los PCs/portátiles con monitorización SSH activa.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<ScanEngine>(
                            initialValue: _scanEngine,
                            decoration: const InputDecoration(
                              labelText: 'Motor de escaneo',
                            ),
                            items: ScanEngine.values
                                .map(
                                  (e) => DropdownMenuItem(
                                    value: e,
                                    child: Text(e.label),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) _markDirty(() => _scanEngine = v);
                            },
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: TextField(
                            controller: _subnetCtrl,
                            onChanged: (_) => _markDirty(),
                            decoration: InputDecoration(
                              labelText: 'Subred manual (vacío = autodetectar)',
                              hintText:
                                  widget.controller.interfaceInfo?.subnetCidr ??
                                      '192.168.1.0/24',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _scanEngine.description,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    if (_scanEngine != ScanEngine.nativeLinux) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.bgDark,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: const SelectableText(
                          'Permiso sin sudo (ejecutar una vez en terminal):\n'
                          'sudo setcap cap_net_raw,cap_net_admin,cap_net_bind_service+eip \$(which nmap)',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontFamily: 'monospace',
                            color: AppTheme.cyan,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Avisar si un dispositivo crítico queda offline'),
                      value: _alertCriticalOffline,
                      onChanged: (v) =>
                          _markDirty(() => _alertCriticalOffline = v),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Registrar cambios de IP en el historial'),
                      value: _alertIpChange,
                      onChanged: (v) => _markDirty(() => _alertIpChange = v),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // 2. Ubuntu System & Desktop notifications
                _SectionCard(
                  icon: Icons.desktop_windows_rounded,
                  title: 'Sistema y escritorio (Ubuntu)',
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Seguir vigilando en segundo plano al cerrar la ventana',
                      ),
                      subtitle: const Text(
                        'Al pulsar la X, NetRadar se oculta en el icono de la barra superior de Ubuntu y mantiene los escaneos y alertas',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      value: _closeToTray,
                      onChanged: (v) => _markDirty(() => _closeToTray = v),
                    ),
                    const Divider(height: 14),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Arrancar NetRadar al iniciar Ubuntu'),
                      subtitle: Text(
                        'Crea ${widget.controller.autostart.autostartFilePath} (con 10 s de espera para la red)',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      value: _autostartEnabled,
                      onChanged: (v) =>
                          _markDirty(() => _autostartEnabled = v),
                    ),
                    if (_autostartEnabled)
                      Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Iniciar minimizado en la bandeja del sistema',
                            style: TextStyle(fontSize: 13),
                          ),
                          subtitle: const Text(
                            'Arranca vigilando silenciosamente en segundo plano sin abrir la ventana',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          value: _startMinimizedOnBoot,
                          onChanged: (v) =>
                              _markDirty(() => _startMinimizedOnBoot = v),
                        ),
                      ),
                    const Divider(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Activar avisos nativos con notify-send'),
                            subtitle: const Text(
                              'Muestra una alerta emergente en tu escritorio Ubuntu al detectar intrusos',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                            value: _desktopNotifications,
                            onChanged: (v) =>
                                _markDirty(() => _desktopNotifications = v),
                          ),
                        ),
                        const SizedBox(width: 12),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.notifications_active_outlined,
                              size: 17),
                          label: const Text('Probar aviso'),
                          onPressed: () async {
                            final res = await widget.controller
                                .testDesktopNotification();
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(res.message)),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // 3. Telegram Alerts
                _SectionCard(
                  icon: Icons.send_rounded,
                  title: 'Alertas por Telegram',
                  trailing: Switch(
                    value: _tgEnabled,
                    onChanged: (v) => _markDirty(() => _tgEnabled = v),
                  ),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _tgTokenCtrl,
                            obscureText: _obscureTgToken,
                            onChanged: (_) => _markDirty(),
                            decoration: InputDecoration(
                              labelText: 'Bot Token (@BotFather)',
                              hintText: '123456789:AAH...',
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscureTgToken
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 18,
                                ),
                                onPressed: () => setState(
                                  () => _obscureTgToken = !_obscureTgToken,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _tgChatIdCtrl,
                            onChanged: (_) => _markDirty(),
                            decoration: const InputDecoration(
                              labelText: 'Chat ID',
                              hintText: 'Ej. 123456789',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Incluir tabla resumen de dispositivos conectados en el mensaje',
                              style: TextStyle(fontSize: 13),
                            ),
                            value: _tgSummary,
                            onChanged: (v) =>
                                _markDirty(() => _tgSummary = v ?? true),
                          ),
                        ),
                        OutlinedButton.icon(
                          icon: _testingTelegram
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.send_rounded, size: 16),
                          label: const Text('Probar Telegram'),
                          onPressed: _testingTelegram
                              ? null
                              : () async {
                                  setState(() => _testingTelegram = true);
                                  final cfg = _buildConfig().telegram;
                                  final res =
                                      await widget.controller.testTelegram(cfg);
                                  if (!mounted) return;
                                  setState(() => _testingTelegram = false);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(res.message)),
                                  );
                                },
                        ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // 4. SMTP Email Alerts
                _SectionCard(
                  icon: Icons.mail_outline_rounded,
                  title: 'Alertas por correo electrónico (SMTP)',
                  trailing: Switch(
                    value: _smtpEnabled,
                    onChanged: (v) => _markDirty(() => _smtpEnabled = v),
                  ),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: _smtpHostCtrl,
                            onChanged: (_) => _markDirty(),
                            decoration: const InputDecoration(
                              labelText: 'Servidor SMTP',
                              hintText: 'smtp.gmail.com',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 110,
                          child: TextField(
                            controller: _smtpPortCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => _markDirty(),
                            decoration: const InputDecoration(
                              labelText: 'Puerto',
                              hintText: '587',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: _smtpFromCtrl,
                            onChanged: (_) => _markDirty(),
                            decoration: const InputDecoration(
                              labelText: 'Remitente (From)',
                              hintText: 'alertas@ejemplo.com',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _smtpUserCtrl,
                            onChanged: (_) => _markDirty(),
                            decoration: const InputDecoration(
                              labelText: 'Usuario SMTP',
                              hintText: 'tu_correo@gmail.com',
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _smtpPassCtrl,
                            obscureText: _obscureSmtpPass,
                            onChanged: (_) => _markDirty(),
                            decoration: InputDecoration(
                              labelText: 'Contraseña / Clave de aplicación',
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscureSmtpPass
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 18,
                                ),
                                onPressed: () => setState(
                                  () => _obscureSmtpPass = !_obscureSmtpPass,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _smtpToCtrl,
                      onChanged: (_) => _markDirty(),
                      decoration: const InputDecoration(
                        labelText: 'Destinatario(s)',
                        hintText: 'correo1@ejemplo.com, correo2@ejemplo.com',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 16,
                            children: [
                              FilterChip(
                                label: const Text('SSL directo (puerto 465)'),
                                selected: _smtpSsl,
                                onSelected: (v) => _markDirty(() {
                                  _smtpSsl = v;
                                  if (v && _smtpPortCtrl.text == '587') {
                                    _smtpPortCtrl.text = '465';
                                  } else if (!v &&
                                      _smtpPortCtrl.text == '465') {
                                    _smtpPortCtrl.text = '587';
                                  }
                                }),
                              ),
                              FilterChip(
                                label: const Text('Permitir SSL sin verificar'),
                                selected: _smtpAllowInsecure,
                                onSelected: (v) =>
                                    _markDirty(() => _smtpAllowInsecure = v),
                              ),
                            ],
                          ),
                        ),
                        OutlinedButton.icon(
                          icon: _testingSmtp
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.mark_email_read_outlined,
                                  size: 16),
                          label: const Text('Probar SMTP'),
                          onPressed: _testingSmtp
                              ? null
                              : () async {
                                  setState(() => _testingSmtp = true);
                                  final cfg = _buildConfig().smtp;
                                  final res =
                                      await widget.controller.testSmtp(cfg);
                                  if (!mounted) return;
                                  setState(() => _testingSmtp = false);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(res.message)),
                                  );
                                },
                        ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // Storage info
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.folder_outlined,
                          size: 18, color: AppTheme.cyan),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Carpeta de datos locales: $configPath',
                          style: const TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.info_outline_rounded, size: 17),
                        label: const Text('Acerca de NetRadar'),
                        onPressed: () => AboutNetRadarDialog.show(context),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.icon,
    required this.title,
    required this.children,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppTheme.cyan, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}
