import 'dart:async';
import 'dart:io';

import '../models/device.dart';

class SshUpdatesResult {
  const SshUpdatesResult({
    required this.success,
    this.totalUpdates = 0,
    this.securityUpdates = 0,
    this.rebootRequired = false,
    this.unattendedStatus = UnattendedUpgradesStatus.unknown,
    this.errorMessage,
  });

  final bool success;
  final int totalUpdates;
  final int securityUpdates;
  final bool rebootRequired;
  final UnattendedUpgradesStatus unattendedStatus;
  final String? errorMessage;
}

class SshPowerActionResult {
  const SshPowerActionResult({
    required this.success,
    required this.message,
    this.needsPasswordlessSudoHint = false,
  });

  final bool success;
  final String message;
  final bool needsPasswordlessSudoHint;
}

class SshMonitorService {
  SshMonitorService();

  static const String _updatesCheckCommand =
      'if [ -x /usr/lib/update-notifier/apt-check ]; then '
      '  echo "APTCHECK:\$(/usr/lib/update-notifier/apt-check 2>&1)"; '
      'elif command -v apt >/dev/null 2>&1; then '
      '  echo "COUNT:\$(apt list --upgradable 2>/dev/null | grep -c \'/\')"; '
      'elif command -v dnf >/dev/null 2>&1; then '
      '  echo "COUNT:\$(dnf check-update -q 2>/dev/null | grep -cE \'^[A-Za-z0-9]\')"; '
      'elif command -v checkupdates >/dev/null 2>&1; then '
      '  echo "COUNT:\$(checkupdates 2>/dev/null | wc -l)"; '
      'else '
      '  echo "UNSUPPORTED"; '
      'fi; '
      '[ -f /var/run/reboot-required ] && echo "REBOOT:1" || echo "REBOOT:0"; '
      'if command -v dpkg >/dev/null 2>&1; then '
      '  if dpkg -s unattended-upgrades 2>/dev/null | grep -q "Status: install ok installed"; then '
      '    if apt-config dump APT::Periodic::Unattended-Upgrade 2>/dev/null | grep -q \'"1"\'; then '
      '      echo "UNATTENDED:ENABLED"; '
      '    else '
      '      echo "UNATTENDED:DISABLED"; '
      '    fi; '
      '  else '
      '    echo "UNATTENDED:NOT_INSTALLED"; '
      '  fi; '
      'fi';

  String resolveTarget(NetworkDevice device) {
    final raw = device.sshTarget.trim();
    if (raw.isEmpty) return '';
    if (raw.contains('@')) return raw;
    if (device.ip.isNotEmpty) return '$raw@${device.ip}';
    return raw;
  }

  List<String> _baseSshArgs(String target, int port) => [
        '-o',
        'BatchMode=yes',
        '-o',
        'ConnectTimeout=6',
        '-o',
        'StrictHostKeyChecking=accept-new',
        '-p',
        '$port',
        target,
      ];

  Future<SshUpdatesResult> checkPendingUpdates(NetworkDevice device) async {
    final target = resolveTarget(device);
    if (target.isEmpty) {
      return const SshUpdatesResult(
        success: false,
        errorMessage: 'Configura el destino SSH (ej. usuario@equipo.local).',
      );
    }

    try {
      final res = await Process.run(
        'ssh',
        [..._baseSshArgs(target, device.sshPort), _updatesCheckCommand],
      ).timeout(const Duration(seconds: 15));

      if (res.exitCode != 0) {
        final err = res.stderr.toString().trim();
        return SshUpdatesResult(
          success: false,
          errorMessage: err.isNotEmpty
              ? _friendlySshError(err)
              : 'SSH falló con código ${res.exitCode}.',
        );
      }

      return parseUpdatesOutput(res.stdout.toString());
    } on TimeoutException {
      return const SshUpdatesResult(
        success: false,
        errorMessage: 'Tiempo de espera agotado conectando por SSH.',
      );
    } catch (e) {
      return SshUpdatesResult(
        success: false,
        errorMessage: 'Error ejecutando ssh: $e',
      );
    }
  }

