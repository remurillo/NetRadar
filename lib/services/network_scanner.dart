import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../models/app_config.dart';
import '../models/device.dart';
import 'oui_lookup.dart';

class PortCheckResult {
  const PortCheckResult({
    required this.port,
    required this.serviceName,
    required this.isOpen,
  });

  final int port;
  final String serviceName;
  final bool isOpen;
}

class DeviceFingerprint {
  const DeviceFingerprint({
    required this.ip,
    required this.mac,
    required this.probableType,
    required this.osGuess,
    required this.isPrivateMac,
    this.ttl,
    this.latencyMs,
    this.hostname,
    this.httpServer,
    this.mdnsServices = const [],
    this.signaturePorts = const [],
    this.hints = const [],
  });

  final String ip;
  final String mac;
  final String probableType;
  final String osGuess;
  final bool isPrivateMac;
  final int? ttl;
  final double? latencyMs;
  final String? hostname;
  final String? httpServer;
  final List<String> mdnsServices;
  final List<String> signaturePorts;
  final List<String> hints;
}

class ScanResult {
  const ScanResult({
    required this.hosts,
    required this.interfaceInfo,
    required this.duration,
    required this.engineUsed,
    this.warning,
  });

  final List<ScannedHost> hosts;
  final NetworkInterfaceInfo interfaceInfo;
  final Duration duration;
  final ScanEngine engineUsed;
  final String? warning;
}

class NetworkScannerService {
  NetworkScannerService();

  static const Map<int, String> commonPorts = {
    22: 'SSH',
    53: 'DNS',
    80: 'HTTP',
    443: 'HTTPS',
    445: 'SMB',
    554: 'RTSP (Cámara)',
    1883: 'MQTT',
    3389: 'RDP',
    5000: 'UPnP / Web',
    8008: 'Chromecast',
    8080: 'HTTP Alt',
    8443: 'HTTPS Alt',
    9000: 'Admin / Web',
  };

