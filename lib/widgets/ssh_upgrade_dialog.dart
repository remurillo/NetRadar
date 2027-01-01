import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../controllers/radar_controller.dart';
import '../models/device.dart';
import '../services/ssh_monitor_service.dart';
import '../theme/app_theme.dart';

enum _UpgradeStage { loadingPreview, ready, running, finished }

Future<void> showSshUpgradeDialog(
  BuildContext context, {
  required RadarController controller,
  required NetworkDevice device,
  required VoidCallback onRequestReboot,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _SshUpgradeDialog(
      controller: controller,
      device: device,
      onRequestReboot: onRequestReboot,
    ),
  );
}

class _SshUpgradeDialog extends StatefulWidget {
  const _SshUpgradeDialog({
    required this.controller,
    required this.device,
    required this.onRequestReboot,
  });

  final RadarController controller;
  final NetworkDevice device;
  final VoidCallback onRequestReboot;

  @override
  State<_SshUpgradeDialog> createState() => _SshUpgradeDialogState();
}

class _SshUpgradeDialogState extends State<_SshUpgradeDialog> {
  _UpgradeStage _stage = _UpgradeStage.loadingPreview;
  List<String> _packages = const [];
  String? _previewError;

  final List<String> _logLines = [];
  final ScrollController _scrollCtrl = ScrollController();
  SshPowerActionResult? _result;
  SshUpdatesResult? _postCheckResult;
  Timer? _elapsedTimer;
  int _elapsedSeconds = 0;

  String get _target => widget.controller.sshMonitor.resolveTarget(widget.device);

