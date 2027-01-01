import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../controllers/radar_controller.dart';
import '../models/device.dart';
import '../theme/app_theme.dart';
import '../widgets/device_form_dialog.dart';
import '../widgets/import_preview_dialog.dart';

enum _DeviceFilter { all, online, intruders, authorized, offline }

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({
    super.key,
    required this.controller,
    required this.onInspectOnRadar,
  });

  final RadarController controller;
  final ValueChanged<String> onInspectOnRadar;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  _DeviceFilter _filter = _DeviceFilter.all;
  DeviceCategory? _categoryFilter;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<NetworkDevice> _filteredDevices() {
    final q = _searchCtrl.text.trim().toLowerCase();
    return widget.controller.devices.where((d) {
      switch (_filter) {
        case _DeviceFilter.all:
          break;
        case _DeviceFilter.online:
          if (!d.isOnline) return false;
        case _DeviceFilter.intruders:
          if (d.isAuthorized) return false;
        case _DeviceFilter.authorized:
          if (!d.isAuthorized) return false;
        case _DeviceFilter.offline:
          if (d.isOnline) return false;
      }

      if (_categoryFilter != null && d.category != _categoryFilter) {
        return false;
      }

      if (q.isEmpty) return true;
      return d.displayName.toLowerCase().contains(q) ||
          d.mac.toLowerCase().contains(q) ||
          d.ip.toLowerCase().contains(q) ||
          d.vendor.toLowerCase().contains(q) ||
          d.notes.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> _handleImport() async {
    try {
      const anyGroup = XTypeGroup(
        label: 'JSON, CSV o fichero de red',
        extensions: ['json', 'csv', 'txt', ''],
      );
      final file = await openFile(acceptedTypeGroups: const [anyGroup]);
      if (file == null || !mounted) return;

      final parsed = await widget.controller.importExport.parseFile(file.path);
      if (!mounted) return;

      final decision = await showImportPreviewDialog(
        context,
        result: parsed,
        fileName: file.name,
      );
      if (decision == null || !mounted) return;

      final count = await widget.controller.applyImportedDevices(
        parsed.devices,
        replaceExistingAuthorized: decision.replaceExisting,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Se importaron $count dispositivos correctamente.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al importar: $e')),
      );
    }
  }

  Future<void> _handleExport({
    required bool asCsv,
    required bool authorizedOnly,
  }) async {
    try {
      final list = authorizedOnly
          ? widget.controller.authorizedDevices
          : widget.controller.devices;

      if (list.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No hay dispositivos para exportar.')),
        );
        return;
      }

      final ext = asCsv ? 'csv' : 'json';
      final suggestedName = authorizedOnly
          ? 'netradar_autorizados.$ext'
          : 'netradar_todos.$ext';

      final location = await getSaveLocation(
        suggestedName: suggestedName,
        acceptedTypeGroups: [
          XTypeGroup(
            label: asCsv ? 'Archivo CSV' : 'Archivo JSON',
            extensions: [ext],
          ),
        ],
      );
      if (location == null || !mounted) return;

      final content = asCsv
          ? widget.controller.importExport.exportToCsv(list)
          : widget.controller.importExport.exportToJson(list);
      await widget.controller.importExport.writeStringToFile(
        location.path,
        content,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exportados ${list.length} dispositivos a ${location.path}'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al exportar: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredDevices();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Top toolbar: Search + Add + Import + Export
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    hintText: 'Buscar por nombre, IP, MAC, fabricante o notas...',
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 17),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() {});
                            },
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<DeviceCategory?>(
                  initialValue: _categoryFilter,
                  decoration: const InputDecoration(
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  hint: const Text('Todas las categorías',
                      style: TextStyle(fontSize: 13)),
                  items: [
                    const DropdownMenuItem<DeviceCategory?>(
                      value: null,
                      child: Text('Todas las categorías',
                          style: TextStyle(fontSize: 13)),
                    ),
                    ...DeviceCategory.values.map(
                      (c) => DropdownMenuItem<DeviceCategory?>(
                        value: c,
                        child: Row(
                          children: [
                            Icon(c.icon, size: 16, color: AppTheme.cyan),
                            const SizedBox(width: 8),
                            Text(c.label, style: const TextStyle(fontSize: 13)),
                          ],
                        ),
                      ),
                    ),
                  ],
                  onChanged: (v) => setState(() => _categoryFilter = v),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                icon: const Icon(Icons.file_upload_outlined, size: 18),
                label: const Text('Importar'),
                onPressed: _handleImport,
              ),
              const SizedBox(width: 8),
              PopupMenuButton<String>(
                tooltip: 'Exportar dispositivos',
                onSelected: (value) {
                  if (value == 'auth_json') {
                    _handleExport(asCsv: false, authorizedOnly: true);
                  } else if (value == 'auth_csv') {
                    _handleExport(asCsv: true, authorizedOnly: true);
                  } else if (value == 'all_json') {
                    _handleExport(asCsv: false, authorizedOnly: false);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'auth_json',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.data_object_rounded, size: 18),
                      title: Text('Exportar autorizados (JSON)'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'auth_csv',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.table_chart_outlined, size: 18),
                      title: Text('Exportar autorizados (CSV)'),
                    ),
                  ),
                  PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'all_json',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.download_rounded, size: 18),
                      title: Text('Exportar todos los registros (JSON)'),
                    ),
                  ),
                ],
                child: IgnorePointer(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.file_download_outlined, size: 18),
                    label: const Text('Exportar'),
                    onPressed: () {},
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                icon: const Icon(Icons.add_rounded, size: 19),
                label: const Text('Añadir'),
                onPressed: () async {
                  final created = await showDeviceFormDialog(
                    context,
                    config: widget.controller.config,
                  );
                  if (created != null) {
                    await widget.controller.upsertDevice(created);
                  }
                },
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Filter pills
          Row(
            children: [
              Wrap(
                spacing: 8,
                children: [
                  _filterChip(
                    _DeviceFilter.all,
                    'Todos (${widget.controller.devices.length})',
                  ),
                  _filterChip(
                    _DeviceFilter.online,
                    'Conectados (${widget.controller.onlineDevices.length})',
                  ),
                  _filterChip(
                    _DeviceFilter.intruders,
                    'No autorizados (${widget.controller.unknownAllDevices.length})',
                    danger: widget.controller.unknownOnlineDevices.isNotEmpty,
                  ),
                  _filterChip(
                    _DeviceFilter.authorized,
                    'Autorizados (${widget.controller.authorizedDevices.length})',
                  ),
                  _filterChip(
                    _DeviceFilter.offline,
                    'Offline (${widget.controller.devices.where((d) => !d.isOnline).length})',
                  ),
                ],
              ),
              const Spacer(),
              Text(
                'Mostrando ${filtered.length}',
                style:
                    const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Devices List
          Expanded(
            child: filtered.isEmpty
                ? Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.devices_other_rounded,
                            size: 46, color: AppTheme.slate),
                        const SizedBox(height: 12),
                        const Text(
                          'No hay dispositivos que coincidan con este filtro',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Puedes importar tu lista (JSON, CSV o fichero original) o añadir dispositivos manualmente.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.file_upload_outlined, size: 18),
                          label: const Text('Importar lista de dispositivos'),
                          onPressed: _handleImport,
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) => _deviceCard(filtered[index]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(_DeviceFilter target, String label, {bool danger = false}) {
    final selected = _filter == target;
    final color = danger ? AppTheme.crimson : AppTheme.cyan;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _filter = target),
      selectedColor: color.withValues(alpha: 0.2),
      labelStyle: TextStyle(
        fontSize: 12.5,
        color: selected ? color : AppTheme.textSecondary,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
      ),
      side: BorderSide(
        color: selected ? color.withValues(alpha: 0.6) : AppTheme.border,
      ),
    );
  }

  Widget _deviceCard(NetworkDevice d) {
    final isIntruder = d.isOnline && !d.isAuthorized;
    final accent = d.isGateway
        ? AppTheme.cyan
        : (isIntruder
            ? AppTheme.crimson
            : (d.isOnline ? AppTheme.emerald : AppTheme.slate));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isIntruder
              ? AppTheme.crimson.withValues(alpha: 0.5)
              : AppTheme.border,
        ),
      ),
      child: Row(
        children: [
          // Icon & live status indicator
          Stack(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(d.category.icon, color: accent, size: 20),
              ),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: d.isOnline ? AppTheme.emerald : AppTheme.slate,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.surface, width: 2),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 14),

          // Name + notes + badges
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        d.displayName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (!d.isAuthorized)
                      _smallTag('NO AUTORIZADO', AppTheme.crimson)
                    else
                      _smallTag('AUTORIZADO', AppTheme.emerald),
                    if (d.isRandomizedMac) ...[
                      const SizedBox(width: 6),
                      _smallTag('MAC PRIVADA', AppTheme.amber),
                    ],
                    if (d.isCritical) ...[
                      const SizedBox(width: 6),
                      _smallTag('CRÍTICO', AppTheme.amber),
                    ],
                    if (d.hasStatusAlerts) ...[
                      const SizedBox(width: 6),
                      _smallTag('AVISO ESTADO', AppTheme.cyan),
                    ],
                    if (d.hasPendingUpdatesBadge) ...[
                      const SizedBox(width: 6),
                      _smallTag(
                        (d.pendingUpdatesCount ?? 0) > 0
                            ? '↑ ${d.pendingUpdatesCount} UPDATES'
                            : 'REINICIO REQ.',
                        AppTheme.amber,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${d.category.label} • ${d.vendor}${d.notes.isNotEmpty ? " • ${d.notes}" : ""}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),

          // IP & MAC
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: d.ip.isEmpty
                      ? null
                      : () {
                          Clipboard.setData(ClipboardData(text: d.ip));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('IP copiada: ${d.ip}')),
                          );
                        },
                  child: Text(
                    d.ip.isEmpty ? 'Sin IP asignada' : d.ip,
                    style: TextStyle(
                      fontSize: 13,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                      color: d.isOnline ? AppTheme.cyan : AppTheme.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: d.mac));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('MAC copiada: ${d.mac}')),
                    );
                  },
                  child: Text(
                    d.mac,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Actions
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!d.isAuthorized)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: AppTheme.emerald),
                  icon: const Icon(Icons.verified_user_rounded, size: 17),
                  label: const Text('Autorizar'),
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
              IconButton(
                tooltip: 'Ver en radar',
                icon: const Icon(Icons.radar_rounded, size: 18),
                onPressed: () => widget.onInspectOnRadar(d.mac),
              ),
              IconButton(
                tooltip: 'Editar',
                icon: const Icon(Icons.edit_outlined, size: 18),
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
              IconButton(
                tooltip: 'Eliminar',
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: AppTheme.crimson,
                ),
                onPressed: () => widget.controller.deleteDevice(d.mac),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _smallTag(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
