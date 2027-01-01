import 'package:material_ui/material_ui.dart';

import '../models/app_config.dart';
import '../models/device.dart';
import '../services/oui_lookup.dart';
import '../theme/app_theme.dart';

Future<NetworkDevice?> showDeviceFormDialog(
  BuildContext context, {
  required AppConfig config,
  NetworkDevice? initial,
}) {
  return showDialog<NetworkDevice>(
    context: context,
    builder: (ctx) => _DeviceFormDialog(config: config, initial: initial),
  );
}

class _DeviceFormDialog extends StatefulWidget {
  const _DeviceFormDialog({required this.config, this.initial});

  final AppConfig config;
  final NetworkDevice? initial;

  @override
  State<_DeviceFormDialog> createState() => _DeviceFormDialogState();
}

class _DeviceFormDialogState extends State<_DeviceFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _macCtrl;
  late final TextEditingController _ipCtrl;
  late final TextEditingController _vendorCtrl;
  late final TextEditingController _notesCtrl;
  late final TextEditingController _sshTargetCtrl;
  late final TextEditingController _sshPortCtrl;
  late final TextEditingController _updatesThresholdCtrl;

  late DeviceCategory _category;
  late bool _isAuthorized;
  late bool _isCritical;
  late bool _muteAlerts;
  late bool _notifyOnConnect;
  late bool _notifyOnDisconnect;
  late bool _notifyViaTelegram;
  late bool _notifyViaEmail;
  late bool _notifyViaDesktop;
  late bool _sshMonitorEnabled;
  late bool _notifyOnUpdates;
  late bool _updatesNotifyViaTelegram;
  late bool _updatesNotifyViaEmail;
  late bool _updatesNotifyViaDesktop;

  bool get _tgAvailable =>
      widget.config.telegram.enabled && widget.config.telegram.isConfigured;
  bool get _smtpAvailable =>
      widget.config.smtp.enabled && widget.config.smtp.isConfigured;
  bool get _desktopAvailable => widget.config.desktopNotificationsEnabled;

  @override
  void initState() {
    super.initState();
    final d = widget.initial;
    _nameCtrl = TextEditingController(text: d?.name ?? '');
    _macCtrl = TextEditingController(text: d?.mac ?? '');
    _ipCtrl = TextEditingController(text: d?.ip ?? '');
    _vendorCtrl = TextEditingController(text: d?.vendor ?? '');
    _notesCtrl = TextEditingController(text: d?.notes ?? '');
    _sshTargetCtrl = TextEditingController(text: d?.sshTarget ?? '');
    _sshPortCtrl = TextEditingController(text: '${d?.sshPort ?? 22}');
    _updatesThresholdCtrl =
        TextEditingController(text: '${d?.updatesAlertThreshold ?? 10}');
    _category = d?.category ?? DeviceCategory.unknown;
    _isAuthorized = d?.isAuthorized ?? true;
    _isCritical = d?.isCritical ?? false;
    _muteAlerts = d?.muteAlerts ?? false;
    _notifyOnConnect = d?.notifyOnConnect ?? false;
    _notifyOnDisconnect = d?.notifyOnDisconnect ?? false;
    _notifyViaTelegram = _tgAvailable && (d?.notifyViaTelegram ?? true);
    _notifyViaEmail = _smtpAvailable && (d?.notifyViaEmail ?? true);
    _notifyViaDesktop = _desktopAvailable && (d?.notifyViaDesktop ?? true);
    _sshMonitorEnabled = d?.sshMonitorEnabled ?? false;
    _notifyOnUpdates = d?.notifyOnUpdates ?? false;
    _updatesNotifyViaTelegram =
        _tgAvailable && (d?.updatesNotifyViaTelegram ?? true);
    _updatesNotifyViaEmail =
        _smtpAvailable && (d?.updatesNotifyViaEmail ?? true);
    _updatesNotifyViaDesktop =
        _desktopAvailable && (d?.updatesNotifyViaDesktop ?? true);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _macCtrl.dispose();
    _ipCtrl.dispose();
    _vendorCtrl.dispose();
    _notesCtrl.dispose();
    _sshTargetCtrl.dispose();
    _sshPortCtrl.dispose();
    _updatesThresholdCtrl.dispose();
    super.dispose();
  }

  void _onMacChanged(String value) {
    final normalized = NetworkDevice.normalizeMac(value);
    if (NetworkDevice.isValidMac(normalized) &&
        (_vendorCtrl.text.trim().isEmpty ||
            _vendorCtrl.text.trim() == 'Desconocido')) {
      _vendorCtrl.text = OuiLookup.lookup(normalized);
    }
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final mac = NetworkDevice.normalizeMac(_macCtrl.text);
    final vendor = _vendorCtrl.text.trim().isNotEmpty
        ? _vendorCtrl.text.trim()
        : OuiLookup.lookup(mac);

    final result = (widget.initial ??
            NetworkDevice(mac: mac, name: _nameCtrl.text.trim()))
        .copyWith(
      mac: mac,
      name: _nameCtrl.text.trim(),
      ip: _ipCtrl.text.trim(),
      vendor: vendor,
      category: _category,
      isAuthorized: _isAuthorized,
      isCritical: _isCritical,
      muteAlerts: _muteAlerts,
      notifyOnConnect: _notifyOnConnect,
      notifyOnDisconnect: _notifyOnDisconnect,
      notifyViaTelegram: _tgAvailable && _notifyViaTelegram,
      notifyViaEmail: _smtpAvailable && _notifyViaEmail,
      notifyViaDesktop: _desktopAvailable && _notifyViaDesktop,
      sshMonitorEnabled: _sshMonitorEnabled,
      sshTarget: _sshTargetCtrl.text.trim(),
      sshPort:
          (int.tryParse(_sshPortCtrl.text.trim()) ?? 22).clamp(1, 65535),
      notifyOnUpdates: _sshMonitorEnabled && _notifyOnUpdates,
      updatesAlertThreshold:
          (int.tryParse(_updatesThresholdCtrl.text.trim()) ?? 10)
              .clamp(1, 500),
      updatesNotifyViaTelegram: _tgAvailable && _updatesNotifyViaTelegram,
      updatesNotifyViaEmail: _smtpAvailable && _updatesNotifyViaEmail,
      updatesNotifyViaDesktop: _desktopAvailable && _updatesNotifyViaDesktop,
      notes: _notesCtrl.text.trim(),
    );
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.initial != null;
    return AlertDialog(
      title: Row(
        children: [
          Icon(
            isEditing ? Icons.edit_rounded : Icons.add_circle_outline_rounded,
            color: AppTheme.cyan,
          ),
          const SizedBox(width: 10),
          Text(isEditing ? 'Editar dispositivo' : 'Añadir dispositivo autorizado'),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del dispositivo *',
                    hintText: 'Ej. Cámara Entrada, Portátil Trabajo...',
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Introduce un nombre' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        controller: _macCtrl,
                        enabled: !isEditing,
                        decoration: const InputDecoration(
                          labelText: 'Dirección MAC *',
                          hintText: 'AA:BB:CC:DD:EE:FF',
                        ),
                        onChanged: _onMacChanged,
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return 'MAC obligatoria';
                          }
                          if (!NetworkDevice.isValidMac(v)) {
                            return 'Formato inválido (AA:BB:CC:DD:EE:FF)';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _ipCtrl,
                        decoration: const InputDecoration(
                          labelText: 'IP local (opcional)',
                          hintText: '192.168.1.50',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<DeviceCategory>(
                        initialValue: _category,
                        decoration: const InputDecoration(labelText: 'Categoría'),
                        items: DeviceCategory.values
                            .map(
                              (c) => DropdownMenuItem(
                                value: c,
                                child: Row(
                                  children: [
                                    Icon(c.icon, size: 18, color: AppTheme.cyan),
                                    const SizedBox(width: 8),
                                    Text(c.label),
                                  ],
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _category = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _vendorCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Fabricante',
                          hintText: 'Autodetectado por MAC',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Notas (opcional)',
                    hintText: 'Ubicación, propietario, etc.',
                  ),
                ),
                const SizedBox(height: 14),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dispositivo autorizado'),
                  subtitle: const Text(
                    'No generará alertas de intruso al conectarse',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                  value: _isAuthorized,
                  onChanged: (v) => setState(() => _isAuthorized = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Dispositivo crítico'),
                  subtitle: const Text(
                    'Avisar si deja de responder durante 2 escaneos seguidos',
                    style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                  value: _isCritical,
                  onChanged: (v) => setState(() => _isCritical = v),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.bgDark,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: (_notifyOnConnect || _notifyOnDisconnect)
                          ? AppTheme.cyan.withValues(alpha: 0.45)
                          : AppTheme.border,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.notifications_active_outlined,
                            size: 16,
                            color: AppTheme.cyan,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Avisos de estado de este dispositivo',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Avisar cuando se conecte',
                          style: TextStyle(fontSize: 13),
                        ),
                        value: _notifyOnConnect,
                        onChanged: _muteAlerts
                            ? null
                            : (v) => setState(() => _notifyOnConnect = v),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'Avisar cuando se desconecte',
                          style: TextStyle(fontSize: 13),
                        ),
                        value: _notifyOnDisconnect,
                        onChanged: _muteAlerts
                            ? null
                            : (v) => setState(() => _notifyOnDisconnect = v),
                      ),
                      if ((_notifyOnConnect || _notifyOnDisconnect) &&
                          !_muteAlerts) ...[
                        const SizedBox(height: 6),
                        const Text(
                          'Canales de notificación:',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Tooltip(
                              message: _tgAvailable
                                  ? 'Enviar aviso por Telegram'
                                  : 'Activa y configura Telegram en Ajustes para habilitarlo',
                              child: FilterChip(
                                avatar: Icon(
                                  Icons.send_rounded,
                                  size: 15,
                                  color: _tgAvailable
                                      ? AppTheme.cyan
                                      : AppTheme.slate,
                                ),
                                label: Text(
                                  _tgAvailable
                                      ? 'Telegram'
                                      : 'Telegram (inactivo)',
                                ),
                                selected: _tgAvailable && _notifyViaTelegram,
                                onSelected: _tgAvailable
                                    ? (v) =>
                                        setState(() => _notifyViaTelegram = v)
                                    : null,
                                selectedColor:
                                    AppTheme.cyan.withValues(alpha: 0.2),
                              ),
                            ),
                            Tooltip(
                              message: _smtpAvailable
                                  ? 'Enviar aviso por Correo SMTP'
                                  : 'Activa y configura Correo SMTP en Ajustes para habilitarlo',
                              child: FilterChip(
                                avatar: Icon(
                                  Icons.mail_outline_rounded,
                                  size: 15,
                                  color: _smtpAvailable
                                      ? AppTheme.cyan
                                      : AppTheme.slate,
                                ),
                                label: Text(
                                  _smtpAvailable
                                      ? 'Correo SMTP'
                                      : 'Correo SMTP (inactivo)',
                                ),
                                selected: _smtpAvailable && _notifyViaEmail,
                                onSelected: _smtpAvailable
                                    ? (v) => setState(() => _notifyViaEmail = v)
                                    : null,
                                selectedColor:
                                    AppTheme.cyan.withValues(alpha: 0.2),
                              ),
                            ),
                            Tooltip(
                              message: _desktopAvailable
                                  ? 'Mostrar notificación en Ubuntu'
                                  : 'Activa notificaciones de escritorio en Ajustes para habilitarlo',
                              child: FilterChip(
                                avatar: Icon(
                                  Icons.desktop_windows_rounded,
                                  size: 15,
                                  color: _desktopAvailable
                                      ? AppTheme.cyan
                                      : AppTheme.slate,
                                ),
                                label: Text(
                                  _desktopAvailable
                                      ? 'Escritorio'
                                      : 'Escritorio (inactivo)',
                                ),
                                selected:
                                    _desktopAvailable && _notifyViaDesktop,
                                onSelected: _desktopAvailable
                                    ? (v) =>
                                        setState(() => _notifyViaDesktop = v)
                                    : null,
                                selectedColor:
                                    AppTheme.cyan.withValues(alpha: 0.2),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          (!_tgAvailable &&
                                  !_smtpAvailable &&
                                  !_desktopAvailable)
                              ? 'No hay ningún canal activo. Activa Telegram, SMTP o Escritorio en Ajustes.'
                              : 'Solo se pueden elegir los canales configurados y activos en Ajustes.',
                          style: TextStyle(
                            fontSize: 11,
                            color: (!_tgAvailable &&
                                    !_smtpAvailable &&
                                    !_desktopAvailable)
                                ? AppTheme.amber
                                : AppTheme.slate,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.bgDark,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _sshMonitorEnabled
                          ? AppTheme.amber.withValues(alpha: 0.5)
                          : AppTheme.border,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(
                          Icons.terminal_rounded,
                          size: 18,
                          color: AppTheme.amber,
                        ),
                        title: const Text(
                          'Monitorizar actualizaciones y control SSH',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: const Text(
                          'Aviso amarillo en el radar si tiene updates + reiniciar/apagar',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        value: _sshMonitorEnabled,
                        onChanged: (v) =>
                            setState(() => _sshMonitorEnabled = v),
                      ),
                      if (_sshMonitorEnabled) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: _sshTargetCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Destino SSH *',
                                  hintText: 'usuario@equipo.local',
                                ),
                                validator: (v) {
                                  if (_sshMonitorEnabled &&
                                      (v == null || v.trim().isEmpty)) {
                                    return 'Indica usuario@host.local';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 1,
                              child: TextFormField(
                                controller: _sshPortCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Puerto',
                                  hintText: '22',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Usa acceso SSH con clave sin contraseña (BatchMode).',
                          style: TextStyle(fontSize: 11, color: AppTheme.slate),
                        ),
                        const Divider(height: 18),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Avisar si alcanza umbral de actualizaciones',
                            style: TextStyle(fontSize: 13),
                          ),
                          subtitle: const Text(
                            'Envía 1 aviso cada 24 h mientras supere el límite',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          value: _notifyOnUpdates,
                          onChanged: _muteAlerts
                              ? null
                              : (v) => setState(() => _notifyOnUpdates = v),
                        ),
                        if (_notifyOnUpdates && !_muteAlerts) ...[
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Avisar a partir de (actualizaciones pendientes):',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 88,
                                child: TextFormField(
                                  controller: _updatesThresholdCtrl,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    contentPadding: EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 8,
                                    ),
                                    hintText: '10',
                                  ),
                                  validator: (v) {
                                    if (!_sshMonitorEnabled ||
                                        !_notifyOnUpdates) {
                                      return null;
                                    }
                                    final n = int.tryParse((v ?? '').trim());
                                    if (n == null || n < 1) return '≥ 1';
                                    return null;
                                  },
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Canales de aviso para actualizaciones:',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Tooltip(
                                message: _tgAvailable
                                    ? 'Avisar por Telegram'
                                    : 'Activa y configura Telegram en Ajustes',
                                child: FilterChip(
                                  avatar: Icon(
                                    Icons.send_rounded,
                                    size: 15,
                                    color: _tgAvailable
                                        ? AppTheme.amber
                                        : AppTheme.slate,
                                  ),
                                  label: Text(
                                    _tgAvailable
                                        ? 'Telegram'
                                        : 'Telegram (inactivo)',
                                  ),
                                  selected: _tgAvailable &&
                                      _updatesNotifyViaTelegram,
                                  onSelected: _tgAvailable
                                      ? (v) => setState(
                                            () =>
                                                _updatesNotifyViaTelegram = v,
                                          )
                                      : null,
                                  selectedColor:
                                      AppTheme.amber.withValues(alpha: 0.2),
                                ),
                              ),
                              Tooltip(
                                message: _smtpAvailable
                                    ? 'Avisar por Correo SMTP'
                                    : 'Activa y configura Correo SMTP en Ajustes',
                                child: FilterChip(
                                  avatar: Icon(
                                    Icons.mail_outline_rounded,
                                    size: 15,
                                    color: _smtpAvailable
                                        ? AppTheme.amber
                                        : AppTheme.slate,
                                  ),
                                  label: Text(
                                    _smtpAvailable
                                        ? 'Correo SMTP'
                                        : 'Correo SMTP (inactivo)',
                                  ),
                                  selected:
                                      _smtpAvailable && _updatesNotifyViaEmail,
                                  onSelected: _smtpAvailable
                                      ? (v) => setState(
                                            () => _updatesNotifyViaEmail = v,
                                          )
                                      : null,
                                  selectedColor:
                                      AppTheme.amber.withValues(alpha: 0.2),
                                ),
                              ),
                              Tooltip(
                                message: _desktopAvailable
                                    ? 'Notificación en Ubuntu'
                                    : 'Activa escritorio en Ajustes',
                                child: FilterChip(
                                  avatar: Icon(
                                    Icons.desktop_windows_rounded,
                                    size: 15,
                                    color: _desktopAvailable
                                        ? AppTheme.amber
                                        : AppTheme.slate,
                                  ),
                                  label: Text(
                                    _desktopAvailable
                                        ? 'Escritorio'
                                        : 'Escritorio (inactivo)',
                                  ),
                                  selected: _desktopAvailable &&
                                      _updatesNotifyViaDesktop,
                                  onSelected: _desktopAvailable
                                      ? (v) => setState(
                                            () => _updatesNotifyViaDesktop = v,
                                          )
                                      : null,
                                  selectedColor:
                                      AppTheme.amber.withValues(alpha: 0.2),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Silenciar todas las alertas de este dispositivo'),
                  value: _muteAlerts,
                  onChanged: (v) => setState(() => _muteAlerts = v),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton.icon(
          icon: const Icon(Icons.save_rounded, size: 18),
          label: const Text('Guardar'),
          onPressed: _submit,
        ),
      ],
    );
  }
}