  String get _sudoersCommand {
    final user = _target.contains('@') ? _target.split('@').first : 'tu_usuario';
    return 'echo "$user ALL=(ALL) NOPASSWD: /usr/bin/apt-get update, /usr/bin/apt-get -y upgrade" | sudo tee /etc/sudoers.d/netradar-updates && sudo chmod 440 /etc/sudoers.d/netradar-updates';
  }

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void dispose() {
    _elapsedTimer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPreview() async {
    setState(() {
      _stage = _UpgradeStage.loadingPreview;
      _previewError = null;
    });
    final res = await widget.controller.sshMonitor
        .fetchUpgradablePackages(widget.device);
    if (!mounted) return;
    setState(() {
      _packages = res.packages;
      _previewError = res.error;
      _stage = _UpgradeStage.ready;
    });
  }

  Future<void> _startOneClickUpgrade() async {
    setState(() {
      _stage = _UpgradeStage.running;
      _logLines.clear();
      _logLines.add('▶ Conectando por SSH a $_target...');
      _logLines.add('▶ Ejecutando apt-get update && apt-get -y upgrade...');
      _elapsedSeconds = 0;
      _result = null;
      _postCheckResult = null;
    });

    _elapsedTimer?.cancel();
    _elapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _stage == _UpgradeStage.running) {
        setState(() => _elapsedSeconds++);
      }
    });

    final res = await widget.controller.sshMonitor.runLiveUpgrade(
      widget.device,
      onLine: (line) {
        if (!mounted) return;
        setState(() {
          _logLines.add(line);
          if (_logLines.length > 400) {
            _logLines.removeAt(0);
          }
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollCtrl.hasClients) {
            _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
          }
        });
      },
    );

    _elapsedTimer?.cancel();

    SshUpdatesResult? postCheck;
    if (res.success) {
      if (mounted) {
        setState(() {
          _logLines.add('');
          _logLines.add('✓ Actualización finalizada. Verificando estado final...');
        });
      }
      postCheck = await widget.controller.checkSshUpdatesForDevice(widget.device);
    }

    if (!mounted) return;
    setState(() {
      _result = res;
      _postCheckResult = postCheck;
      _stage = _UpgradeStage.finished;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Icon(
            _stage == _UpgradeStage.finished
                ? (_result?.success == true
                    ? Icons.check_circle_rounded
                    : Icons.warning_amber_rounded)
                : Icons.system_update_alt_rounded,
            color: _stage == _UpgradeStage.finished
                ? (_result?.success == true ? AppTheme.emerald : AppTheme.amber)
                : AppTheme.amber,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Actualizar ${widget.device.displayName}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 16),
                ),
                Text(
                  _target,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    color: AppTheme.cyan,
                  ),
                ),
              ],
            ),
          ),
          if (_stage == _UpgradeStage.running)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.amber.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
                border:
                    Border.all(color: AppTheme.amber.withValues(alpha: 0.5)),
              ),
              child: Text(
                '${_elapsedSeconds}s',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontFamily: 'monospace',
                  color: AppTheme.amber,
                ),
              ),
            ),
        ],
      ),
      content: SizedBox(
        width: 650,
        height: 410,
        child: _buildBody(),
      ),
      actions: _buildActions(),
    );
  }

  Widget _buildBody() {
    switch (_stage) {
      case _UpgradeStage.loadingPreview:
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppTheme.amber),
              SizedBox(height: 14),
              Text(
                'Consultando paquetes pendientes por SSH...',
                style: TextStyle(color: AppTheme.textSecondary),
              ),
            ],
          ),
        );

      case _UpgradeStage.ready:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.bgDark,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  Icon(
                    _packages.isNotEmpty
                        ? Icons.inventory_2_outlined
                        : Icons.verified_rounded,
                    color:
                        _packages.isNotEmpty ? AppTheme.amber : AppTheme.emerald,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _previewError != null
                          ? 'Aviso al consultar lista: $_previewError'
                          : (_packages.isNotEmpty
                              ? '${_packages.length} paquete(s) listos para actualizar en ${widget.device.displayName}'
                              : 'No se listaron paquetes en caché (puedes ejecutar apt-get update igualmente).'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'PAQUETES QUE SE ACTUALIZARÁN',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.bgDark,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.border),
                ),
                child: _packages.isEmpty
                    ? const Center(
                        child: Text(
                          'Sin paquetes pendientes detectados en caché.',
                          style: TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _packages.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, color: AppTheme.border),
                        itemBuilder: (_, i) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 5),
                          child: Text(
                            _packages[i],
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontFamily: 'monospace',
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '«Actualizar en 1 clic» ejecuta apt-get update y upgrade en tiempo real aquí (requiere NOPASSWD). Si prefieres introducir tu clave sudo, usa «Abrir en terminal».',
              style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
            ),
          ],
        );

      case _UpgradeStage.running:
      case _UpgradeStage.finished:
        final needsSudo = _result?.needsPasswordlessSudoHint == true;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_stage == _UpgradeStage.running) ...[
              const LinearProgressIndicator(
                minHeight: 3,
                color: AppTheme.amber,
                backgroundColor: AppTheme.bgDark,
              ),
              const SizedBox(height: 8),
              const Text(
                'Actualizando en tiempo real por SSH (no cierres hasta terminar)...',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.amber,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
            ] else if (_result != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (_result!.success
                          ? AppTheme.emerald
                          : AppTheme.crimson)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: (_result!.success
                            ? AppTheme.emerald
                            : AppTheme.crimson)
                        .withValues(alpha: 0.55),
                  ),
                ),
                child: Text(
                  _result!.success
                      ? '${_result!.message}${_postCheckResult?.rebootRequired == true ? " • El equipo requiere reinicio." : ""}'
                      : _result!.message,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color:
                        _result!.success ? AppTheme.emerald : AppTheme.crimson,
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (needsSudo) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.bgDark,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.amber.withValues(alpha: 0.5),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Para habilitar 1 clic sin contraseña, ejecuta una vez en el equipo remoto:',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            minimumSize: const Size(0, 26),
                          ),
                          icon: const Icon(Icons.copy_rounded, size: 14),
                          label: const Text('Copiar',
                              style: TextStyle(fontSize: 11.5)),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: _sudoersCommand),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Comando sudoers copiado'),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      _sudoersCommand,
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: AppTheme.cyan,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF04070D),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.border),
                ),
                child: ListView.builder(
                  controller: _scrollCtrl,
                  itemCount: _logLines.length,
                  itemBuilder: (_, i) => SelectableText(
                    _logLines[i],
                    style: TextStyle(
                      fontSize: 11.2,
                      fontFamily: 'monospace',
                      height: 1.35,
                      color: _logLines[i].startsWith('✓')
                          ? AppTheme.emerald
                          : (_logLines[i].startsWith('▶')
                              ? AppTheme.cyan
                              : AppTheme.textPrimary),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
    }
  }

  List<Widget> _buildActions() {
    switch (_stage) {
      case _UpgradeStage.loadingPreview:
        return [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
        ];

      case _UpgradeStage.ready:
        return [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.terminal_rounded, size: 16),
            label: const Text('Abrir en terminal'),
            onPressed: () async {
              final res = await widget.controller
                  .openSshTerminal(widget.device, runUpgrade: true);
              if (!mounted) return;
              Navigator.pop(context);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(res.message)),
              );
            },
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.emerald,
              foregroundColor: AppTheme.bgDark,
            ),
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: const Text('Actualizar en 1 clic'),
            onPressed: _startOneClickUpgrade,
          ),
        ];

      case _UpgradeStage.running:
        return [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              'Proceso en curso...',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
          ),
        ];

      case _UpgradeStage.finished:
        return [
          if (_result?.needsPasswordlessSudoHint == true)
            OutlinedButton.icon(
              icon: const Icon(Icons.terminal_rounded, size: 16),
              label: const Text('Abrir en terminal con clave'),
              onPressed: () async {
                final res = await widget.controller
                    .openSshTerminal(widget.device, runUpgrade: true);
                if (!mounted) return;
                Navigator.pop(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(res.message)),
                );
              },
            ),
          if (_postCheckResult?.rebootRequired == true)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.amber,
                side: BorderSide(color: AppTheme.amber.withValues(alpha: 0.5)),
              ),
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('Reiniciar ahora'),
              onPressed: () {
                Navigator.pop(context);
                widget.onRequestReboot();
              },
            ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cerrar'),
          ),
        ];
    }
  }
}