  Future<bool> isCommandAvailable(String command) async {
    try {
      final result = await Process.run('which', [command]);
      return result.exitCode == 0 &&
          result.stdout.toString().trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<NetworkInterfaceInfo> detectNetworkInterface({
    String customSubnet = '',
  }) async {
    String iface = 'eth0';
    String gatewayIp = '192.168.1.1';
    String localIp = '';
    String cidr = '192.168.1.0/24';
    String localMac = '';

    try {
      final routeRes = await Process.run('ip', ['route', 'show', 'default']);
      if (routeRes.exitCode == 0) {
        final lines = routeRes.stdout.toString().split('\n');
        for (final line in lines) {
          final gwMatch = RegExp(r'via\s+(\d+\.\d+\.\d+\.\d+)').firstMatch(line);
          final devMatch = RegExp(r'dev\s+(\S+)').firstMatch(line);
          if (gwMatch != null && devMatch != null) {
            gatewayIp = gwMatch.group(1)!;
            iface = devMatch.group(1)!;
            break;
          }
        }
      }
    } catch (_) {}

    try {
      final addrRes = await Process.run(
        'ip',
        ['-o', '-4', 'addr', 'show', 'dev', iface],
      );
      if (addrRes.exitCode == 0) {
        final match = RegExp(r'inet\s+(\d+\.\d+\.\d+\.\d+)/(\d+)')
            .firstMatch(addrRes.stdout.toString());
        if (match != null) {
          localIp = match.group(1)!;
          final octets = localIp.split('.');
          if (octets.length == 4) {
            cidr = '${octets[0]}.${octets[1]}.${octets[2]}.0/24';
          }
        }
      }
    } catch (_) {}

    // Fallback if default route didn't provide an address
    if (localIp.isEmpty) {
      try {
        final addrRes = await Process.run(
          'ip',
          ['-o', '-4', 'addr', 'show', 'up', 'scope', 'global'],
        );
        if (addrRes.exitCode == 0) {
          for (final line in addrRes.stdout.toString().split('\n')) {
            if (line.contains('docker') ||
                line.contains('lxc') ||
                line.contains('vpn') ||
                line.contains('virbr')) {
              continue;
            }
            final m = RegExp(r'^\d+:\s+(\S+)\s+inet\s+(\d+\.\d+\.\d+\.\d+)/(\d+)')
                .firstMatch(line.trim());
            if (m != null) {
              iface = m.group(1)!;
              localIp = m.group(2)!;
              final octets = localIp.split('.');
              if (octets.length == 4) {
                cidr = '${octets[0]}.${octets[1]}.${octets[2]}.0/24';
                gatewayIp = '${octets[0]}.${octets[1]}.${octets[2]}.1';
              }
              break;
            }
          }
        }
      } catch (_) {}
    }

    try {
      final macFile = File('/sys/class/net/$iface/address');
      if (await macFile.exists()) {
        localMac = NetworkDevice.normalizeMac(await macFile.readAsString());
      }
    } catch (_) {}

    final override = customSubnet.trim();
    if (override.isNotEmpty) {
      if (RegExp(r'^\d+\.\d+\.\d+\.\d+/\d+$').hasMatch(override)) {
        cidr = override;
      } else if (RegExp(r'^\d+\.\d+\.\d+$').hasMatch(override)) {
        cidr = '$override.0/24';
      }
    }

    return NetworkInterfaceInfo(
      interfaceName: iface,
      localIp: localIp.isEmpty ? '192.168.1.100' : localIp,
      localMac: localMac,
      subnetCidr: cidr,
      gatewayIp: gatewayIp,
    );
  }

  Future<ScanResult> scanNetwork({
    required ScanEngine preferredEngine,
    String customSubnet = '',
    void Function(double progress, String status)? onProgress,
  }) async {
    // Execute the entire network scan in a dedicated background Isolate so the
    // Flutter UI isolate and 60 FPS radar sonar animation never drop a frame.
    final receivePort = ReceivePort();
    final completer = Completer<ScanResult>();

    final sub = receivePort.listen((message) {
      if (message is Map) {
        final type = message['type'];
        if (type == 'progress') {
          onProgress?.call(
            (message['progress'] as num).toDouble(),
            message['status'] as String,
          );
        } else if (type == 'done') {
          if (!completer.isCompleted) {
            completer.complete(message['result'] as ScanResult);
          }
        } else if (type == 'error') {
          if (!completer.isCompleted) {
            completer.completeError(
              Exception(message['error']?.toString() ?? 'Error en escaneo'),
            );
          }
        }
      }
    });

    try {
      await Isolate.spawn<_ScanIsolateRequest>(
        _scanIsolateEntryPoint,
        _ScanIsolateRequest(
          sendPort: receivePort.sendPort,
          preferredEngine: preferredEngine,
          customSubnet: customSubnet,
        ),
        debugName: 'NetRadarScannerIsolate',
      );
      return await completer.future;
    } finally {
      await sub.cancel();
      receivePort.close();
    }
  }

  Future<ScanResult> _runScanSync({
    required ScanEngine preferredEngine,
    String customSubnet = '',
    void Function(double progress, String status)? onProgress,
  }) async {
    final stopwatch = Stopwatch()..start();
    final ifaceInfo =
        await detectNetworkInterface(customSubnet: customSubnet);
    String? warning;
    ScanEngine usedEngine = preferredEngine;
    List<ScannedHost> hosts = [];

    if (preferredEngine == ScanEngine.nmap) {
      if (await isCommandAvailable('nmap')) {
        onProgress?.call(0.15, 'Ejecutando escaneo con nmap...');
        hosts = await _scanWithNmap(ifaceInfo);
      } else {
        warning =
            'nmap no está instalado en el sistema. Se usó el motor nativo Linux.';
        usedEngine = ScanEngine.nativeLinux;
      }
    } else if (preferredEngine == ScanEngine.arpScan) {
      if (await isCommandAvailable('arp-scan')) {
        onProgress?.call(0.15, 'Ejecutando escaneo con arp-scan...');
        hosts = await _scanWithArpScan(ifaceInfo);
        if (hosts.isEmpty) {
          warning =
              'arp-scan no devolvió resultados (puede requerir setcap). Se usó el motor nativo Linux.';
          usedEngine = ScanEngine.nativeLinux;
        }
      } else {
        warning =
            'arp-scan no está instalado. Se usó el motor nativo Linux.';
        usedEngine = ScanEngine.nativeLinux;
      }
    }

    if (usedEngine == ScanEngine.nativeLinux) {
      hosts = await _scanNativeLinux(ifaceInfo, onProgress: onProgress);
    }

    // Ensure local host is included when valid MAC is available
    if (ifaceInfo.localMac.isNotEmpty &&
        NetworkDevice.isValidMac(ifaceInfo.localMac) &&
        ifaceInfo.localMac != '00:00:00:00:00:00') {
      final hasLocal = hosts.any((h) => h.mac == ifaceInfo.localMac);
      if (!hasLocal) {
        hosts.add(
          ScannedHost(
            mac: ifaceInfo.localMac,
            ip: ifaceInfo.localIp,
            vendor: OuiLookup.lookup(ifaceInfo.localMac),
            hostname: Platform.localHostname,
            latencyMs: 0.1,
            isLocalHost: true,
            isGateway: ifaceInfo.localIp == ifaceInfo.gatewayIp,
          ),
        );
      }
    }

    onProgress?.call(1.0, 'Escaneo completado');
    stopwatch.stop();
    return ScanResult(
      hosts: hosts,
      interfaceInfo: ifaceInfo,
      duration: stopwatch.elapsed,
      engineUsed: usedEngine,
      warning: warning,
    );
  }

  Future<List<ScannedHost>> _scanNativeLinux(
    NetworkInterfaceInfo info, {
    void Function(double progress, String status)? onProgress,
  }) async {
    final prefix = info.networkPrefix;

    // Phase 1: Chunked UDP/ARP sweep across /24 (triggers Layer-2 ARP without spawning 254 pings)
    onProgress?.call(0.10, 'Sondeando red $prefix.1-254 (ARP/UDP)...');
    await _udpSweep(prefix, onProgress: (p) {
      onProgress?.call(0.10 + (p * 0.45), 'Sondeando red $prefix.0/24...');
    });

    // Allow kernel ARP replies to settle
    await Future<void>.delayed(const Duration(milliseconds: 450));

    // Phase 2: Read kernel neighbor table (ip neigh + /proc/net/arp)
    onProgress?.call(0.60, 'Leyendo tabla ARP del kernel...');
    final arpEntries = await _readKernelNeighbors(prefix);

    // Phase 3: Targeted ping ONLY for discovered ARP neighbors (small batches of 8)
    // to measure exact latency and verify STALE entries are currently online.
    final pingLatencies = <String, double>{};
    final validEntries = arpEntries
        .where(
          (e) =>
              e.mac != '00:00:00:00:00:00' && NetworkDevice.isValidMac(e.mac),
        )
        .toList();

    const batchSize = 8;
    for (int offset = 0; offset < validEntries.length; offset += batchSize) {
      final end = (offset + batchSize < validEntries.length)
          ? offset + batchSize
          : validEntries.length;
      final batch = validEntries.sublist(offset, end);
      await Future.wait(
        batch.map((entry) async {
          final ms = await pingHost(entry.ip, timeoutSeconds: 1);
          if (ms != null) {
            pingLatencies[entry.ip] = ms;
          }
        }),
      );
      final ratio = validEntries.isEmpty ? 1.0 : end / validEntries.length;
      onProgress?.call(
        0.60 + (ratio * 0.32),
        'Verificando latencia ($end/${validEntries.length})...',
      );
    }

    // Re-read neighbor states after targeted pings so freshly woken hosts show REACHABLE
    final freshEntries = await _readKernelNeighbors(prefix);
    final byMac = <String, ScannedHost>{};
    for (final entry in freshEntries) {
      final mac = entry.mac;
      if (mac == '00:00:00:00:00:00' || !NetworkDevice.isValidMac(mac)) {
        continue;
      }
      final pingMs = pingLatencies[entry.ip];
      final isReachableState = entry.state == 'REACHABLE' ||
          entry.state == 'DELAY' ||
          entry.state == 'PROBE' ||
          entry.state == 'PERMANENT';

      if (pingMs != null || isReachableState) {
        byMac[mac] = ScannedHost(
          mac: mac,
          ip: entry.ip,
          vendor: OuiLookup.lookup(mac),
          latencyMs: pingMs,
          isGateway: entry.ip == info.gatewayIp,
          isLocalHost: entry.ip == info.localIp,
        );
      }
    }

    return byMac.values.toList();
  }

  Future<void> _udpSweep(
    String prefix, {
    void Function(double progress)? onProgress,
  }) async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final payload = Uint8List.fromList([0x00]);
      const ports = [5353, 9];
      const chunkSize = 32;
      final totalSteps = ports.length * ((254 + chunkSize - 1) ~/ chunkSize);
      int completedSteps = 0;

      for (final port in ports) {
        for (int start = 1; start <= 254; start += chunkSize) {
          final end = (start + chunkSize - 1).clamp(1, 254);
          for (int i = start; i <= end; i++) {
            try {
              socket.send(payload, InternetAddress('$prefix.$i'), port);
            } catch (_) {}
          }
          completedSteps++;
          onProgress?.call(completedSteps / totalSteps);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
    } catch (_) {
    } finally {
      socket?.close();
    }
  }

  Future<List<_NeighborEntry>> _readKernelNeighbors(String prefix) async {
    final results = <String, _NeighborEntry>{};

    // Primary: `ip neigh show`
    try {
      final res = await Process.run('ip', ['neigh', 'show']);
      if (res.exitCode == 0) {
        for (final line in res.stdout.toString().split('\n')) {
          final trimmed = line.trim();
          if (trimmed.isEmpty || !trimmed.startsWith('$prefix.')) continue;
          final ipMatch = RegExp(r'^(\d+\.\d+\.\d+\.\d+)').firstMatch(trimmed);
          final macMatch = RegExp(
            r'lladdr\s+([0-9a-fA-F]{2}(?::[0-9a-fA-F]{2}){5})',
          ).firstMatch(trimmed);
          if (ipMatch == null || macMatch == null) continue;

          final ip = ipMatch.group(1)!;
          final mac = NetworkDevice.normalizeMac(macMatch.group(1)!);
          final parts = trimmed.split(RegExp(r'\s+'));
          final state = parts.isNotEmpty ? parts.last.toUpperCase() : 'UNKNOWN';
          if (state == 'FAILED' || state == 'INCOMPLETE') continue;

          results[ip] = _NeighborEntry(ip: ip, mac: mac, state: state);
        }
      }
    } catch (_) {}

    // Fallback/supplement: `/proc/net/arp`
    try {
      final arpFile = File('/proc/net/arp');
      if (await arpFile.exists()) {
        final lines = await arpFile.readAsLines();
        for (final line in lines.skip(1)) {
          final parts = line.trim().split(RegExp(r'\s+'));
          if (parts.length < 4) continue;
          final ip = parts[0];
          final flags = parts[2];
          final mac = NetworkDevice.normalizeMac(parts[3]);
          if (!ip.startsWith('$prefix.') || mac == '00:00:00:00:00:00') continue;
          if (!results.containsKey(ip) && flags == '0x2') {
            results[ip] = _NeighborEntry(ip: ip, mac: mac, state: 'REACHABLE');
          }
        }
      }
    } catch (_) {}

    return results.values.toList();
  }

  Future<List<ScannedHost>> _scanWithNmap(NetworkInterfaceInfo info) async {
    final hosts = <ScannedHost>[];
    try {
      final res = await Process.run('nmap', ['-sn', info.subnetCidr]);
      if (res.exitCode != 0) return [];
      final lines = res.stdout.toString().split('\n');
      String? currentIp;
      String? currentHostname;
      final arpMap = <String, String>{};
      for (final n in await _readKernelNeighbors(info.networkPrefix)) {
        arpMap[n.ip] = n.mac;
      }

      for (final line in lines) {
        final reportMatch = RegExp(
          r'Nmap scan report for\s+(?:([^\s(]+)\s+\()?(\d+\.\d+\.\d+\.\d+)\)?',
        ).firstMatch(line);
        if (reportMatch != null) {
          if (currentIp != null) {
            final fallbackMac = arpMap[currentIp];
            if (fallbackMac != null &&
                !hosts.any((h) => h.mac == fallbackMac)) {
              hosts.add(
                ScannedHost(
                  mac: fallbackMac,
                  ip: currentIp,
                  vendor: OuiLookup.lookup(fallbackMac),
                  hostname: currentHostname,
                  isGateway: currentIp == info.gatewayIp,
                  isLocalHost: currentIp == info.localIp,
                ),
              );
            }
          }
          currentHostname = reportMatch.group(1);
          currentIp = reportMatch.group(2);
          continue;
        }

        final macMatch = RegExp(
          r'MAC Address:\s+([0-9A-Fa-f:]{17})\s*(?:\(([^)]+)\))?',
        ).firstMatch(line);
        if (macMatch != null && currentIp != null) {
          final mac = NetworkDevice.normalizeMac(macMatch.group(1)!);
          final vendor = macMatch.group(2)?.trim();
          hosts.add(
            ScannedHost(
              mac: mac,
              ip: currentIp,
              vendor: (vendor != null && vendor.isNotEmpty && vendor != 'Unknown')
                  ? vendor
                  : OuiLookup.lookup(mac),
              hostname: currentHostname,
              isGateway: currentIp == info.gatewayIp,
              isLocalHost: currentIp == info.localIp,
            ),
          );
          currentIp = null;
          currentHostname = null;
        }
      }
    } catch (_) {}
    return hosts;
  }

  Future<List<ScannedHost>> _scanWithArpScan(NetworkInterfaceInfo info) async {
    final hosts = <ScannedHost>[];
    try {
      final res = await Process.run(
        'arp-scan',
        ['--interface=${info.interfaceName}', '--localnet'],
      );
      if (res.exitCode != 0) return [];
      for (final line in res.stdout.toString().split('\n')) {
        final match = RegExp(
          r'^(\d+\.\d+\.\d+\.\d+)\s+([0-9a-fA-F:]{17})\s*(.*)$',
        ).firstMatch(line.trim());
        if (match != null) {
          final ip = match.group(1)!;
          final mac = NetworkDevice.normalizeMac(match.group(2)!);
          final vendor = match.group(3)?.trim();
          hosts.add(
            ScannedHost(
              mac: mac,
              ip: ip,
              vendor: (vendor != null && vendor.isNotEmpty)
                  ? vendor
                  : OuiLookup.lookup(mac),
              isGateway: ip == info.gatewayIp,
              isLocalHost: ip == info.localIp,
            ),
          );
        }
      }
    } catch (_) {}
    return hosts;
  }

  Future<double?> pingHost(String ip, {int timeoutSeconds = 1}) async {
    final detail = await pingHostDetailed(ip, timeoutSeconds: timeoutSeconds);
    return detail?.latencyMs;
  }

  Future<({double latencyMs, int? ttl})?> pingHostDetailed(
    String ip, {
    int timeoutSeconds = 1,
  }) async {
    try {
      final res = await Process.run(
        'ping',
        ['-c', '1', '-W', '$timeoutSeconds', ip],
      );
      if (res.exitCode != 0) return null;
      final out = res.stdout.toString();
      final timeMatch = RegExp(r'time[=<]([0-9.]+)\s*ms').firstMatch(out);
      final ttlMatch = RegExp(r'ttl=(\d+)', caseSensitive: false).firstMatch(out);
      final ms = timeMatch != null
          ? (double.tryParse(timeMatch.group(1)!) ?? 1.0)
          : 1.0;
      final ttl = ttlMatch != null ? int.tryParse(ttlMatch.group(1)!) : null;
      return (latencyMs: ms, ttl: ttl);
    } catch (_) {
      return null;
    }
  }

  static const Map<int, String> _signatureProbePorts = {
    22: 'SSH (Linux / Servidor)',
    80: 'HTTP',
    443: 'HTTPS',
    445: 'SMB (Windows / Samba)',
    554: 'RTSP (Cámara IP)',
    3389: 'RDP (Windows)',
    4070: 'Alexa / Spotify Connect',
    5357: 'WSDAPI (Windows)',
    7000: 'Apple AirPlay',
    8008: 'Google Chromecast',
    8009: 'Google Cast',
    8080: 'HTTP Alt',
    9999: 'TP-Link Smart',
    62078: 'Apple iPhone/iPad (lockdownd)',
  };

  Future<DeviceFingerprint> identifyDevice(NetworkDevice device) async {
    final ip = device.ip.trim();
    final mac = NetworkDevice.normalizeMac(device.mac);
    final isPrivateMac = OuiLookup.isRandomizedMac(mac);

    if (ip.isEmpty) {
      return DeviceFingerprint(
        ip: ip,
        mac: mac,
        probableType: isPrivateMac
            ? 'Dispositivo con MAC privada (sin IP activa)'
            : 'Dispositivo offline (${device.vendor})',
        osGuess: 'No disponible sin IP activa',
        isPrivateMac: isPrivateMac,
        hints: const [
          'El dispositivo no tiene una IP local activa para consultar.',
        ],
      );
    }

    // Run ping TTL, hostname resolution, mDNS, NetBIOS, and signature TCP probes in parallel
    final pingFuture = pingHostDetailed(ip, timeoutSeconds: 2);
    final dnsFuture = _resolveHostname(ip);
    final mdnsFuture = _probeMdnsServices(ip);
    final netbiosFuture = _probeNetBiosName(ip);
    final portsFuture = _probeSignaturePorts(ip);

    final pingRes = await pingFuture;
    final dnsName = await dnsFuture;
    final mdnsServices = await mdnsFuture;
    final netbiosName = await netbiosFuture;
    final openSigPorts = await portsFuture;

    String? httpServer;
    if (openSigPorts.containsKey(80)) {
      httpServer = await _fetchHttpServerBanner(ip, 80);
    } else if (openSigPorts.containsKey(8080)) {
      httpServer = await _fetchHttpServerBanner(ip, 8080);
    }

    final hostname = _firstNonEmpty([dnsName, netbiosName]);
    final sigList = openSigPorts.entries
        .map((e) => '${e.key}: ${e.value}')
        .toList();

    final classification = classifyFingerprint(
      ttl: pingRes?.ttl,
      latencyMs: pingRes?.latencyMs,
      vendor: device.vendor,
      isPrivateMac: isPrivateMac,
      hostname: hostname,
      httpServer: httpServer,
      mdnsServices: mdnsServices,
      openPortNumbers: openSigPorts.keys.toSet(),
    );

    return DeviceFingerprint(
      ip: ip,
      mac: mac,
      probableType: classification.probableType,
      osGuess: classification.osGuess,
      isPrivateMac: isPrivateMac,
      ttl: pingRes?.ttl,
      latencyMs: pingRes?.latencyMs,
      hostname: hostname,
      httpServer: httpServer,
      mdnsServices: mdnsServices,
      signaturePorts: sigList,
      hints: classification.hints,
    );
  }

  static ({String probableType, String osGuess, List<String> hints})
      classifyFingerprint({
    required int? ttl,
    required double? latencyMs,
    required String vendor,
    required bool isPrivateMac,
    required String? hostname,
    required String? httpServer,
    required List<String> mdnsServices,
    required Set<int> openPortNumbers,
  }) {
    final hints = <String>[];
    final lowerVendor = vendor.toLowerCase();
    final lowerHost = (hostname ?? '').toLowerCase();
    final lowerMdns = mdnsServices.join(' ').toLowerCase();

    // 1. Estimate OS from TTL
    String osGuess;
    if (ttl == null) {
      osGuess = 'Sin respuesta ICMP (firewall o reposo)';
    } else if (ttl <= 64) {
      osGuess = 'Linux / Android / iOS / macOS / IoT (TTL $ttl)';
    } else if (ttl <= 128) {
      osGuess = 'Windows (TTL $ttl)';
    } else {
      osGuess = 'Router / Electrónica de red (TTL $ttl)';
    }

    // 2. Probable device type from strongest signals first
    String probableType = 'Dispositivo genérico';

    if (openPortNumbers.contains(62078) ||
        lowerMdns.contains('companion-link') ||
        lowerHost.contains('iphone') ||
        lowerHost.contains('ipad')) {
      probableType = 'Apple iPhone / iPad';
      osGuess = 'iOS / iPadOS${ttl != null ? " (TTL $ttl)" : ""}';
    } else if (openPortNumbers.contains(7000) ||
        lowerMdns.contains('airplay') ||
        lowerHost.contains('macbook') ||
        lowerHost.contains('imac')) {
      probableType = 'Dispositivo Apple (Mac / Apple TV / AirPlay)';
    } else if (openPortNumbers.contains(8008) ||
        openPortNumbers.contains(8009) ||
        lowerMdns.contains('googlecast') ||
        lowerVendor.contains('google')) {
      probableType = 'Google Chromecast / Android TV';
    } else if (openPortNumbers.contains(554) ||
        lowerVendor.contains('reolink') ||
        lowerVendor.contains('baichuan') ||
        lowerVendor.contains('hikvision')) {
      probableType = 'Cámara IP (vídeo RTSP)';
    } else if (openPortNumbers.contains(4070) || lowerVendor.contains('amazon')) {
      probableType = 'Amazon Alexa / Altavoz inteligente';
    } else if (openPortNumbers.contains(9999) || lowerVendor.contains('tp-link')) {
      probableType = 'Dispositivo TP-Link / Tapo';
    } else if (openPortNumbers.contains(3389) ||
        openPortNumbers.contains(5357) ||
        (ttl != null && ttl > 64 && ttl <= 128)) {
      probableType = 'PC / Portátil Windows';
    } else if (openPortNumbers.contains(22)) {
      probableType = 'Equipo Linux / Servidor / Raspberry Pi';
    } else if (lowerMdns.contains('_ipp._tcp') ||
        lowerMdns.contains('printer')) {
      probableType = 'Impresora de red';
    } else if (lowerVendor.contains('espressif') ||
        lowerVendor.contains('tuya') ||
        lowerVendor.contains('xiaomi')) {
      probableType = 'Dispositivo IoT / Domótica ($vendor)';
    } else if (isPrivateMac && (ttl == null || ttl <= 64)) {
      probableType = 'Móvil o Tablet (Android / iOS con MAC privada)';
    } else if (vendor.isNotEmpty &&
        vendor != 'Desconocido' &&
        vendor != 'Unknown') {
      probableType = 'Dispositivo $vendor';
    }

    // 3. Helpful practical hints
    if (isPrivateMac) {
      hints.add(
        'Usa una MAC privada/aleatoria: suele ser un móvil o tablet propio que rotó su MAC al reconectarse.',
      );
    }
    if (latencyMs != null && latencyMs >= 120 && (ttl == null || ttl <= 64)) {
      hints.add(
        'Latencia alta (${latencyMs.toStringAsFixed(0)} ms): típico de móvil/tablet en modo ahorro Wi-Fi.',
      );
    }
    if (openPortNumbers.isEmpty && hostname == null) {
      hints.add(
        'No expone puertos ni mDNS/NetBIOS. Comprueba el listado DHCP de tu router para ver el nombre de host.',
      );
    }
    if (httpServer != null && httpServer.isNotEmpty) {
      hints.add('Cabecera web detectada: $httpServer');
    }

    return (probableType: probableType, osGuess: osGuess, hints: hints);
  }

  Future<Map<int, String>> _probeSignaturePorts(String ip) async {
    final open = <int, String>{};
    await Future.wait(
      _signatureProbePorts.entries.map((entry) async {
        try {
          final socket = await Socket.connect(
            ip,
            entry.key,
            timeout: const Duration(milliseconds: 550),
          );
          open[entry.key] = entry.value;
          socket.destroy();
        } catch (_) {}
      }),
    );
    return open;
  }

  Future<String?> _resolveHostname(String ip) async {
    // 1. avahi-resolve -a (mDNS)
    try {
      if (await isCommandAvailable('avahi-resolve')) {
        final res = await Process.run('avahi-resolve', ['-a', ip])
            .timeout(const Duration(seconds: 2));
        if (res.exitCode == 0) {
          final parts = res.stdout.toString().trim().split(RegExp(r'\s+'));
          if (parts.length >= 2 && parts[1].isNotEmpty) {
            return parts[1].replaceAll(RegExp(r'\.$'), '');
          }
        }
      }
    } catch (_) {}

    // 2. getent hosts (DNS / /etc/hosts / nss-mdns)
    try {
      final res = await Process.run('getent', ['hosts', ip])
          .timeout(const Duration(seconds: 2));
      if (res.exitCode == 0) {
        final parts = res.stdout.toString().trim().split(RegExp(r'\s+'));
        if (parts.length >= 2 && parts[1].isNotEmpty) {
          return parts[1];
        }
      }
    } catch (_) {}

    // 3. Direct UDP mDNS reverse PTR query
    try {
      final ptrName = await _queryMdnsReversePtr(ip);
      if (ptrName != null && ptrName.isNotEmpty) return ptrName;
    } catch (_) {}

    return null;
  }

  Future<String?> _queryMdnsReversePtr(String ip) async {
    final octets = ip.split('.');
    if (octets.length != 4) return null;

    final labels = [...octets.reversed, 'in-addr', 'arpa'];
    final packet = BytesBuilder();
    // DNS Header: ID=0, Flags=0, QDCOUNT=1, AN=0, NS=0, AR=0
    packet.add([0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0]);
    for (final label in labels) {
      packet.addByte(label.length);
      packet.add(label.codeUnits);
    }
    packet.addByte(0);
    // QTYPE=PTR (12), QCLASS=IN (1)
    packet.add([0, 12, 0, 1]);

    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final completer = Completer<String?>();
      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read && !completer.isCompleted) {
          final dg = socket?.receive();
          if (dg != null && dg.data.length > 12) {
            final extracted = _extractLocalDomain(dg.data);
            if (extracted != null) {
              completer.complete(extracted);
            }
          }
        }
      });

