import 'package:flutter_test/flutter_test.dart';
import 'package:net_radar/controllers/radar_controller.dart';
import 'package:net_radar/models/device.dart';
import 'package:net_radar/models/history_event.dart';
import 'package:net_radar/services/import_export_service.dart';
import 'package:net_radar/services/network_scanner.dart';
import 'package:net_radar/services/oui_lookup.dart';
import 'package:net_radar/services/ssh_monitor_service.dart';

void main() {
  final service = ImportExportService();

  test('Normalizes and validates MAC addresses and detects private MACs', () {
    expect(NetworkDevice.normalizeMac('aa-bb-cc-dd-ee-ff'), 'AA:BB:CC:DD:EE:FF');
    expect(NetworkDevice.isValidMac('AA:BB:CC:DD:EE:FF'), isTrue);
    expect(NetworkDevice.isValidMac('invalid'), isFalse);

    // Bit 1 of first byte set -> Locally Administered / Private MAC
    expect(OuiLookup.isRandomizedMac('02:11:22:33:44:55'), isTrue);
    expect(OuiLookup.isRandomizedMac('00:11:22:33:44:55'), isFalse);
  });

  test('Exports and re-imports NetRadar JSON and CSV cleanly', () {
    final devices = [
      const NetworkDevice(
        mac: '00:11:22:33:44:55',
        name: 'Router Laboratorio',
        ip: '192.168.10.1',
        vendor: 'TestVendor',
        category: DeviceCategory.router,
        isAuthorized: true,
        isCritical: true,
        notes: 'Principal',
      ),
      const NetworkDevice(
        mac: '66:77:88:99:AA:BB',
        name: 'Cámara Entrada',
        ip: '192.168.10.50',
        vendor: 'CamCorp',
        category: DeviceCategory.camera,
        isAuthorized: true,
      ),
    ];

    final jsonText = service.exportToJson(devices);
    final parsedJson = service.parseContent(jsonText, fileName: 'export.json');
    expect(parsedJson.format, ImportFormat.netRadarJson);
    expect(parsedJson.devices.length, 2);
    expect(parsedJson.devices.first.name, 'Router Laboratorio');
    expect(parsedJson.devices.first.category, DeviceCategory.router);

    final csvText = service.exportToCsv(devices);
    final parsedCsv = service.parseContent(csvText, fileName: 'export.csv');
    expect(parsedCsv.format, ImportFormat.csv);
    expect(parsedCsv.devices.length, 2);
    expect(parsedCsv.devices[1].category, DeviceCategory.camera);
  });

  test('Parses legacy fichero text format with categories, IPs and MACs', () {
    const sample = '''
# Router #
✅ _gateway => 00:11:22:33:44:55 (RouterVendor)

# CAMARAS #
✅ 192.168.1.50 => AA:BB:CC:11:22:33 (CamVendor\tCámara Jardín

# ALEXAS #
✅ 192.168.1.74 => 10:20:30:40:50:60 (Unknown)\tAltavoz Salón
''';

    final parsed = service.parseContent(sample, fileName: 'fichero');
    expect(parsed.format, ImportFormat.legacyFichero);
    expect(parsed.devices.length, 3);
    expect(parsed.devices[0].category, DeviceCategory.router);
    expect(parsed.devices[0].isGateway, isTrue);
    expect(parsed.devices[1].category, DeviceCategory.camera);
    expect(parsed.devices[1].name, 'Cámara Jardín');
    expect(parsed.devices[1].isCritical, isTrue);
    expect(parsed.devices[2].category, DeviceCategory.speaker);
    expect(parsed.devices[2].name, 'Altavoz Salón');
  });

  test('Classifies device fingerprints from TTL, ports and private MACs', () {
    final iphone = NetworkScannerService.classifyFingerprint(
      ttl: 64,
      latencyMs: 45,
      vendor: 'MAC Privada / Aleatoria',
      isPrivateMac: true,
      hostname: null,
      httpServer: null,
      mdnsServices: const [],
      openPortNumbers: const {62078},
    );
    expect(iphone.probableType, contains('Apple iPhone'));

    final windowsPc = NetworkScannerService.classifyFingerprint(
      ttl: 128,
      latencyMs: 3,
      vendor: 'Intel Corporate',
      isPrivateMac: false,
      hostname: 'DESKTOP-TEST',
      httpServer: null,
      mdnsServices: const [],
      openPortNumbers: const {445, 3389},
    );
    expect(windowsPc.probableType, contains('Windows'));
    expect(windowsPc.osGuess, contains('Windows'));

    final sleepingMobile = NetworkScannerService.classifyFingerprint(
      ttl: 64,
      latencyMs: 320,
      vendor: 'MAC Privada / Aleatoria',
      isPrivateMac: true,
      hostname: null,
      httpServer: null,
      mdnsServices: const [],
      openPortNumbers: const {},
    );
    expect(sleepingMobile.probableType, contains('Móvil o Tablet'));
    expect(sleepingMobile.hints.length, greaterThanOrEqualTo(2));
  });

  test('Suggests recently disconnected mobile device on private MAC rotation', () {
    final now = DateTime(2026, 12, 31, 15, 45);
    final oldPhone = NetworkDevice(
      mac: '02:AA:BB:CC:DD:01',
      name: 'Móvil Prueba',
      ip: '192.168.10.53',
      category: DeviceCategory.phone,
      isAuthorized: true,
      isOnline: false,
      lastSeen: now.subtract(const Duration(minutes: 3)),
    );
    final unrelatedTv = NetworkDevice(
      mac: '00:11:22:33:44:99',
      name: 'SmartTV',
      ip: '192.168.10.43',
      category: DeviceCategory.tv,
      isAuthorized: true,
      isOnline: false,
      lastSeen: now.subtract(const Duration(hours: 8)),
    );
    final newUnknown = NetworkDevice(
      mac: '06:AA:BB:CC:DD:02',
      name: '',
      ip: '192.168.10.53',
      isAuthorized: false,
      isOnline: true,
      firstSeen: now,
    );

    final suggestions = RadarController.computeRotationSuggestions(
      unknown: newUnknown,
      allDevices: [oldPhone, unrelatedTv, newUnknown],
      history: [
        HistoryEvent(
          id: '1',
          timestamp: now.subtract(const Duration(minutes: 2)),
          type: EventType.deviceOffline,
          title: 'Móvil Prueba se desconectó',
          details: 'IP 192.168.10.53',
          mac: oldPhone.mac,
          ip: oldPhone.ip,
        ),
      ],
      referenceTime: now,
    );

    expect(suggestions, isNotEmpty);
    expect(suggestions.first.candidate.mac, oldPhone.mac);
    expect(suggestions.first.confidencePercent, greaterThanOrEqualTo(80));
  });

  test('Parses SSH pending updates output across Ubuntu apt-check and generic counts', () {
    final ubuntuRes = SshMonitorService.parseUpdatesOutput(
      'APTCHECK:14;3\nREBOOT:1\nUNATTENDED:ENABLED\n',
    );
    expect(ubuntuRes.success, isTrue);
    expect(ubuntuRes.totalUpdates, 14);
    expect(ubuntuRes.securityUpdates, 3);
    expect(ubuntuRes.rebootRequired, isTrue);
    expect(ubuntuRes.unattendedStatus, UnattendedUpgradesStatus.enabled);

    final upToDate = SshMonitorService.parseUpdatesOutput(
      'APTCHECK:0;0\nREBOOT:0\nUNATTENDED:DISABLED\n',
    );
    expect(upToDate.success, isTrue);
    expect(upToDate.totalUpdates, 0);
    expect(upToDate.rebootRequired, isFalse);
    expect(upToDate.unattendedStatus, UnattendedUpgradesStatus.disabled);

    final generic = SshMonitorService.parseUpdatesOutput(
      'COUNT:7\nREBOOT:0\nUNATTENDED:NOT_INSTALLED\n',
    );
    expect(generic.success, isTrue);
    expect(generic.totalUpdates, 7);
    expect(generic.unattendedStatus, UnattendedUpgradesStatus.notInstalled);
  });
}
