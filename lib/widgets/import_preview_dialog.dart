import 'package:material_ui/material_ui.dart';

import '../services/import_export_service.dart';
import '../theme/app_theme.dart';

class ImportDecision {
  const ImportDecision({required this.replaceExisting});
  final bool replaceExisting;
}

Future<ImportDecision?> showImportPreviewDialog(
  BuildContext context, {
  required ImportParseResult result,
  required String fileName,
}) {
  return showDialog<ImportDecision>(
    context: context,
    builder: (ctx) => _ImportPreviewDialog(result: result, fileName: fileName),
  );
}

class _ImportPreviewDialog extends StatefulWidget {
  const _ImportPreviewDialog({
    required this.result,
    required this.fileName,
  });

  final ImportParseResult result;
  final String fileName;

  @override
  State<_ImportPreviewDialog> createState() => _ImportPreviewDialogState();
}

class _ImportPreviewDialogState extends State<_ImportPreviewDialog> {
  bool _replaceExisting = false;

  @override
  Widget build(BuildContext context) {
    final devices = widget.result.devices;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.file_upload_rounded, color: AppTheme.cyan),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Importar dispositivos (${devices.length})',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 620,
        height: 430,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.bgDark,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  const Icon(Icons.description_outlined,
                      size: 18, color: AppTheme.cyan),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${widget.fileName}  •  Formato detectado: ${widget.result.format.label}',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
            if (widget.result.warnings.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.amber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: AppTheme.amber.withValues(alpha: 0.4)),
                ),
                child: Text(
                  widget.result.warnings.take(3).join('\n'),
                  style: const TextStyle(fontSize: 11.5, color: AppTheme.amber),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: devices.isEmpty
                  ? const Center(
                      child: Text(
                        'No se detectaron dispositivos válidos.',
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    )
                  : ListView.separated(
                      itemCount: devices.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final d = devices[index];
                        return ListTile(
                          dense: true,
                          leading: Icon(d.category.icon,
                              size: 18, color: AppTheme.emerald),
                          title: Text(
                            d.displayName,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '${d.mac}${d.ip.isNotEmpty ? "  •  ${d.ip}" : ""}  •  ${d.vendor}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontFamily: 'monospace',
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          trailing: Text(
                            d.category.label,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.cyan,
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 10),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Reemplazar lista actual de autorizados',
                style: TextStyle(fontSize: 13),
              ),
              subtitle: const Text(
                'Si está desmarcado, se combinarán y actualizarán por dirección MAC.',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
              ),
              value: _replaceExisting,
              onChanged: (v) => setState(() => _replaceExisting = v ?? false),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        ElevatedButton.icon(
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text('Importar ${devices.length} dispositivos'),
          onPressed: devices.isEmpty
              ? null
              : () => Navigator.pop(
                    context,
                    ImportDecision(replaceExisting: _replaceExisting),
                  ),
        ),
      ],
    );
  }
}