  static SshUpdatesResult parseUpdatesOutput(String stdout) {
    int total = 0;
    int security = 0;
    bool reboot = false;
    bool parsed = false;
    UnattendedUpgradesStatus unattended = UnattendedUpgradesStatus.unknown;

    for (final rawLine in stdout.split('\n')) {
      final line = rawLine.trim();
      if (line.startsWith('APTCHECK:')) {
        final payload = line.substring('APTCHECK:'.length).trim();
        final match = RegExp(r'(\d+)\s*;\s*(\d+)').firstMatch(payload);
        if (match != null) {
          total = int.tryParse(match.group(1)!) ?? 0;
          security = int.tryParse(match.group(2)!) ?? 0;
          parsed = true;
        }
      } else if (line.startsWith('COUNT:')) {
        final payload = line.substring('COUNT:'.length).trim();
        total = int.tryParse(payload) ?? 0;
        parsed = true;
      } else if (line == 'UNSUPPORTED') {
        return const SshUpdatesResult(
          success: false,
          errorMessage: 'Gestor de paquetes no soportado en el equipo remoto.',
        );
      } else if (line == 'REBOOT:1') {
        reboot = true;
      } else if (line == 'UNATTENDED:ENABLED') {
        unattended = UnattendedUpgradesStatus.enabled;
      } else if (line == 'UNATTENDED:DISABLED') {
        unattended = UnattendedUpgradesStatus.disabled;
      } else if (line == 'UNATTENDED:NOT_INSTALLED') {
        unattended = UnattendedUpgradesStatus.notInstalled;
      }
    }

    if (!parsed) {
      return const SshUpdatesResult(
        success: false,
        errorMessage: 'No se pudo interpretar la salida de actualizaciones.',
      );
    }

    return SshUpdatesResult(
      success: true,
      totalUpdates: total,
      securityUpdates: security,
      rebootRequired: reboot,
      unattendedStatus: unattended,
    );
  }

  Future<SshPowerActionResult> rebootHost(NetworkDevice device) {
    return _runPowerCommand(
      device: device,
      actionLabel: 'reinicio',
      remoteCommand: 'sudo -n reboot 2>/dev/null || systemctl reboot',
    );
  }

  Future<SshPowerActionResult> shutdownHost(NetworkDevice device) {
    return _runPowerCommand(
      device: device,
      actionLabel: 'apagado',
      remoteCommand: 'sudo -n poweroff 2>/dev/null || systemctl poweroff',
    );
  }

  /// Fetches the list of upgradable packages (read-only, no sudo needed) so the
  /// user can preview exactly what will be updated before confirming.
  Future<({bool success, List<String> packages, String? error})>
      fetchUpgradablePackages(NetworkDevice device) async {
    final target = resolveTarget(device);
    if (target.isEmpty) {
      return (
        success: false,
        packages: const <String>[],
        error: 'Configura el destino SSH (ej. usuario@equipo.local).',
      );
    }

    const listCmd =
        'if command -v apt >/dev/null 2>&1; then '
        '  apt list --upgradable 2>/dev/null | grep "/" | sed "s/\\[upgradable from: /← /; s/\\]//"; '
        'elif command -v dnf >/dev/null 2>&1; then '
        '  dnf check-update -q 2>/dev/null | grep -E "^[A-Za-z0-9]"; '
        'elif command -v checkupdates >/dev/null 2>&1; then '
        '  checkupdates 2>/dev/null; '
        'fi';

    try {
      final res = await Process.run(
        'ssh',
        [..._baseSshArgs(target, device.sshPort), listCmd],
      ).timeout(const Duration(seconds: 15));

      if (res.exitCode != 0 && res.stdout.toString().trim().isEmpty) {
        final err = res.stderr.toString().trim();
        return (
          success: false,
          packages: const <String>[],
          error: err.isNotEmpty
              ? _friendlySshError(err)
              : 'No se pudo obtener la lista de paquetes.',
        );
      }

      final lines = res.stdout
          .toString()
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      return (success: true, packages: lines, error: null);
    } on TimeoutException {
      return (
        success: false,
        packages: const <String>[],
        error: 'Tiempo de espera agotado obteniendo la lista de paquetes.',
      );
    } catch (e) {
      return (
        success: false,
        packages: const <String>[],
        error: 'Error SSH: $e',
      );
    }
  }