      final bytes = packet.toBytes();
      socket.send(bytes, InternetAddress(ip), 5353);
      socket.send(bytes, InternetAddress('224.0.0.251'), 5353);

      final result = await completer.future
          .timeout(const Duration(milliseconds: 900), onTimeout: () => null);
      await sub.cancel();
      return result;
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  String? _extractLocalDomain(Uint8List data) {
    final ascii = String.fromCharCodes(
      data.map((b) => (b >= 32 && b < 127) ? b : 46),
    );
    final match =
        RegExp(r'([A-Za-z0-9][A-Za-z0-9\-]{1,40}\.local)').firstMatch(ascii);
    return match?.group(1);
  }

  Future<List<String>> _probeMdnsServices(String ip) async {
    try {
      if (!await isCommandAvailable('avahi-browse')) return [];
      final res = await Process.run(
        'timeout',
        ['1.4', 'avahi-browse', '-a', '-r', '-p'],
      );
      final services = <String>{};
      for (final line in res.stdout.toString().split('\n')) {
        if (!line.startsWith('=') || !line.contains(';$ip;')) continue;
        final parts = line.split(';');
        if (parts.length >= 5) {
          final name = parts[3].trim();
          final type = parts[4].trim();
          if (name.isNotEmpty || type.isNotEmpty) {
            services.add('$name ($type)');
          }
        }
      }
      return services.take(6).toList();
    } catch (_) {
      return [];
    }
  }

