import 'dart:io';

class AutostartService {
  AutostartService();

  static const String desktopFileName = 'com.netradar.net_radar.desktop';

  Directory get _autostartDir {
    final xdgConfig = Platform.environment['XDG_CONFIG_HOME'];
    final home = Platform.environment['HOME'] ?? '/tmp';
    final base = (xdgConfig != null && xdgConfig.trim().isNotEmpty)
        ? xdgConfig.trim()
        : '$home/.config';
    return Directory('$base/autostart');
  }

  File get autostartFile => File('${_autostartDir.path}/$desktopFileName');

  String get autostartFilePath => autostartFile.path;

  Future<bool> isEnabled() async {
    try {
      if (!await autostartFile.exists()) return false;
      final content = await autostartFile.readAsString();
      if (content.contains('X-GNOME-Autostart-enabled=false') ||
          content.contains('Hidden=true')) {
        return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> setEnabled(bool enabled, {bool startMinimized = true}) async {
    if (!enabled) {
      if (await autostartFile.exists()) {
        await autostartFile.delete();
      }
      return;
    }

    if (!await _autostartDir.exists()) {
      await _autostartDir.create(recursive: true);
    }

    final executable = Platform.resolvedExecutable;
    final quotedExec = executable.contains(' ') ? '"$executable"' : executable;
    final execLine = startMinimized ? '$quotedExec --minimized' : quotedExec;

    final content = '''[Desktop Entry]
Version=1.0
Type=Application
Name=NetRadar
GenericName=Monitor de Red Local
Comment=Radar interactivo de dispositivos en red local con alertas Telegram y SMTP
Exec=$execLine
Icon=com.netradar.net_radar
Terminal=false
Categories=Network;System;Monitor;Security;
StartupWMClass=com.netradar.net_radar
X-GNOME-Autostart-enabled=true
X-GNOME-Autostart-Delay=10
''';

    await autostartFile.writeAsString(content);
  }
}
