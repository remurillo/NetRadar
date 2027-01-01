import 'dart:convert';
import 'dart:io';

import '../models/device.dart';
import 'oui_lookup.dart';

enum ImportFormat {
  netRadarJson('JSON NetRadar'),
  csv('CSV'),
  legacyFichero('Formato fichero (script original)');

  const ImportFormat(this.label);
  final String label;
}

class ImportParseResult {
  const ImportParseResult({
    required this.devices,
    required this.format,
    this.warnings = const [],
  });

  final List<NetworkDevice> devices;
  final ImportFormat format;
  final List<String> warnings;
}

class ImportExportService {
  ImportExportService();

  String exportToJson(List<NetworkDevice> devices) {
    final payload = {
      'format': 'netradar_devices_v1',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'count': devices.length,
      'devices': devices.map((d) => d.toJson(includeTransient: false)).toList(),
    };
    const encoder = JsonEncoder.withIndent('  ');
    return encoder.convert(payload);
  }

  String exportToCsv(List<NetworkDevice> devices) {
    final buffer = StringBuffer();
    buffer.writeln('mac,name,ip,vendor,category,isAuthorized,isCritical,notes');
    for (final d in devices) {
      buffer.writeln([
        _csvEscape(d.mac),
        _csvEscape(d.name),
        _csvEscape(d.ip),
        _csvEscape(d.vendor),
        _csvEscape(d.category.id),
        d.isAuthorized ? 'true' : 'false',
        d.isCritical ? 'true' : 'false',
        _csvEscape(d.notes),
      ].join(','));
    }
    return buffer.toString();
  }

  Future<void> writeStringToFile(String path, String content) async {
    final file = File(path);
    await file.writeAsString(content);
  }

  Future<ImportParseResult> parseFile(String path) async {
    final content = await File(path).readAsString();
    return parseContent(content, fileName: path.split('/').last);
  }

  ImportParseResult parseContent(String content, {String fileName = ''}) {
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      return const ImportParseResult(
        devices: [],
        format: ImportFormat.netRadarJson,
        warnings: ['El archivo está vacío.'],
      );
    }