  /// Runs a non-interactive 1-click upgrade over SSH (`sudo -n /usr/bin/apt-get ...`)
  /// streaming stdout and stderr lines in real time to [onLine].
  Future<SshPowerActionResult> runLiveUpgrade(
    NetworkDevice device, {
    required void Function(String line) onLine,
  }) async {
    final target = resolveTarget(device);
    if (target.isEmpty) {
      return const SshPowerActionResult(
        success: false,
        message: 'Configura el destino SSH (ej. usuario@equipo.local).',
      );
    }

    const remoteCmd =
        'sudo -n /usr/bin/apt-get update < /dev/null && '
        'sudo -n /usr/bin/apt-get -y upgrade < /dev/null';

    try {
      final process = await Process.start(
        'ssh',
        [..._baseSshArgs(target, device.sshPort), remoteCmd],
      );

      final stderrBuffer = StringBuffer();

      final stdoutFuture = process.stdout
          .transform(const SystemEncoding().decoder)
          .listen((chunk) {
        for (final line in chunk.split('\n')) {
          if (line.trim().isNotEmpty) onLine(line);
        }
      }).asFuture<void>();

      final stderrFuture = process.stderr
          .transform(const SystemEncoding().decoder)
          .listen((chunk) {
        stderrBuffer.write(chunk);
        for (final line in chunk.split('\n')) {
          if (line.trim().isNotEmpty) onLine(line);
        }
      }).asFuture<void>();

      final exitCode = await process.exitCode;
      await Future.wait([stdoutFuture, stderrFuture]);

      final errText = stderrBuffer.toString().trim();
      final lowerErr = errText.toLowerCase();
      final needsSudo = lowerErr.contains('a password is required') ||
          lowerErr.contains('se requiere una contraseña') ||
          lowerErr.contains('password is required') ||
          lowerErr.contains('no tty present') ||
          lowerErr.contains('not allowed to execute');

      if (exitCode == 0) {
        return SshPowerActionResult(
          success: true,
          message: 'Actualización completada correctamente en $target.',
        );
      }

      if (needsSudo) {
        return const SshPowerActionResult(
          success: false,
          needsPasswordlessSudoHint: true,
          message:
              'El equipo remoto requiere permisos sudo sin contraseña para actualizar en 1 clic.',
        );
      }

      return SshPowerActionResult(
        success: false,
        message: errText.isNotEmpty
            ? _friendlySshError(errText)
            : 'La actualización terminó con código $exitCode.',
      );
    } catch (e) {
      return SshPowerActionResult(
        success: false,
        message: 'Error lanzando la actualización SSH: $e',
      );
    }
  }

  /// Opens an interactive Ubuntu terminal window connected via SSH.
  /// When [runUpgrade] is true, runs interactive system upgrade (asking for sudo
  /// password safely inside the terminal) and pauses at the end so output stays readable.
  Future<SshPowerActionResult> openInteractiveTerminal(
    NetworkDevice device, {
    bool runUpgrade = false,
  }) async {
    final target = resolveTarget(device);
    if (target.isEmpty) {
      return const SshPowerActionResult(
        success: false,
        message: 'Configura el destino SSH (ej. usuario@equipo.local).',
      );
    }

    const upgradeRemoteScript =
        'if command -v apt >/dev/null 2>&1; then '
        '  sudo apt update && sudo apt upgrade; '
        'elif command -v dnf >/dev/null 2>&1; then '
        '  sudo dnf upgrade; '
        'elif command -v pacman >/dev/null 2>&1; then '
        '  sudo pacman -Syu; '
        'else '
        '  echo "Gestor de paquetes no soportado"; '
        'fi; '
        'echo ""; read -r -p "Actualización finalizada. Pulsa Enter para cerrar..." _';

    final sshArgs = runUpgrade
        ? ['ssh', '-t', '-p', '${device.sshPort}', target, upgradeRemoteScript]
        : ['ssh', '-p', '${device.sshPort}', target];

    final terminalCmd = await _findTerminalCommand(sshArgs);
    if (terminalCmd == null) {
      return const SshPowerActionResult(
        success: false,
        message:
            'No se encontró un emulador de terminal compatible (gnome-terminal, kgx, konsole, xfce4-terminal...).',
      );
    }

    try {
      await Process.start(
        terminalCmd.executable,
        terminalCmd.args,
        mode: ProcessStartMode.detached,
      );
      return SshPowerActionResult(
        success: true,
        message: runUpgrade
            ? 'Terminal abierta para actualizar $target.'
            : 'Terminal SSH abierta hacia $target.',
      );
    } catch (e) {
      return SshPowerActionResult(
        success: false,
        message: 'No se pudo abrir la terminal: $e',
      );
    }
  }

  /// Opens an interactive Ubuntu terminal over SSH to install (if needed) and
  /// enable `unattended-upgrades` cleanly on a remote Ubuntu/Debian host.
  Future<SshPowerActionResult> openUnattendedUpgradesSetupTerminal(
    NetworkDevice device,
  ) async {
    final target = resolveTarget(device);
    if (target.isEmpty) {
      return const SshPowerActionResult(
        success: false,
        message: 'Configura el destino SSH (ej. usuario@equipo.local).',
      );
    }

    const setupScript =
        'sudo apt update && '
        'sudo apt install -y unattended-upgrades && '
        'printf \'APT::Periodic::Update-Package-Lists "1";\\nAPT::Periodic::Unattended-Upgrade "1";\\n\' | '
        'sudo tee /etc/apt/apt.conf.d/20auto-upgrades >/dev/null && '
        'sudo systemctl enable --now apt-daily.timer apt-daily-upgrade.timer && '
        'echo "" && echo "✅ unattended-upgrades activado correctamente:" && '
        'apt-config dump APT::Periodic::Unattended-Upgrade; '
        'echo ""; read -r -p "Pulsa Enter para cerrar..." _';

    final sshArgs = ['ssh', '-t', '-p', '${device.sshPort}', target, setupScript];
    final terminalCmd = await _findTerminalCommand(sshArgs);
    if (terminalCmd == null) {
      return const SshPowerActionResult(
        success: false,
        message: 'No se encontró un emulador de terminal compatible.',
      );
    }

    try {
      await Process.start(
        terminalCmd.executable,
        terminalCmd.args,
        mode: ProcessStartMode.detached,
      );
      return SshPowerActionResult(
        success: true,
        message:
            'Terminal abierta para instalar/activar unattended-upgrades en $target.',
      );
    } catch (e) {
      return SshPowerActionResult(
        success: false,
        message: 'No se pudo abrir la terminal: $e',
      );
    }
  }

