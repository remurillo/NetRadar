import 'package:material_ui/material_ui.dart';

import '../controllers/radar_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/about_netradar_dialog.dart';
import 'devices_screen.dart';
import 'history_screen.dart';
import 'radar_screen.dart';
import 'settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final RadarController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final intruderCount = ctrl.unknownOnlineDevices.length;

        return Scaffold(
          body: Row(
            children: [
              // Left Navigation Rail
              Container(
                width: 88,
                decoration: const BoxDecoration(
                  color: AppTheme.surface,
                  border: Border(right: BorderSide(color: AppTheme.border)),
                ),
                child: Column(
                  children: [
                    const SizedBox(height: 18),
                    Tooltip(
                      message: 'Acerca de NetRadar v${AboutNetRadarDialog.appVersion}',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => AboutNetRadarDialog.show(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Column(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(13),
                                child: Image.asset(
                                  'assets/icon/net_radar_icon.png',
                                  width: 50,
                                  height: 50,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'NetRadar',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Expanded(
                      child: NavigationRail(
                        backgroundColor: Colors.transparent,
                        selectedIndex: _selectedIndex,
                        onDestinationSelected: (i) =>
                            setState(() => _selectedIndex = i),
                        labelType: NavigationRailLabelType.all,
                        indicatorColor: AppTheme.cyan.withValues(alpha: 0.16),
                        selectedIconTheme:
                            const IconThemeData(color: AppTheme.cyan),
                        selectedLabelTextStyle: const TextStyle(
                          fontFamily: 'Ubuntu',
                          color: AppTheme.cyan,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                        unselectedIconTheme:
                            const IconThemeData(color: AppTheme.textSecondary),
                        unselectedLabelTextStyle: const TextStyle(
                          fontFamily: 'Ubuntu',
                          color: AppTheme.textSecondary,
                          fontSize: 11,
                        ),
                        destinations: [
                          NavigationRailDestination(
                            icon: Badge(
                              isLabelVisible: intruderCount > 0,
                              backgroundColor: AppTheme.crimson,
                              label: Text('$intruderCount'),
                              child: const Icon(Icons.radar_rounded),
                            ),
                            label: const Text('Radar'),
                          ),
                          const NavigationRailDestination(
                            icon: Icon(Icons.devices_rounded),
                            label: Text('Dispositivos'),
                          ),
                          const NavigationRailDestination(
                            icon: Icon(Icons.history_rounded),
                            label: Text('Historial'),
                          ),
                          const NavigationRailDestination(
                            icon: Icon(Icons.tune_rounded),
                            label: Text('Ajustes'),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1, indent: 14, endIndent: 14),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Tooltip(
                        message: 'Acerca de NetRadar y Licencias',
                        child: IconButton(
                          icon: const Icon(
                            Icons.info_outline_rounded,
                            size: 20,
                            color: AppTheme.textSecondary,
                          ),
                          onPressed: () => AboutNetRadarDialog.show(context),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Tooltip(
                        message: 'Salir de NetRadar completamente',
                        child: IconButton(
                          icon: const Icon(
                            Icons.power_settings_new_rounded,
                            size: 20,
                            color: AppTheme.textSecondary,
                          ),
                          onPressed: () => ctrl.quitApplication(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Main content column
              Expanded(
                child: Column(
                  children: [
                    _buildTopStatusBar(ctrl),
                    Expanded(
                      child: IndexedStack(
                        index: _selectedIndex,
                        children: [
                          RadarScreen(controller: ctrl),
                          DevicesScreen(
                            controller: ctrl,
                            onInspectOnRadar: (mac) {
                              ctrl.selectDevice(mac);
                              setState(() => _selectedIndex = 0);
                            },
                          ),
                          HistoryScreen(controller: ctrl),
                          SettingsScreen(controller: ctrl),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopStatusBar(RadarController ctrl) {
    final nextIn = ctrl.timeUntilNextScan;
    final countdownStr = nextIn != null
        ? '${nextIn.inMinutes.toString().padLeft(2, "0")}:${(nextIn.inSeconds % 60).toString().padLeft(2, "0")}'
        : 'Pausado';

    return Container(
      height: 62,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _screenTitle(),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                ctrl.scanStatus,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
          ),
          const Spacer(),

          // Alert channel status pills
          _channelDot(
            'TG',
            active: ctrl.config.telegram.enabled &&
                ctrl.config.telegram.isConfigured,
            tooltip: 'Alertas por Telegram',
          ),
          const SizedBox(width: 6),
          _channelDot(
            'SMTP',
            active: ctrl.config.smtp.enabled && ctrl.config.smtp.isConfigured,
            tooltip: 'Alertas por correo SMTP',
          ),
          const SizedBox(width: 14),

          // Auto-scan countdown toggle
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            icon: Icon(
              ctrl.config.autoScanEnabled
                  ? Icons.timer_outlined
                  : Icons.pause_circle_outline_rounded,
              size: 17,
              color: ctrl.config.autoScanEnabled
                  ? AppTheme.emerald
                  : AppTheme.amber,
            ),
            label: Text(
              ctrl.config.autoScanEnabled ? 'Auto: $countdownStr' : 'Auto: OFF',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            onPressed: ctrl.toggleAutoScan,
          ),
          const SizedBox(width: 10),

          // Manual scan button
          ElevatedButton.icon(
            icon: ctrl.isScanning
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppTheme.bgDark,
                    ),
                  )
                : const Icon(Icons.radar_rounded, size: 18),
            label: Text(ctrl.isScanning ? 'Escaneando...' : 'Escanear ahora'),
            onPressed: ctrl.isScanning
                ? null
                : () => ctrl.runScan(reason: 'Escaneo manual'),
          ),
        ],
      ),
    );
  }

  String _screenTitle() {
    switch (_selectedIndex) {
      case 0:
        return 'Radar de Red Local';
      case 1:
        return 'Dispositivos y Lista Blanca';
      case 2:
        return 'Historial de Eventos';
      case 3:
        return 'Ajustes y Notificaciones';
      default:
        return 'NetRadar';
    }
  }

  Widget _channelDot(
    String label, {
    required bool active,
    required String tooltip,
  }) {
    final color = active ? AppTheme.emerald : AppTheme.slate;
    return Tooltip(
      message: '$tooltip: ${active ? "Activo" : "Inactivo"}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
