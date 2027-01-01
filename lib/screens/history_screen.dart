import 'package:material_ui/material_ui.dart';

import '../controllers/radar_controller.dart';
import '../models/history_event.dart';
import '../theme/app_theme.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.controller});

  final RadarController controller;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  EventType? _selectedType;

  @override
  Widget build(BuildContext context) {
    final events = widget.controller.history.where((e) {
      if (_selectedType == null) return true;
      return e.type == _selectedType;
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text('Todos (${widget.controller.history.length})'),
                      selected: _selectedType == null,
                      onSelected: (_) => setState(() => _selectedType = null),
                    ),
                    ChoiceChip(
                      label: const Text('Intrusos'),
                      selected: _selectedType == EventType.intruderDetected,
                      onSelected: (_) => setState(
                        () => _selectedType = EventType.intruderDetected,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Conexiones'),
                      selected: _selectedType == EventType.deviceOnline,
                      onSelected: (_) => setState(
                        () => _selectedType = EventType.deviceOnline,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Desconexiones'),
                      selected: _selectedType == EventType.deviceOffline,
                      onSelected: (_) => setState(
                        () => _selectedType = EventType.deviceOffline,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Alertas'),
                      selected: _selectedType == EventType.alertSent,
                      onSelected: (_) => setState(
                        () => _selectedType = EventType.alertSent,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('Limpiar historial'),
                onPressed: widget.controller.history.isEmpty
                    ? null
                    : () => widget.controller.clearHistory(),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: events.isEmpty
                ? Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.history_rounded,
                            size: 46, color: AppTheme.slate),
                        SizedBox(height: 10),
                        Text(
                          'Todavía no hay eventos registrados',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'Aquí verás las conexiones, desconexiones, intrusos y alertas enviadas.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: events.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final e = events[index];
                      final color = _eventColor(e.type);
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(e.type.icon, color: color, size: 19),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    e.title,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    e.details,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              _formatTimestamp(e.timestamp),
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontFamily: 'monospace',
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Color _eventColor(EventType type) {
    switch (type) {
      case EventType.intruderDetected:
      case EventType.criticalOffline:
      case EventType.alertError:
        return AppTheme.crimson;
      case EventType.deviceOnline:
      case EventType.alertSent:
        return AppTheme.emerald;
      case EventType.ipChanged:
        return AppTheme.amber;
      case EventType.deviceOffline:
        return AppTheme.slate;
      case EventType.system:
        return AppTheme.cyan;
    }
  }

  String _formatTimestamp(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$d/$m/${dt.year} $h:$min:$s';
  }
}