  Future<({String executable, List<String> args})?> _findTerminalCommand(
    List<String> commandArgs,
  ) async {
    final candidates = <({String bin, List<String> Function(List<String>) build})>[
      (bin: 'ptyxis', build: (c) => ['--new-window', '--', ...c]),
      (bin: 'gnome-terminal', build: (c) => ['--', ...c]),
      (bin: 'kgx', build: (c) => ['--', ...c]),
      (bin: 'konsole', build: (c) => ['-e', ...c]),
      (bin: 'xfce4-terminal', build: (c) => ['-x', ...c]),
      (bin: 'tilix', build: (c) => ['-e', ...c]),
      (bin: 'terminator', build: (c) => ['-x', ...c]),
      (bin: 'alacritty', build: (c) => ['-e', ...c]),
      (bin: 'kitty', build: (c) => [...c]),
      (bin: 'x-terminal-emulator', build: (c) => ['-e', ...c]),
    ];

    for (final c in candidates) {
      try {
        final which = await Process.run('which', [c.bin]);
        if (which.exitCode == 0 &&
            which.stdout.toString().trim().isNotEmpty) {
          return (executable: c.bin, args: c.build(commandArgs));
        }
      } catch (_) {}
    }
    return null;
  }

  Future<SshPowerActionResult> _runPowerCommand({
    required NetworkDevice device,
    required String actionLabel,
    required String remoteCommand,
  }) async {
    final target = resolveTarget(device);
    if (target.isEmpty) {
      return const SshPowerActionResult(
        success: false,
        message: 'Configura el destino SSH (ej. usuario@equipo.local).',
      );
    }

    try {
      final res = await Process.run(
        'ssh',
        [..._baseSshArgs(target, device.sshPort), remoteCommand],
      ).timeout(const Duration(seconds: 12));

      // Exit code 0 or 255 (connection closed by remote host while rebooting/powering off)
      // when stderr doesn't report an auth/permission refusal.
      final stderrText = res.stderr.toString().trim();
      final lowerErr = stderrText.toLowerCase();
      final denied = lowerErr.contains('password') ||
          lowerErr.contains('interactive authentication') ||
          lowerErr.contains('permission denied') ||
          lowerErr.contains('not permitted') ||
          lowerErr.contains('polkit');

      if (!denied && (res.exitCode == 0 || res.exitCode == 255)) {
        return SshPowerActionResult(
          success: true,
          message: 'Orden de $actionLabel enviada a $target.',
        );
      }

      if (denied) {
        return SshPowerActionResult(
          success: false,
          needsPasswordlessSudoHint: true,
          message:
              'El equipo remoto requiere permisos sin contraseña para $actionLabel.',
        );
      }

      return SshPowerActionResult(
        success: false,
        message: stderrText.isNotEmpty
            ? _friendlySshError(stderrText)
            : 'No se pudo ejecutar el $actionLabel (código ${res.exitCode}).',
      );
    } on TimeoutException {
      return SshPowerActionResult(
        success: false,
        message: 'Tiempo de espera agotado al enviar $actionLabel a $target.',
      );
    } catch (e) {
      return SshPowerActionResult(
        success: false,
        message: 'Error ejecutando ssh: $e',
      );
    }
  }

  String _friendlySshError(String stderr) {
    final lower = stderr.toLowerCase();
    if (lower.contains('permission denied')) {
      return 'Autenticación SSH rechazada (verifica tu clave pública en el equipo remoto).';
    }
    if (lower.contains('could not resolve hostname')) {
      return 'No se pudo resolver el nombre del equipo (.local / DNS).';
    }
    if (lower.contains('connection refused')) {
      return 'Conexión rechazada (¿está el servicio sshd activo?).';
    }
    if (lower.contains('timed out') || lower.contains('no route to host')) {
      return 'Equipo inaccesible por SSH.';
    }
    final firstLine = stderr.split('\n').first.trim();
    return firstLine.length > 120 ? '${firstLine.substring(0, 120)}...' : firstLine;
  }
}
