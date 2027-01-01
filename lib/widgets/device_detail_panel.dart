import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../controllers/radar_controller.dart';
import '../models/device.dart';
import '../services/network_scanner.dart';
import '../services/ssh_monitor_service.dart';
import '../theme/app_theme.dart';
import 'device_form_dialog.dart';
import 'ssh_upgrade_dialog.dart';

class DeviceDetailPanel extends StatefulWidget {
  const DeviceDetailPanel({
    super.key,
    required this.controller,
    required this.device,
  });

  final RadarController controller;
  final NetworkDevice? device;

  @override
  State<DeviceDetailPanel> createState() => _DeviceDetailPanelState();
}

class _DeviceDetailPanelState extends State<DeviceDetailPanel> {
  bool _pingLoading = false;
  String? _pingResult;
  bool _portScanLoading = false;
  List<PortCheckResult>? _portResults;
  bool _identifyLoading = false;
  DeviceFingerprint? _fingerprint;
  bool _sshCheckingUpdates = false;
  bool _sshPowerLoading = false;
  String? _lastDeviceMac;

  @override
  void didUpdateWidget(covariant DeviceDetailPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.device?.mac != _lastDeviceMac) {
      _lastDeviceMac = widget.device?.mac;
      _pingResult = null;
      _portResults = null;
      _fingerprint = null;
      _pingLoading = false;
      _portScanLoading = false;
      _identifyLoading = false;
      _sshCheckingUpdates = false;
      _sshPowerLoading = false;
    }
  }

  Future<void> _doCheckUpdates(NetworkDevice d) async {
    setState(() => _sshCheckingUpdates = true);
    final res = await widget.controller.checkSshUpdatesForDevice(d);
    if (!mounted) return;
    setState(() => _sshCheckingUpdates = false);
    final msg = res.success
        ? (res.totalUpdates > 0
            ? '${res.totalUpdates} actualizaciones pendientes${res.securityUpdates > 0 ? " (${res.securityUpdates} de seguridad)" : ""}'
            : (res.rebootRequired
                ? 'Sin paquetes pendientes, pero requiere reinicio'
                : 'Sistema al día (0 actualizaciones pendientes)'))
        : (res.errorMessage ?? 'Error comprobando actualizaciones');
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _confirmAndRunPowerAction(
    NetworkDevice d, {
    required bool isReboot,
  }) async {
    final actionVerb = isReboot ? 'reiniciar' : 'apagar';
    final target = widget.controller.sshMonitor.resolveTarget(d);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(
              isReboot ? Icons.restart_alt_rounded : Icons.power_settings_new_rounded,
              color: isReboot ? AppTheme.amber : AppTheme.crimson,
            ),
            const SizedBox(width: 8),
            Text(isReboot ? 'Reiniciar equipo por SSH' : 'Apagar equipo por SSH'),
          ],
        ),
        content: Text(
          '¿Seguro que quieres $actionVerb "${d.displayName}" ($target)?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isReboot ? AppTheme.amber : AppTheme.crimson,
              foregroundColor: isReboot ? AppTheme.bgDark : Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isReboot ? 'Reiniciar ahora' : 'Apagar ahora'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _sshPowerLoading = true);
    final SshPowerActionResult res = isReboot
        ? await widget.controller.rebootDeviceViaSsh(d)
        : await widget.controller.shutdownDeviceViaSsh(d);
    if (!mounted) return;
    setState(() => _sshPowerLoading = false);

    if (res.needsPasswordlessSudoHint) {
      final userPart = target.contains('@') ? target.split('@').first : 'tu_usuario';
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Permiso sudo sin contraseña requerido'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(res.message),
              const SizedBox(height: 10),
              const Text(
                'Para permitir reiniciar/apagar sin clave desde SSH, ejecuta una vez en el equipo remoto:',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.bgDark,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.border),
                ),
                child: SelectableText(
                  'echo "$userPart ALL=(ALL) NOPASSWD: /sbin/reboot, /sbin/poweroff" | sudo tee /etc/sudoers.d/netradar-power && sudo chmod 440 /etc/sudoers.d/netradar-power',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    color: AppTheme.cyan,
                  ),
                ),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Entendido'),
            ),
          ],
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(res.message)),
    );
  }

  Future<void> _doIdentify(NetworkDevice d) async {
    setState(() {
      _identifyLoading = true;
      _fingerprint = null;
    });
    final fp = await widget.controller.identifyDevice(d);
    if (!mounted) return;
    setState(() {
      _identifyLoading = false;
      _fingerprint = fp;
    });
  }

  Future<void> _doPing(NetworkDevice d) async {
    setState(() {
      _pingLoading = true;
      _pingResult = null;
    });
    final ms = await widget.controller.pingDevice(d);
    if (!mounted) return;
    setState(() {
      _pingLoading = false;
      _pingResult = ms != null
          ? 'Respondió en ${ms.toStringAsFixed(1)} ms'
          : 'Sin respuesta ICMP (puede tener firewall)';
    });
  }

  Future<void> _doPortScan(NetworkDevice d) async {
    setState(() {
      _portScanLoading = true;
      _portResults = null;
    });
    final ports = await widget.controller.scanDevicePorts(d);
    if (!mounted) return;
    setState(() {
      _portScanLoading = false;
      _portResults = ports;
    });
  }

  void _copy(String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copiado: $value'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.device;
    if (d == null) {
      return _buildEmptyOverview();
    }

    final isIntruder = d.isOnline && !d.isAuthorized;
    final statusColor = d.isGateway
        ? AppTheme.cyan
        : (isIntruder
            ? AppTheme.crimson
            : (d.isOnline ? AppTheme.emerald : AppTheme.slate));

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isIntruder
              ? AppTheme.crimson.withValues(alpha: 0.5)
              : AppTheme.border,
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: statusColor.withValues(alpha: 0.5)),
                ),
                child: Icon(d.category.icon, color: statusColor, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.displayName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      d.category.label,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Cerrar ficha',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: () => widget.controller.selectDevice(null),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Status badges
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Badge(
                label: d.isOnline ? 'CONECTADO' : 'DESCONECTADO',
                color: d.isOnline ? AppTheme.emerald : AppTheme.slate,
              ),
              _Badge(
                label: d.isAuthorized ? 'AUTORIZADO' : 'NO AUTORIZADO',
                color: d.isAuthorized ? AppTheme.cyan : AppTheme.crimson,
              ),
              if (d.isRandomizedMac)
                const _Badge(
                  label: 'MAC PRIVADA',
                  color: AppTheme.amber,
                ),
              if (d.isCritical)
                const _Badge(
                  label: 'CRÍTICO',
                  color: AppTheme.amber,
                ),
              if (d.hasStatusAlerts)
                _Badge(
                  label: _statusAlertBadgeLabel(d),
                  color: AppTheme.cyan,
                ),
              if (d.sshMonitorEnabled && (d.pendingUpdatesCount ?? 0) > 0)
                _Badge(
                  label: '↑ ${d.pendingUpdatesCount} UPDATES',
                  color: AppTheme.amber,
                ),
              if (d.sshMonitorEnabled && d.rebootRequired)
                const _Badge(
                  label: 'REINICIO REQ.',
                  color: AppTheme.amber,
                ),
              if (d.isLocalHost)
                const _Badge(
                  label: 'ESTE EQUIPO',
                  color: AppTheme.cyan,
                ),
            ],
          ),
          const SizedBox(height: 16),

          // Possible MAC rotation suggestions for unknown devices
          if (!d.isAuthorized) ...[
            _buildRotationSuggestionsCard(d),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.emerald,
                  foregroundColor: AppTheme.bgDark,
                ),
                icon: const Icon(Icons.verified_user_rounded, size: 18),
                label: const Text('Autorizar este dispositivo'),
                onPressed: () async {
                  final edited = await showDeviceFormDialog(
                    context,
                    config: widget.controller.config,
                    initial: d.copyWith(isAuthorized: true),
                  );
                  if (edited != null) {
                    await widget.controller.upsertDevice(edited);
                  }
                },
              ),
            ),
            const SizedBox(height: 10),
          ],

          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.edit_rounded, size: 16),
                  label: const Text('Editar'),
                  onPressed: () async {
                    final edited = await showDeviceFormDialog(
                      context,
                      config: widget.controller.config,
                      initial: d,
                    );
                    if (edited != null) {
                      await widget.controller.upsertDevice(edited);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              if (d.isAuthorized)
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.remove_moderator_outlined, size: 16),
                    label: const Text('Revocar'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.amber,
                    ),
                    onPressed: () =>
                        widget.controller.revokeAuthorization(d.mac),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(),
          const SizedBox(height: 12),

          _InfoRow(
            label: 'IP Local',
            value: d.ip.isEmpty ? '—' : d.ip,
            monospace: true,
            onCopy: d.ip.isEmpty ? null : () => _copy('IP', d.ip),
          ),
          _InfoRow(
            label: 'Dirección MAC',
            value: d.mac,
            monospace: true,
            onCopy: () => _copy('MAC', d.mac),
          ),
          _InfoRow(label: 'Fabricante', value: d.vendor),
          _InfoRow(
            label: 'Latencia',
            value: d.latencyMs != null
                ? '${d.latencyMs!.toStringAsFixed(1)} ms'
                : '—',
          ),
          _InfoRow(label: 'Primera vez', value: _formatDate(d.firstSeen)),
          _InfoRow(label: 'Última vez', value: _formatDate(d.lastSeen)),
          if (d.hasStatusAlerts)
            _InfoRow(
              label: 'Avisos estado',
              value: _statusAlertDetail(d),
            ),
          if (d.notes.trim().isNotEmpty)
            _InfoRow(label: 'Notas', value: d.notes),

          if (d.sshMonitorEnabled) ...[
            const SizedBox(height: 14),
            const Divider(),
            const SizedBox(height: 12),
            _buildSshControlSection(d),
          ],

          const SizedBox(height: 14),
          const Divider(),
          const SizedBox(height: 12),

          const Text(
            'HERRAMIENTAS DE RED',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 10),

          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.cyan.withValues(alpha: 0.16),
                  foregroundColor: AppTheme.cyan,
                  side: BorderSide(color: AppTheme.cyan.withValues(alpha: 0.5)),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                ),
                icon: _identifyLoading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.cyan,
                        ),
                      )
                    : const Icon(Icons.fingerprint_rounded, size: 17),
                label: Text(_identifyLoading ? 'Analizando...' : 'Identificar'),
                onPressed: (d.ip.isEmpty || _identifyLoading)
                    ? null
                    : () => _doIdentify(d),
              ),
              OutlinedButton.icon(
                icon: _pingLoading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.network_ping_rounded, size: 16),
                label: const Text('Ping'),
                onPressed:
                    (d.ip.isEmpty || _pingLoading) ? null : () => _doPing(d),
              ),
              OutlinedButton.icon(
                icon: _portScanLoading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.security_rounded, size: 16),
                label: const Text('Puertos TCP'),
                onPressed: (d.ip.isEmpty || _portScanLoading)
                    ? null
                    : () => _doPortScan(d),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.power_settings_new_rounded, size: 16),
                label: const Text('Wake-on-LAN'),
                onPressed: () async {
                  final ok = await widget.controller.wakeDevice(d);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? 'Paquete mágico WoL enviado a ${d.mac}'
                            : 'No se pudo enviar Wake-on-LAN',
                      ),
                    ),
                  );
                },
              ),
            ],
          ),

          if (_fingerprint != null) ...[
            const SizedBox(height: 12),
            _buildFingerprintCard(d, _fingerprint!),
          ],

          if (_pingResult != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.bgDark,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.border),
              ),
              child: Text(
                _pingResult!,
                style: const TextStyle(
                  fontSize: 12,
                  fontFamily: 'monospace',
                  color: AppTheme.cyan,
                ),
              ),
            ),
          ],

          if (_portResults != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.bgDark,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Puertos TCP abiertos:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (_portResults!.where((p) => p.isOpen).isEmpty)
                    const Text(
                      'Ningún puerto común abierto detectado.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondary,
                      ),
                    )
                  else
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _portResults!
                          .where((p) => p.isOpen)
                          .map(
                            (p) => _Badge(
                              label: '${p.port} (${p.serviceName})',
                              color: AppTheme.emerald,
                            ),
                          )
                          .toList(),
                    ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 18),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: AppTheme.crimson),
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            label: const Text('Eliminar del registro'),
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Eliminar dispositivo'),
                  content: Text(
                    '¿Eliminar "${d.displayName}" (${d.mac}) de NetRadar?',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancelar'),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.crimson,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Eliminar'),
                    ),
                  ],
                ),
              );
              if (confirm == true) {
                await widget.controller.deleteDevice(d.mac);
              }
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyOverview() {
    final intruders = widget.controller.unknownOnlineDevices;
    final online = widget.controller.onlineDevices;

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            children: [
              Icon(
                intruders.isNotEmpty
                    ? Icons.gpp_bad_rounded
                    : Icons.verified_user_rounded,
                color: intruders.isNotEmpty ? AppTheme.crimson : AppTheme.emerald,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  intruders.isNotEmpty
                      ? '${intruders.length} dispositivo(s) sin autorizar'
                      : 'Red bajo control',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Pulsa cualquier nodo del radar para inspeccionar su IP, MAC, fabricante, hacer ping o escanear puertos.',
            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 16),
          if (intruders.isNotEmpty) ...[
            const Text(
              'ATENCIÓN — DESCONOCIDOS ONLINE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: AppTheme.crimson,
              ),
            ),
            const SizedBox(height: 8),
            for (final d in intruders) _quickTile(d, isIntruder: true),
            const SizedBox(height: 16),
          ],
          Text(
            'ACTIVOS EN RED (${online.length})',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          if (online.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Esperando resultados del escaneo...',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
              ),
            )
          else
            for (final d in online)
              _quickTile(d, isIntruder: !d.isAuthorized),
        ],
      ),
    );
  }

  Widget _quickTile(NetworkDevice d, {required bool isIntruder}) {
    final trailingIcons = <Widget>[];

    if (d.hasStatusAlerts) {
      trailingIcons.add(
        Tooltip(
          message: 'Avisos de estado: ${_statusAlertDetail(d)}',
          child: const Icon(
            Icons.notifications_active_outlined,
            size: 14,
            color: AppTheme.cyan,
          ),
        ),
      );
    }

    if (d.isCritical) {
      trailingIcons.add(
        const Tooltip(
          message: 'Dispositivo crítico (avisa si cae)',
          child: Icon(
            Icons.shield_outlined,
            size: 14,
            color: AppTheme.amber,
          ),
        ),
      );
    }

    if (d.sshMonitorEnabled) {
      final hasUpdates = (d.pendingUpdatesCount ?? 0) > 0;
      final sshTooltip = StringBuffer('SSH: ${d.sshTarget}');
      if (hasUpdates) {
        sshTooltip.write(' • ${d.pendingUpdatesCount} updates pendientes');
      } else if (d.rebootRequired) {
        sshTooltip.write(' • Reinicio requerido');
      } else if (d.pendingUpdatesCount == 0) {
        sshTooltip.write(' • Sistema al día');
      }
      if (d.notifyOnUpdates && !d.muteAlerts) {
        sshTooltip.write(' • Aviso ≥ ${d.updatesAlertThreshold} updates');
      }

      if (hasUpdates || d.rebootRequired) {
        trailingIcons.add(
          Tooltip(
            message: sshTooltip.toString(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
              decoration: BoxDecoration(
                color: AppTheme.amber.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: AppTheme.amber.withValues(alpha: 0.65),
                ),
              ),
              child: Text(
                hasUpdates ? '↑${d.pendingUpdatesCount}' : '↻',
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.amber,
                ),
              ),
            ),
          ),
        );
      } else {
        trailingIcons.add(
          Tooltip(
            message: sshTooltip.toString(),
            child: Icon(
              Icons.terminal_rounded,
              size: 14,
              color: d.pendingUpdatesCount == 0
                  ? AppTheme.emerald
                  : AppTheme.textSecondary,
            ),
          ),
        );
      }
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isIntruder
              ? AppTheme.crimson.withValues(alpha: 0.45)
              : AppTheme.border,
        ),
      ),
      child: ListTile(
        dense: true,
        visualDensity: VisualDensity.compact,
        leading: Icon(
          d.category.icon,
          size: 18,
          color: d.isGateway
              ? AppTheme.cyan
              : (isIntruder ? AppTheme.crimson : AppTheme.emerald),
        ),
        title: Text(
          d.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${d.ip} • ${d.mac}',
          style: const TextStyle(
            fontSize: 11,
            fontFamily: 'monospace',
            color: AppTheme.textSecondary,
          ),
        ),
        trailing: trailingIcons.isEmpty
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (int i = 0; i < trailingIcons.length; i++) ...[
                    if (i > 0) const SizedBox(width: 5),
                    trailingIcons[i],
                  ],
                ],
              ),
        onTap: () => widget.controller.selectDevice(d.mac),
      ),
    );
  }

  Widget _buildSshControlSection(NetworkDevice d) {
    final target = widget.controller.sshMonitor.resolveTarget(d);
    final updates = d.pendingUpdatesCount;
    final hasUpdates = (updates ?? 0) > 0;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: (hasUpdates || d.rebootRequired)
              ? AppTheme.amber.withValues(alpha: 0.55)
              : AppTheme.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.terminal_rounded,
                  size: 16, color: AppTheme.amber),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'CONTROL REMOTO SSH',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: AppTheme.amber,
                  ),
                ),
              ),
              Text(
                ':${d.sshPort}',
                style: const TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            target.isEmpty ? 'Sin destino SSH configurado' : target,
            style: const TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              color: AppTheme.cyan,
            ),
          ),
          const SizedBox(height: 6),
          if (d.sshLastError != null && d.sshLastError!.isNotEmpty)
            Text(
              '⚠ ${d.sshLastError}',
              style: const TextStyle(fontSize: 11.5, color: AppTheme.crimson),
            )
          else if (updates == null)
            const Text(
              'Aún no se han comprobado actualizaciones.',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            )
          else if (updates > 0)
            Text(
              '↑ $updates actualizaciones pendientes${d.securityUpdatesCount > 0 ? " (${d.securityUpdatesCount} de seguridad)" : ""}${d.rebootRequired ? " • Reinicio requerido" : ""}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.amber,
              ),
            )
          else
            Text(
              d.rebootRequired
                  ? '✓ Paquetes al día • Reinicio pendiente'
                  : '✓ Sistema al día (0 actualizaciones pendientes)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: d.rebootRequired ? AppTheme.amber : AppTheme.emerald,
              ),
            ),
          if (d.lastUpdateCheck != null) ...[
            const SizedBox(height: 2),
            Text(
              'Última comprobación: ${_formatDate(d.lastUpdateCheck)}',
              style: const TextStyle(fontSize: 10.5, color: AppTheme.slate),
            ),
          ],
          if (d.notifyOnUpdates && !d.muteAlerts) ...[
            const SizedBox(height: 4),
            Text(
              '🔔 Aviso automático con ≥ ${d.updatesAlertThreshold} updates (${_updatesAlertChannels(d)})',
              style: const TextStyle(fontSize: 11, color: AppTheme.cyan),
            ),
          ],
          if (d.unattendedUpgradesStatus != UnattendedUpgradesStatus.unknown) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(
                  d.unattendedUpgradesStatus == UnattendedUpgradesStatus.enabled
                      ? Icons.verified_rounded
                      : Icons.warning_amber_rounded,
                  size: 14,
                  color: d.unattendedUpgradesStatus ==
                          UnattendedUpgradesStatus.enabled
                      ? AppTheme.emerald
                      : AppTheme.amber,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'unattended-upgrades: ${d.unattendedUpgradesStatus.label}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: d.unattendedUpgradesStatus ==
                              UnattendedUpgradesStatus.enabled
                          ? AppTheme.emerald
                          : AppTheme.amber,
                    ),
                  ),
                ),
                if (d.unattendedUpgradesStatus !=
                        UnattendedUpgradesStatus.enabled &&
                    d.isOnline &&
                    target.isNotEmpty)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.cyan,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 26),
                    ),
                    onPressed: () async {
                      final res = await widget.controller
                          .openUnattendedUpgradesSetup(d);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(res.message)),
                      );
                    },
                    child: Text(
                      d.unattendedUpgradesStatus ==
                              UnattendedUpgradesStatus.notInstalled
                          ? 'Instalar y activar'
                          : 'Activar',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                icon: _sshCheckingUpdates
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Comprobar'),
                onPressed: (!d.isOnline || _sshCheckingUpdates || target.isEmpty)
                    ? null
                    : () => _doCheckUpdates(d),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.amber.withValues(alpha: 0.18),
                  foregroundColor: AppTheme.amber,
                  side:
                      BorderSide(color: AppTheme.amber.withValues(alpha: 0.55)),
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                icon: const Icon(Icons.system_update_alt_rounded, size: 16),
                label: const Text('Actualizar'),
                onPressed: (!d.isOnline || target.isEmpty)
                    ? null
                    : () => showSshUpgradeDialog(
                          context,
                          controller: widget.controller,
                          device: d,
                          onRequestReboot: () =>
                              _confirmAndRunPowerAction(d, isReboot: true),
                        ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.terminal_rounded, size: 16),
                label: const Text('Terminal SSH'),
                onPressed: (!d.isOnline || target.isEmpty)
                    ? null
                    : () async {
                        final res = await widget.controller
                            .openSshTerminal(d, runUpgrade: false);
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(res.message)),
                        );
                      },
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.amber,
                  side: BorderSide(
                    color: AppTheme.amber.withValues(alpha: 0.45),
                  ),
                ),
                icon: _sshPowerLoading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.restart_alt_rounded, size: 16),
                label: const Text('Reiniciar'),
                onPressed: (!d.isOnline || _sshPowerLoading || target.isEmpty)
                    ? null
                    : () => _confirmAndRunPowerAction(d, isReboot: true),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.crimson,
                  side: BorderSide(
                    color: AppTheme.crimson.withValues(alpha: 0.45),
                  ),
                ),
                icon: const Icon(Icons.power_settings_new_rounded, size: 16),
                label: const Text('Apagar'),
                onPressed: (!d.isOnline || _sshPowerLoading || target.isEmpty)
                    ? null
                    : () => _confirmAndRunPowerAction(d, isReboot: false),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRotationSuggestionsCard(NetworkDevice unknown) {
    final suggestions = widget.controller.suggestRotationMatches(unknown);
    if (suggestions.isEmpty) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.amber.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.amber.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 16, color: AppTheme.amber),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  '¿POSIBLE CAMBIO DE MAC?',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: AppTheme.amber,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Según desconexiones recientes y tipo de MAC, podría tratarse de:',
            style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 8),
          for (final s in suggestions)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.bgDark.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: AppTheme.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(s.candidate.category.icon,
                          size: 16, color: AppTheme.cyan),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          s.candidate.displayName,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      _Badge(
                        label: '${s.confidencePercent}%',
                        color: s.confidencePercent >= 70
                            ? AppTheme.emerald
                            : AppTheme.amber,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    s.reasons.join(' • '),
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 7),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.emerald,
                        side: BorderSide(
                          color: AppTheme.emerald.withValues(alpha: 0.5),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                      ),
                      icon: const Icon(Icons.sync_alt_rounded, size: 15),
                      label: const Text(
                        'Sí, es este (actualizar MAC)',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () async {
                        await widget.controller.mergeUnknownIntoAuthorized(
                          unknownMac: unknown.mac,
                          targetAuthorizedMac: s.candidate.mac,
                        );
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'MAC de "${s.candidate.displayName}" actualizada a ${unknown.mac}',
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFingerprintCard(NetworkDevice d, DeviceFingerprint fp) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.bgDark,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.cyan.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.fingerprint_rounded, size: 16, color: AppTheme.cyan),
              SizedBox(width: 6),
              Text(
                'HUELLA DE IDENTIFICACIÓN',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: AppTheme.cyan,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            fp.probableType,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'SO estimado: ${fp.osGuess}',
            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
          if (fp.latencyMs != null)
            Text(
              'Ping: ${fp.latencyMs!.toStringAsFixed(1)} ms${fp.ttl != null ? " • TTL ${fp.ttl}" : ""}',
              style: const TextStyle(
                fontSize: 11.5,
                fontFamily: 'monospace',
                color: AppTheme.emerald,
              ),
            ),
          if (fp.hostname != null && fp.hostname!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Hostname: ${fp.hostname}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontFamily: 'monospace',
                      color: AppTheme.cyan,
                    ),
                  ),
                ),
                if (d.name.trim().isEmpty)
                  TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 26),
                    ),
                    onPressed: () => widget.controller.upsertDevice(
                      d.copyWith(name: fp.hostname!),
                    ),
                    child: const Text('Usar nombre',
                        style: TextStyle(fontSize: 11)),
                  ),
              ],
            ),
          ],
          if (fp.signaturePorts.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: fp.signaturePorts
                  .map((s) => _Badge(label: s, color: AppTheme.emerald))
                  .toList(),
            ),
          ],
          if (fp.mdnsServices.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text(
              'Servicios mDNS / Bonjour:',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 3),
            for (final svc in fp.mdnsServices)
              Text(
                '• $svc',
                style: const TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: AppTheme.textSecondary,
                ),
              ),
          ],
          if (fp.hints.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final hint in fp.hints)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('• ',
                        style: TextStyle(color: AppTheme.amber, fontSize: 12)),
                    Expanded(
                      child: Text(
                        hint,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.amber,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  String _statusAlertBadgeLabel(NetworkDevice d) {
    if (d.notifyOnConnect && d.notifyOnDisconnect) return 'AVISO ON/OFF';
    if (d.notifyOnConnect) return 'AVISO CONEXIÓN';
    return 'AVISO DESCONEXIÓN';
  }

  String _statusAlertDetail(NetworkDevice d) {
    final cfg = widget.controller.config;
    final triggers = <String>[
      if (d.notifyOnConnect) 'Al conectar',
      if (d.notifyOnDisconnect) 'Al desconectar',
    ];
    final channels = <String>[
      if (d.notifyViaTelegram && cfg.telegram.enabled && cfg.telegram.isConfigured)
        'Telegram',
      if (d.notifyViaEmail && cfg.smtp.enabled && cfg.smtp.isConfigured)
        'SMTP',
      if (d.notifyViaDesktop && cfg.desktopNotificationsEnabled) 'Escritorio',
    ];
    final ch = channels.isEmpty ? 'sin canales activos' : channels.join(', ');
    return '${triggers.join(" / ")} ($ch)';
  }

  String _updatesAlertChannels(NetworkDevice d) {
    final cfg = widget.controller.config;
    final channels = <String>[
      if (d.updatesNotifyViaTelegram &&
          cfg.telegram.enabled &&
          cfg.telegram.isConfigured)
        'Telegram',
      if (d.updatesNotifyViaEmail && cfg.smtp.enabled && cfg.smtp.isConfigured)
        'SMTP',
      if (d.updatesNotifyViaDesktop && cfg.desktopNotificationsEnabled)
        'Escritorio',
    ];
    return channels.isEmpty ? 'sin canales activos' : channels.join(', ');
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '—';
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/${dt.year} $h:$min';
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.monospace = false,
    this.onCopy,
  });

  final String label;
  final String value;
  final bool monospace;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: TextStyle(
                fontSize: 12.5,
                fontFamily: monospace ? 'monospace' : null,
                color: AppTheme.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (onCopy != null)
            InkWell(
              onTap: onCopy,
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(
                  Icons.copy_rounded,
                  size: 14,
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