  Future<String?> _probeNetBiosName(String ip) async {
    RawDatagramSocket? socket;
    try {
      // Standard NBSTAT node status request (UDP 137)
      final query = Uint8List.fromList([
        0x82, 0x28, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x20, 0x43, 0x4B, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41,
        0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41,
        0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x41, 0x00, 0x00, 0x21,
        0x00, 0x01,
      ]);

      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      final completer = Completer<String?>();
      final sub = socket.listen((event) {
        if (event == RawSocketEvent.read && !completer.isCompleted) {
          final dg = socket?.receive();
          if (dg != null && dg.data.length >= 73) {
            final numNames = dg.data[56];
            if (numNames > 0 && dg.data.length >= 57 + 15) {
              final rawName = String.fromCharCodes(dg.data.sublist(57, 72))
                  .replaceAll(RegExp(r'[^A-Za-z0-9\-_]'), '')
                  .trim();
              if (rawName.isNotEmpty) {
                completer.complete(rawName);
              }
            }
          }
        }
      });

      socket.send(query, InternetAddress(ip), 137);
      final name = await completer.future
          .timeout(const Duration(milliseconds: 700), onTimeout: () => null);
      await sub.cancel();
      return name;
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  Future<String?> _fetchHttpServerBanner(String ip, int port) async {
    Socket? socket;
    try {
      socket = await Socket.connect(
        ip,
        port,
        timeout: const Duration(milliseconds: 700),
      );
      socket.write('HEAD / HTTP/1.0\r\nHost: $ip\r\n\r\n');
      final chunks = <int>[];
      await for (final data in socket.timeout(const Duration(milliseconds: 900))) {
        chunks.addAll(data);
        if (chunks.length >= 512) break;
      }
      final text = String.fromCharCodes(chunks);
      final serverMatch =
          RegExp(r'^Server:\s*(.+)$', caseSensitive: false, multiLine: true)
              .firstMatch(text);
      if (serverMatch != null) {
        return serverMatch.group(1)?.trim();
      }
      final firstLine = text.split('\r\n').first.trim();
      return firstLine.startsWith('HTTP/') ? firstLine : null;
    } catch (_) {
      return null;
    } finally {
      socket?.destroy();
    }
  }

  String? _firstNonEmpty(List<String?> values) {
    for (final v in values) {
      if (v != null && v.trim().isNotEmpty) return v.trim();
    }
    return null;
  }

  Future<List<PortCheckResult>> scanCommonPorts(String ip) async {
    final entries = commonPorts.entries.toList();
    final results = await Future.wait(
      entries.map((entry) async {
        bool open = false;
        try {
          final socket = await Socket.connect(
            ip,
            entry.key,
            timeout: const Duration(milliseconds: 550),
          );
          open = true;
          socket.destroy();
        } catch (_) {
          open = false;
        }
        return PortCheckResult(
          port: entry.key,
          serviceName: entry.value,
          isOpen: open,
        );
      }),
    );
    results.sort((a, b) => a.port.compareTo(b.port));
    return results;
  }

  Future<bool> sendWakeOnLan(String mac, {String broadcastIp = '255.255.255.255'}) async {
    final hex = mac.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (hex.length != 12) return false;

    final macBytes = <int>[];
    for (int i = 0; i < 12; i += 2) {
      macBytes.add(int.parse(hex.substring(i, i + 2), radix: 16));
    }

    final packet = BytesBuilder();
    for (int i = 0; i < 6; i++) {
      packet.addByte(0xFF);
    }
    for (int i = 0; i < 16; i++) {
      packet.add(macBytes);
    }

    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      socket.send(packet.toBytes(), InternetAddress(broadcastIp), 9);
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.close();
    }
  }
}

class _ScanIsolateRequest {
  const _ScanIsolateRequest({
    required this.sendPort,
    required this.preferredEngine,
    required this.customSubnet,
  });

  final SendPort sendPort;
  final ScanEngine preferredEngine;
  final String customSubnet;
}

Future<void> _scanIsolateEntryPoint(_ScanIsolateRequest request) async {
  final service = NetworkScannerService();
  try {
    final result = await service._runScanSync(
      preferredEngine: request.preferredEngine,
      customSubnet: request.customSubnet,
      onProgress: (progress, status) {
        request.sendPort.send({
          'type': 'progress',
          'progress': progress,
          'status': status,
        });
      },
    );
    request.sendPort.send({'type': 'done', 'result': result});
  } catch (e) {
    request.sendPort.send({'type': 'error', 'error': e.toString()});
  }
}

class _NeighborEntry {
  const _NeighborEntry({
    required this.ip,
    required this.mac,
    required this.state,
  });

  final String ip;
  final String mac;
  final String state;
}
