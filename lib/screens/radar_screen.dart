import 'package:material_ui/material_ui.dart';

import '../controllers/radar_controller.dart';
import '../models/device.dart';
import '../theme/app_theme.dart';
import '../widgets/device_detail_panel.dart';
import '../widgets/radar_canvas.dart';

enum _RadarQuickFilter {
  all('Todos'),
  online('Solo Online'),
  authorized('Solo Autorizados'),
  intruders('Solo Intrusos'),
  offline('Solo Offline conocidos');

  const _RadarQuickFilter(this.label);
  final String label;
}

class RadarScreen extends StatefulWidget {
  const RadarScreen({super.key, required this.controller});

  final RadarController controller;

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  _RadarQuickFilter _filter = _RadarQuickFilter.all;

  void _toggleFilter(_RadarQuickFilter target) {
    setState(() {
      _filter = (_filter == target) ? _RadarQuickFilter.all : target;
    });
  }

  List<NetworkDevice> _filteredRadarDevices() {
    final all = widget.controller.devices;
    switch (_filter) {
      case _RadarQuickFilter.all:
        return all;
      case _RadarQuickFilter.online:
        return all.where((d) => d.isOnline).toList();
      case _RadarQuickFilter.authorized:
        return all.where((d) => d.isAuthorized).toList();
      case _RadarQuickFilter.intruders:
        return all.where((d) => d.isOnline && !d.isAuthorized).toList();
      case _RadarQuickFilter.offline:
        return all.where((d) => d.isAuthorized && !d.isOnline).toList();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final onlineCount = ctrl.onlineDevices.length;
    final authCount = ctrl.authorizedDevices.length;
    final intruderCount = ctrl.unknownOnlineDevices.length;
    final offlineAuthCount =
        ctrl.authorizedDevices.where((d) => !d.isOnline).length;
    final subnet = ctrl.interfaceInfo?.subnetCidr ?? '192.168.1.0/24';

    final radarDevices = _filteredRadarDevices();
    final showOfflineEffective = _filter == _RadarQuickFilter.offline ||
            _filter == _RadarQuickFilter.authorized
        ? true
        : (_filter == _RadarQuickFilter.online ||
                _filter == _RadarQuickFilter.intruders
            ? false
            : ctrl.config.showOfflineOnRadar);

    final subnetBadge = _filter == _RadarQuickFilter.all
        ? '${ctrl.interfaceInfo?.interfaceName ?? "LAN"} • $subnet'
        : '${ctrl.interfaceInfo?.interfaceName ?? "LAN"} • $subnet • ${_filter.label}';

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Top Interactive KPI Row + Radar controls
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    _KpiPill(
                      icon: Icons.wifi_rounded,
                      label: 'Online',
                      value: '$onlineCount',
                      color: AppTheme.cyan,
                      selected: _filter == _RadarQuickFilter.online,
                      onTap: () => _toggleFilter(_RadarQuickFilter.online),
                    ),
                    _KpiPill(
                      icon: Icons.verified_user_rounded,
                      label: 'Autorizados',
                      value: '$authCount',
                      color: AppTheme.emerald,
                      selected: _filter == _RadarQuickFilter.authorized,
                      onTap: () => _toggleFilter(_RadarQuickFilter.authorized),
                    ),
                    _KpiPill(
                      icon: Icons.gpp_bad_rounded,
                      label: 'Intrusos activos',
                      value: '$intruderCount',
                      color:
                          intruderCount > 0 ? AppTheme.crimson : AppTheme.slate,
                      highlight: intruderCount > 0,
                      selected: _filter == _RadarQuickFilter.intruders,
                      onTap: () => _toggleFilter(_RadarQuickFilter.intruders),
                    ),
                    _KpiPill(
                      icon: Icons.wifi_off_rounded,
                      label: 'Offline conocidos',
                      value: '$offlineAuthCount',
                      color: AppTheme.slate,
                      selected: _filter == _RadarQuickFilter.offline,
                      onTap: () => _toggleFilter(_RadarQuickFilter.offline),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (_filter != _RadarQuickFilter.all) ...[
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    foregroundColor: AppTheme.cyan,
                    side: BorderSide(
                      color: AppTheme.cyan.withValues(alpha: 0.5),
                    ),
                  ),
                  icon: const Icon(Icons.filter_alt_off_rounded, size: 16),
                  label: const Text('Ver todos', style: TextStyle(fontSize: 12.5)),
                  onPressed: () =>
                      setState(() => _filter = _RadarQuickFilter.all),
                ),
                const SizedBox(width: 8),
              ],
              FilterChip(
                label: const Text('Mostrar offline'),
                selected: showOfflineEffective,
                onSelected: _filter == _RadarQuickFilter.all
                    ? (v) => ctrl.updateConfig(
                          ctrl.config.copyWith(showOfflineOnRadar: v),
                        )
                    : null,
                selectedColor: AppTheme.cyan.withValues(alpha: 0.2),
                checkmarkColor: AppTheme.cyan,
                side: const BorderSide(color: AppTheme.border),
              ),
            ],
          ),

          if (ctrl.lastWarning != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.amber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border:
                    Border.all(color: AppTheme.amber.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded,
                      size: 16, color: AppTheme.amber),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      ctrl.lastWarning!,
                      style:
                          const TextStyle(fontSize: 12, color: AppTheme.amber),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),

          // Main split: Interactive Radar (left) + Device Inspector (right)
          Expanded(
            child: Row(
              children: [
                Expanded(
                  flex: 7,
                  child: RadarCanvas(
                    devices: radarDevices,
                    isScanning: ctrl.isScanning,
                    scanProgress: ctrl.scanProgress,
                    scanStatus: ctrl.scanStatus,
                    showOffline: showOfflineEffective,
                    subnetLabel: subnetBadge,
                    selectedMac: ctrl.selectedMac,
                    recentlyConnectedMacs: ctrl.recentlyConnectedMacs,
                    onSelectDevice: (d) => ctrl.selectDevice(d?.mac),
                  ),
                ),
                const SizedBox(width: 14),
                SizedBox(
                  width: 360,
                  child: DeviceDetailPanel(
                    controller: ctrl,
                    device: ctrl.selectedDevice,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiPill extends StatelessWidget {
  const _KpiPill({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.onTap,
    this.highlight = false,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final VoidCallback onTap;
  final bool highlight;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final activeAccent = selected ? (color == AppTheme.slate ? AppTheme.cyan : color) : color;

    return Tooltip(
      message: selected
          ? 'Pulsa de nuevo para mostrar todos en el radar'
          : 'Filtrar radar: $label',
      waitDuration: const Duration(milliseconds: 400),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: selected
                  ? activeAccent.withValues(alpha: 0.20)
                  : (highlight
                      ? color.withValues(alpha: 0.14)
                      : AppTheme.surface),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? activeAccent
                    : (highlight
                        ? color.withValues(alpha: 0.65)
                        : AppTheme.border),
                width: selected ? 1.8 : 1.0,
              ),
              boxShadow: [
                if (selected)
                  BoxShadow(
                    color: activeAccent.withValues(alpha: 0.28),
                    blurRadius: 10,
                  ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 18, color: activeAccent),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      value,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: (selected || highlight)
                            ? activeAccent
                            : AppTheme.textPrimary,
                      ),
                    ),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        color: selected
                            ? AppTheme.textPrimary
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.filter_alt_rounded, size: 14, color: activeAccent),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
