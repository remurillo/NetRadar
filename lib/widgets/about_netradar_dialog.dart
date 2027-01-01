import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

class AboutNetRadarDialog extends StatelessWidget {
  const AboutNetRadarDialog({super.key});

  static const String appVersion = '1.0.0';
  static const String cucuUrl = 'https://cucusoftware.com/';
  static const String webUrl = 'https://cucusoftware.com/netradar/';
  static const String helpUrl = 'https://cucusoftware.com/netradar/ayuda';
  static const String githubUrl = 'https://github.com/remurillo/NetRadar';
  static const String forumUrl = 'https://foro.cucusoftware.com/';

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const AboutNetRadarDialog(),
    );
  }

  static const List<(String name, String version, String license, String purpose)>
      _dartDependencies = [
    (
      'Flutter & Dart SDK',
      '3.x',
      'BSD-3-Clause',
      'Framework de interfaz nativa Linux GTK y runtime compilado'
    ),
    (
      'material_ui',
      '1.1.0',
      'BSD-3-Clause',
      'Componentes de interfaz Material en Flutter'
    ),
    (
      'http',
      '1.7.0',
      'BSD-3-Clause',
      'Envío de notificaciones a la API de bots de Telegram y consultas HTTP'
    ),
    (
      'mailer',
      '7.4.0',
      'MIT',
      'Cliente SMTP (STARTTLS / SSL) para alertas por correo electrónico'
    ),
    (
      'file_selector',
      '1.1.0',
      'BSD-3-Clause',
      'Diálogos nativos para importar y exportar listas de dispositivos'
    ),
    (
      'cupertino_icons',
      '1.0.8',
      'MIT',
      'Iconos complementarios de interfaz'
    ),
  ];

  static const List<(String name, String license, String purpose)>
      _externalTools = [
    (
      'GTK 3 (libgtk-3)',
      'LGPL-2.1+',
      'Ventana nativa de escritorio Linux'
    ),
    (
      'libayatana-appindicator3',
      'LGPL-2.1 / LGPL-3.0',
      'Icono persistente en la bandeja del sistema de Ubuntu / GNOME'
    ),
    (
      'libnotify-bin (notify-send)',
      'LGPL-2.1+',
      'Notificaciones nativas de escritorio'
    ),
    (
      'iproute2 & iputils-ping',
      'GPL-2.0 / BSD',
      'Tabla de vecinos ARP (ip neigh) y comprobación de conectividad sin sudo'
    ),
    (
      'OpenSSH (ssh)',
      'OpenSSH (BSD/ISC)',
      'Comprobación de actualizaciones pendientes, terminal y control remoto SSH'
    ),
    (
      'avahi-utils (opcional)',
      'LGPL-2.1+',
      'Resolución de nombres y servicios mDNS / Bonjour en la herramienta Identificar'
    ),
    (
      'nmap / arp-scan (opcionales)',
      'NPSL / GPL-3.0',
      'Motores alternativos de escaneo si el usuario decide activarlos en Ajustes'
    ),
  ];

  Future<void> _openUrl(BuildContext context, String url) async {
    try {
      await Process.start('xdg-open', [url], mode: ProcessStartMode.detached);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Enlace copiado al portapapeles: $url')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.asset(
              'assets/icon/net_radar_icon.png',
              width: 40,
              height: 40,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Acerca de NetRadar',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                ),
                Text(
                  'Versión $appVersion · Radar interactivo de red local · GNU GPLv3',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 660,
        height: 430,
        child: DefaultTabController(
          length: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TabBar(
                indicatorColor: AppTheme.cyan,
                labelColor: AppTheme.cyan,
                unselectedLabelColor: AppTheme.textSecondary,
                tabs: [
                  Tab(text: 'Información y Enlaces'),
                  Tab(text: 'Terceros y Licencias'),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: TabBarView(
                  children: [
                    // Pestaña 1: Información y enlaces oficiales
                    SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'NetRadar es una aplicación de escritorio Open Source para Ubuntu y Linux que monitoriza tu red local (Wi-Fi y Ethernet) con un radar interactivo a 60 FPS, detección de intrusos y rotación de MAC privada, alertas multi-canal (Telegram, SMTP y escritorio) y control remoto SSH de equipos Linux.',
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.5,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: const [
                              _FeatureChip(
                                icon: Icons.radar_rounded,
                                label: 'Radar 60 FPS',
                              ),
                              _FeatureChip(
                                icon: Icons.shield_outlined,
                                label: 'Sin sudo',
                              ),
                              _FeatureChip(
                                icon: Icons.notifications_active_outlined,
                                label: 'Telegram · SMTP · Escritorio',
                              ),
                              _FeatureChip(
                                icon: Icons.terminal_rounded,
                                label: 'Actualizaciones SSH',
                              ),
                              _FeatureChip(
                                icon: Icons.lock_open_rounded,
                                label: 'GNU GPLv3',
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppTheme.bgDark,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text(
                                      'Un programa de ',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () => _openUrl(context, cucuUrl),
                                      child: const Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 2,
                                          vertical: 1,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'cucusoftware.com',
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w700,
                                                color: AppTheme.cyan,
                                                decoration:
                                                    TextDecoration.underline,
                                                decorationColor: AppTheme.cyan,
                                              ),
                                            ),
                                            SizedBox(width: 4),
                                            Icon(
                                              Icons.open_in_new_rounded,
                                              size: 13,
                                              color: AppTheme.cyan,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Copyright © 2026 Robert Eduardo Murillo Orellana (Cucu Software).\n'
                                  'Software libre 100 % Open Source bajo licencia GNU General Public License v3.0 (GPL-3.0-only). Sin anuncios, sin telemetría y con datos guardados exclusivamente en local (~/.config/net_radar/).',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.45,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Enlaces oficiales',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                icon: const Icon(Icons.apps_rounded, size: 16),
                                label: const Text('cucusoftware.com'),
                                onPressed: () => _openUrl(context, cucuUrl),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.language_rounded, size: 16),
                                label: const Text('Web de NetRadar'),
                                onPressed: () => _openUrl(context, webUrl),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.help_outline_rounded, size: 16),
                                label: const Text('Centro de Ayuda'),
                                onPressed: () => _openUrl(context, helpUrl),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.code_rounded, size: 16),
                                label: const Text('GitHub (GPLv3)'),
                                onPressed: () => _openUrl(context, githubUrl),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.forum_outlined, size: 16),
                                label: const Text('Foro Cucu Software'),
                                onPressed: () => _openUrl(context, forumUrl),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Pestaña 2: Terceros y Licencias
                    SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Paquetes Dart / Flutter integrados',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (final dep in _dartDependencies)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.cyan.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      dep.$3,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.cyan,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${dep.$1} (${dep.$2}) — ${dep.$4}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const Divider(height: 20),
                          const Text(
                            'Herramientas del sistema y utilidades externas',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          for (final ext in _externalTools)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppTheme.amber.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      ext.$2,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.amber,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${ext.$1} — ${ext.$3}',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          const SizedBox(height: 8),
                          const Text(
                            'Todos los nombres y marcas mencionadas (Linux®, Ubuntu®, Debian®, Telegram…) pertenecen a sus respectivos propietarios. NetRadar es un proyecto independiente de Cucu Software sin afiliación oficial con ellos.',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        OutlinedButton.icon(
          onPressed: () {
            showLicensePage(
              context: context,
              applicationName: 'NetRadar',
              applicationVersion: appVersion,
              applicationIcon: Padding(
                padding: const EdgeInsets.all(8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    'assets/icon/net_radar_icon.png',
                    width: 48,
                    height: 48,
                  ),
                ),
              ),
              applicationLegalese:
                  'NetRadar · Software libre bajo licencia GNU GPLv3 (GPL-3.0-only)\n'
                  'Copyright © 2026 Robert Eduardo Murillo Orellana (Cucu Software)\n'
                  'https://cucusoftware.com/netradar/',
            );
          },
          icon: const Icon(Icons.gavel_outlined, size: 17),
          label: const Text('Ver licencias completas'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

class _FeatureChip extends StatelessWidget {
  const _FeatureChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppTheme.surfaceElevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppTheme.cyan),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