    // 1. Try JSON
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        final list = decoded is List
            ? decoded
            : (decoded is Map<String, dynamic> && decoded['devices'] is List)
                ? decoded['devices'] as List
                : null;
        if (list != null) {
          final parsed = <NetworkDevice>[];
          final warnings = <String>[];
          for (final item in list) {
            if (item is! Map<String, dynamic>) continue;
            final rawMac = (item['mac'] ?? '').toString();
            final mac = NetworkDevice.normalizeMac(rawMac);
            if (!NetworkDevice.isValidMac(mac)) {
              warnings.add('MAC inválida omitida: $rawMac');
              continue;
            }
            final base = NetworkDevice.fromJson({...item, 'mac': mac});
            final vendor = (base.vendor.isEmpty || base.vendor == 'Unknown')
                ? OuiLookup.lookup(mac)
                : base.vendor;
            parsed.add(
              base.copyWith(
                mac: mac,
                vendor: vendor,
                isAuthorized: item.containsKey('isAuthorized')
                    ? item['isAuthorized'] == true
                    : true,
              ),
            );
          }
          return ImportParseResult(
            devices: _deduplicateByMac(parsed),
            format: ImportFormat.netRadarJson,
            warnings: warnings,
          );
        }
      } catch (_) {
        // Fall through to CSV / legacy parser
      }
    }

    // 2. Try CSV (explicit extension or header containing mac,)
    final firstLine = trimmed.split('\n').first.toLowerCase();
    if (fileName.toLowerCase().endsWith('.csv') ||
        (firstLine.contains('mac') && firstLine.contains(','))) {
      return _parseCsv(trimmed);
    }

    // 3. Parse legacy `fichero` format (supports comments, # CATEGORY #, ✅ IP => MAC (Vendor) Name)
    return _parseLegacyFichero(trimmed);
  }

  ImportParseResult _parseCsv(String content) {
    final lines = const LineSplitter().convert(content);
    final devices = <NetworkDevice>[];
    final warnings = <String>[];
    int startIdx = 0;

    if (lines.isNotEmpty && lines.first.toLowerCase().contains('mac')) {
      startIdx = 1;
    }

    for (int i = startIdx; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final cols = _splitCsvLine(line);
      if (cols.isEmpty) continue;

      final mac = NetworkDevice.normalizeMac(cols[0]);
      if (!NetworkDevice.isValidMac(mac)) {
        warnings.add('Línea ${i + 1}: MAC inválida (${cols[0]})');
        continue;
      }

      final name = cols.length > 1 ? cols[1].trim() : '';
      final ip = cols.length > 2 ? cols[2].trim() : '';
      final rawVendor = cols.length > 3 ? cols[3].trim() : '';
      final category = cols.length > 4
          ? DeviceCategory.fromId(cols[4].trim())
          : DeviceCategory.unknown;
      final isAuth =
          cols.length > 5 ? cols[5].trim().toLowerCase() != 'false' : true;
      final isCrit =
          cols.length > 6 ? cols[6].trim().toLowerCase() == 'true' : false;
      final notes = cols.length > 7 ? cols[7].trim() : '';

      devices.add(
        NetworkDevice(
          mac: mac,
          name: name.isNotEmpty ? name : 'Dispositivo $mac',
          ip: ip,
          vendor: rawVendor.isNotEmpty ? rawVendor : OuiLookup.lookup(mac),
          category: category,
          isAuthorized: isAuth,
          isCritical: isCrit,
          notes: notes,
        ),
      );
    }

    return ImportParseResult(
      devices: _deduplicateByMac(devices),
      format: ImportFormat.csv,
      warnings: warnings,
    );
  }

  ImportParseResult _parseLegacyFichero(String content) {
    final lines = const LineSplitter().convert(content);
    final devices = <NetworkDevice>[];
    final warnings = <String>[];
    DeviceCategory currentCategory = DeviceCategory.unknown;
    String currentSectionNote = '';

    final macRegex = RegExp(r'([0-9A-Fa-f]{2}(?:[:-][0-9A-Fa-f]{2}){5})');
    final ipRegex = RegExp(r'\b(\d{1,3}(?:\.\d{1,3}){3})\b');

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#')) {
        final header = line.replaceAll('#', '').trim();
        final detectedCat = _inferCategoryFromHeader(header);
        if (detectedCat != null) {
          currentCategory = detectedCat;
          currentSectionNote = header;
        }
        continue;
      }

      final macMatch = macRegex.firstMatch(line);
      if (macMatch == null) continue;

      final mac = NetworkDevice.normalizeMac(macMatch.group(1)!);
      final ipMatch = ipRegex.firstMatch(line);
      final ip = ipMatch?.group(1) ?? '';
      final isGateway = line.toLowerCase().contains('_gateway');

      // Everything after the MAC address contains optional "(Vendor)" + device name
      final afterMac = line.substring(macMatch.end).trim();
      String vendor = '';
      String name = afterMac;

      // Handle "(Vendor)" or even unclosed "(Shenzhen Baichuan\tName" found in manual files
      final closedParen = RegExp(r'^\(([^)]+)\)\s*(.*)$').firstMatch(afterMac);
      if (closedParen != null) {
        vendor = closedParen.group(1)!.trim();
        name = closedParen.group(2)!.trim();
      } else if (afterMac.startsWith('(')) {
        final tabSplit = afterMac.substring(1).split(RegExp(r'\t+|\s{2,}'));
        if (tabSplit.length >= 2) {
          vendor = tabSplit.first.replaceAll(')', '').trim();
          name = tabSplit.sublist(1).join(' ').trim();
        }
      }

      if (vendor.isEmpty || vendor.toLowerCase() == 'unknown') {
        vendor = OuiLookup.lookup(mac);
      }

      if (name.isEmpty) {
        if (isGateway) {
          name = 'Router Principal (_gateway)';
        } else if (vendor != 'Desconocido') {
          name = vendor;
        } else {
          name = ip.isNotEmpty ? 'Dispositivo $ip' : mac;
        }
      }

      devices.add(
        NetworkDevice(
          mac: mac,
          name: name,
          ip: ip,
          vendor: vendor,
          category: isGateway ? DeviceCategory.router : currentCategory,
          isAuthorized: true,
          isGateway: isGateway,
          isCritical: isGateway || currentCategory == DeviceCategory.camera,
          notes: currentSectionNote,
        ),
      );
    }

    if (devices.isEmpty) {
      warnings.add('No se encontraron direcciones MAC válidas en el archivo.');
    }

    return ImportParseResult(
      devices: _deduplicateByMac(devices),
      format: ImportFormat.legacyFichero,
      warnings: warnings,
    );
  }

  DeviceCategory? _inferCategoryFromHeader(String header) {
    final h = header.toLowerCase();
    if (h.contains('router') || h.contains('red') || h.contains('gateway')) {
      return DeviceCategory.router;
    }
    if (h.contains('camara') || h.contains('cámara')) {
      return DeviceCategory.camera;
    }
    if (h.contains('bombilla') || h.contains('luz') || h.contains('ilumin')) {
      return DeviceCategory.bulb;
    }
    if (h.contains('pc') || h.contains('portatil') || h.contains('portátil') || h.contains('ordenador')) {
      return DeviceCategory.computer;
    }
    if (h.contains('tv') || h.contains('chromecast') || h.contains('stream')) {
      return DeviceCategory.tv;
    }
    if (h.contains('movil') || h.contains('móvil') || h.contains('phone') || h.contains('teléfono')) {
      return DeviceCategory.phone;
    }
    if (h.contains('tablet') || h.contains('ipad')) {
      return DeviceCategory.tablet;
    }
    if (h.contains('alexa') || h.contains('altavoz') || h.contains('speaker') || h.contains('echo')) {
      return DeviceCategory.speaker;
    }
    if (h.contains('robot') || h.contains('calefac') || h.contains('voip') || h.contains('iot') || h.contains('domot')) {
      return DeviceCategory.iot;
    }
    if (h.contains('server') || h.contains('servidor') || h.contains('nas')) {
      return DeviceCategory.server;
    }
    if (h.contains('impresora') || h.contains('printer')) {
      return DeviceCategory.printer;
    }
    return null;
  }

  List<NetworkDevice> _deduplicateByMac(List<NetworkDevice> input) {
    final map = <String, NetworkDevice>{};
    for (final d in input) {
      map[d.mac] = d;
    }
    return map.values.toList();
  }

  String _csvEscape(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  List<String> _splitCsvLine(String line) {
    final result = <String>[];
    final current = StringBuffer();
    bool inQuotes = false;

    for (int i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        result.add(current.toString());
        current.clear();
      } else {
        current.write(ch);
      }
    }
    result.add(current.toString());
    return result;
  }
}
