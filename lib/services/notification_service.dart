import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:mailer/mailer.dart';
import 'package:mailer/smtp_server.dart';

import '../models/app_config.dart';
import '../models/device.dart';

class NotificationDeliveryResult {
  const NotificationDeliveryResult({
    required this.channel,
    required this.success,
    required this.message,
  });

  final String channel;
  final bool success;
  final String message;
}

class NotificationService {
  NotificationService();

  Future<NotificationDeliveryResult> sendDesktopNotification({
    required String title,
    required String body,
    bool critical = false,
  }) async {
    try {
      final res = await Process.run('notify-send', [
        '-u',
        critical ? 'critical' : 'normal',
        '-a',
        'NetRadar',
        '-i',
        critical ? 'dialog-warning' : 'network-wireless',
        title,
        body,
      ]);
      if (res.exitCode == 0) {
        return const NotificationDeliveryResult(
          channel: 'Escritorio Ubuntu',
          success: true,
          message: 'Notificación de escritorio enviada.',
        );
      }
      return NotificationDeliveryResult(
        channel: 'Escritorio Ubuntu',
        success: false,
        message: 'notify-send falló: ${res.stderr}',
      );
    } catch (e) {
      return NotificationDeliveryResult(
        channel: 'Escritorio Ubuntu',
        success: false,
        message: 'No se pudo ejecutar notify-send: $e',
      );
    }
  }

  Future<NotificationDeliveryResult> sendTelegramMessage({
    required TelegramConfig config,
    required String htmlMessage,
  }) async {
    if (!config.isConfigured) {
      return const NotificationDeliveryResult(
        channel: 'Telegram',
        success: false,
        message: 'Telegram no está configurado (falta Bot Token o Chat ID).',
      );
    }

    try {
      final token = config.botToken.trim();
      final uri = Uri.parse('https://api.telegram.org/bot$token/sendMessage');
      final response = await http
          .post(
            uri,
            body: {
              'chat_id': config.chatId.trim(),
              'text': htmlMessage,
              'parse_mode': 'HTML',
              'disable_web_page_preview': 'true',
            },
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        return const NotificationDeliveryResult(
          channel: 'Telegram',
          success: true,
          message: 'Mensaje enviado correctamente por Telegram.',
        );
      }

      String detail = 'HTTP ${response.statusCode}';
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['description'] != null) {
          detail = '${response.statusCode}: ${decoded['description']}';
        }
      } catch (_) {}

      return NotificationDeliveryResult(
        channel: 'Telegram',
        success: false,
        message: 'Error Telegram ($detail)',
      );
    } catch (e) {
      return NotificationDeliveryResult(
        channel: 'Telegram',
        success: false,
        message: 'Error conectando con Telegram: $e',
      );
    }
  }

  Future<NotificationDeliveryResult> sendSmtpEmail({
    required SmtpConfig config,
    required String subject,
    required String plainText,
    required String htmlBody,
  }) async {
    if (!config.isConfigured) {
      return const NotificationDeliveryResult(
        channel: 'SMTP',
        success: false,
        message: 'SMTP no está configurado correctamente.',
      );
    }

    final recipients = config.recipientList;
    if (recipients.isEmpty) {
      return const NotificationDeliveryResult(
        channel: 'SMTP',
        success: false,
        message: 'No hay destinatarios de correo válidos.',
      );
    }

    try {
      final smtpServer = SmtpServer(
        config.host.trim(),
        port: config.port,
        ssl: config.useSsl,
        allowInsecure: config.allowInsecure,
        username: config.username.trim().isEmpty ? null : config.username.trim(),
        password: config.password.isEmpty ? null : config.password,
      );

      final sender = config.fromAddress.trim().isNotEmpty
          ? config.fromAddress.trim()
          : config.username.trim();

      final message = Message()
        ..from = Address(sender, 'NetRadar')
        ..recipients.addAll(recipients)
        ..subject = subject
        ..text = plainText
        ..html = htmlBody;

      await send(message, smtpServer).timeout(const Duration(seconds: 20));
      return NotificationDeliveryResult(
        channel: 'SMTP',
        success: true,
        message: 'Correo enviado a ${recipients.join(", ")}.',
      );
    } catch (e) {
      return NotificationDeliveryResult(
        channel: 'SMTP',
        success: false,
        message: 'Error SMTP: $e',
      );
    }
  }

  Future<List<NotificationDeliveryResult>> notifyIntruder({
    required AppConfig config,
    required NetworkDevice intruder,
    required List<NetworkDevice> onlineDevices,
    required String subnet,
    String? possibleMatchHint,
  }) async {
    final results = <NotificationDeliveryResult>[];
    final nowStr = _formatTimestamp(DateTime.now());

    if (config.desktopNotificationsEnabled) {
      results.add(
        await sendDesktopNotification(
          title: '⚠️ Intruso detectado en $subnet',
          body:
              'IP: ${intruder.ip}\nMAC: ${intruder.mac}\nFabricante: ${intruder.vendor}${possibleMatchHint != null ? "\n💡 Posible cambio de MAC: $possibleMatchHint" : ""}',
          critical: true,
        ),
      );
    }

    if (config.telegram.enabled && config.telegram.isConfigured) {
      final summaryBuffer = StringBuffer();
      if (config.telegram.includeConnectedSummary) {
        final top = onlineDevices.take(25).toList();
        for (final d in top) {
          final mark = d.isAuthorized ? '✅' : '🚨';
          summaryBuffer.writeln(
            '$mark ${_escapeHtml(d.ip.padRight(14))} ${_escapeHtml(d.mac)}  ${_escapeHtml(d.displayName)}',
          );
        }
      }

      final hintHtml = possibleMatchHint != null
          ? '\n<b>💡 Posible rotación de MAC de:</b> ${_escapeHtml(possibleMatchHint)}'
          : '';

      final html = '''
<b>🚨 NetRadar — Dispositivo NO autorizado</b>

<b>IP:</b> <code>${_escapeHtml(intruder.ip)}</code>
<b>MAC:</b> <code>${_escapeHtml(intruder.mac)}</code>
<b>Fabricante:</b> ${_escapeHtml(intruder.vendor)}${intruder.isRandomizedMac ? ' (MAC Privada)' : ''}
<b>Red:</b> ${_escapeHtml(subnet)}
<b>Hora:</b> $nowStr$hintHtml${config.telegram.includeConnectedSummary ? '\n\n<b>Conectados ahora (${onlineDevices.length}):</b>\n<pre>${summaryBuffer.toString().trim()}</pre>' : ''}
''';
      results.add(
        await sendTelegramMessage(config: config.telegram, htmlMessage: html),
      );
    }

    if (config.smtp.enabled && config.smtp.isConfigured) {
      final subject =
          '[NetRadar] Dispositivo NO autorizado: ${intruder.mac} (${intruder.ip})';
      final rowsHtml = onlineDevices
          .map(
            (d) =>
                '<tr><td>${d.isAuthorized ? "✅ Autorizado" : "🚨 Desconocido"}</td>'
                '<td><code>${_escapeHtml(d.ip)}</code></td>'
                '<td><code>${_escapeHtml(d.mac)}</code></td>'
                '<td>${_escapeHtml(d.displayName)}</td></tr>',
          )
          .join('\n');

      final hintBlockHtml = possibleMatchHint != null
          ? '<p style="background:#fef3c7;border:1px solid #f59e0b;padding:10px;border-radius:6px;"><b>💡 Posible rotación de MAC de:</b> ${_escapeHtml(possibleMatchHint)}</p>'
          : '';

      final htmlBody = '''
<div style="font-family: sans-serif; color: #1f2937;">
  <h2 style="color: #dc2626;">🚨 Nuevo dispositivo NO autorizado detectado</h2>
  $hintBlockHtml
  <ul>
    <li><b>IP Local:</b> <code>${_escapeHtml(intruder.ip)}</code></li>
    <li><b>Dirección MAC:</b> <code>${_escapeHtml(intruder.mac)}</code></li>
    <li><b>Fabricante:</b> ${_escapeHtml(intruder.vendor)}</li>
    <li><b>Red:</b> ${_escapeHtml(subnet)}</li>
    <li><b>Fecha y hora:</b> $nowStr</li>
  </ul>
  <h3>Dispositivos conectados actualmente (${onlineDevices.length})</h3>
  <table border="1" cellpadding="6" cellspacing="0" style="border-collapse: collapse; font-size: 13px;">
    <tr style="background:#f3f4f6;"><th>Estado</th><th>IP</th><th>MAC</th><th>Dispositivo</th></tr>
    $rowsHtml
  </table>
</div>
''';

      final plainText = '''
NetRadar - Nuevo dispositivo NO autorizado detectado

IP Local: ${intruder.ip}
MAC: ${intruder.mac}
Fabricante: ${intruder.vendor}
Red: $subnet
Fecha: $nowStr${possibleMatchHint != null ? "\nPosible rotación de MAC de: $possibleMatchHint" : ""}
Dispositivos conectados actualmente: ${onlineDevices.length}
''';

      results.add(
        await sendSmtpEmail(
          config: config.smtp,
          subject: subject,
          plainText: plainText,
          htmlBody: htmlBody,
        ),
      );
    }

    return results;
  }

  Future<List<NotificationDeliveryResult>> notifyCriticalOffline({
    required AppConfig config,
    required NetworkDevice device,
  }) async {
    final results = <NotificationDeliveryResult>[];
    final nowStr = _formatTimestamp(DateTime.now());

    if (config.desktopNotificationsEnabled) {
      results.add(
        await sendDesktopNotification(
          title: '🔴 Dispositivo crítico sin conexión',
          body: '${device.displayName} (${device.ip} / ${device.mac}) no responde.',
          critical: true,
        ),
      );
    }

    if (config.telegram.enabled && config.telegram.isConfigured) {
      final html = '''
<b>🔴 NetRadar — Dispositivo crítico desconectado</b>

<b>Nombre:</b> ${_escapeHtml(device.displayName)}
<b>IP habitual:</b> <code>${_escapeHtml(device.ip)}</code>
<b>MAC:</b> <code>${_escapeHtml(device.mac)}</code>
<b>Hora:</b> $nowStr
''';
      results.add(
        await sendTelegramMessage(config: config.telegram, htmlMessage: html),
      );
    }

    if (config.smtp.enabled && config.smtp.isConfigured) {
      results.add(
        await sendSmtpEmail(
          config: config.smtp,
          subject: '[NetRadar] Crítico sin conexión: ${device.displayName}',
          plainText:
              'El dispositivo crítico ${device.displayName} (${device.ip} / ${device.mac}) ha dejado de responder a las $nowStr.',
          htmlBody:
              '<p>El dispositivo crítico <b>${_escapeHtml(device.displayName)}</b> (<code>${_escapeHtml(device.ip)}</code> / <code>${_escapeHtml(device.mac)}</code>) ha dejado de responder a las $nowStr.</p>',
        ),
      );
    }

    return results;
  }

  Future<List<NotificationDeliveryResult>> notifyDeviceStatusChange({
    required AppConfig config,
    required NetworkDevice device,
    required bool connected,
  }) async {
    final results = <NotificationDeliveryResult>[];
    final nowStr = _formatTimestamp(DateTime.now());
    final statusEmoji = connected ? '🟢' : '⚪';
    final statusVerb = connected ? 'se ha conectado' : 'se ha desconectado';
    final statusTitle =
        connected ? 'Dispositivo conectado' : 'Dispositivo desconectado';

    if (device.notifyViaDesktop && config.desktopNotificationsEnabled) {
      results.add(
        await sendDesktopNotification(
          title: '$statusEmoji ${device.displayName} $statusVerb',
          body:
              'IP: ${device.ip.isEmpty ? "—" : device.ip}\nMAC: ${device.mac}\nHora: $nowStr',
          critical: false,
        ),
      );
    }

    if (device.notifyViaTelegram &&
        config.telegram.enabled &&
        config.telegram.isConfigured) {
      final html = '''
<b>$statusEmoji NetRadar — $statusTitle</b>

<b>Dispositivo:</b> ${_escapeHtml(device.displayName)}
<b>Categoría:</b> ${_escapeHtml(device.category.label)}
<b>IP:</b> <code>${_escapeHtml(device.ip.isEmpty ? "—" : device.ip)}</code>
<b>MAC:</b> <code>${_escapeHtml(device.mac)}</code>
<b>Hora:</b> $nowStr
''';
      results.add(
        await sendTelegramMessage(config: config.telegram, htmlMessage: html),
      );
    }

    if (device.notifyViaEmail &&
        config.smtp.enabled &&
        config.smtp.isConfigured) {
      final accent = connected ? '#059669' : '#475569';
      results.add(
        await sendSmtpEmail(
          config: config.smtp,
          subject: '[NetRadar] $statusEmoji ${device.displayName} $statusVerb',
          plainText:
              '${device.displayName} $statusVerb en tu red.\nIP: ${device.ip}\nMAC: ${device.mac}\nHora: $nowStr',
          htmlBody: '''
<div style="font-family: sans-serif; color: #1f2937;">
  <h2 style="color: $accent;">$statusEmoji $statusTitle</h2>
  <ul>
    <li><b>Dispositivo:</b> ${_escapeHtml(device.displayName)}</li>
    <li><b>Categoría:</b> ${_escapeHtml(device.category.label)}</li>
    <li><b>IP Local:</b> <code>${_escapeHtml(device.ip.isEmpty ? "—" : device.ip)}</code></li>
    <li><b>MAC:</b> <code>${_escapeHtml(device.mac)}</code></li>
    <li><b>Hora:</b> $nowStr</li>
  </ul>
</div>
''',
        ),
      );
    }

    return results;
  }

  Future<List<NotificationDeliveryResult>> notifyPendingUpdates({
    required AppConfig config,
    required NetworkDevice device,
    required int totalUpdates,
    required int securityUpdates,
    required bool rebootRequired,
  }) async {
    final results = <NotificationDeliveryResult>[];
    final nowStr = _formatTimestamp(DateTime.now());
    final secText =
        securityUpdates > 0 ? ' ($securityUpdates de seguridad)' : '';
    final rebootText = rebootRequired ? ' • Reinicio requerido' : '';

    if (device.updatesNotifyViaDesktop && config.desktopNotificationsEnabled) {
      results.add(
        await sendDesktopNotification(
          title: '🟡 ${device.displayName}: $totalUpdates updates pendientes',
          body:
              'Destino SSH: ${device.sshTarget}\nPendientes: $totalUpdates$secText$rebootText\nUmbral configurado: ≥ ${device.updatesAlertThreshold}',
          critical: securityUpdates > 0,
        ),
      );
    }

    if (device.updatesNotifyViaTelegram &&
        config.telegram.enabled &&
        config.telegram.isConfigured) {
      final html = '''
<b>🟡 NetRadar — Actualizaciones pendientes</b>

<b>Equipo:</b> ${_escapeHtml(device.displayName)}
<b>SSH:</b> <code>${_escapeHtml(device.sshTarget)}</code>
<b>IP:</b> <code>${_escapeHtml(device.ip.isEmpty ? "—" : device.ip)}</code>
<b>Pendientes:</b> <b>$totalUpdates</b>${_escapeHtml(secText)} (umbral ≥ ${device.updatesAlertThreshold})${rebootRequired ? '\n<b>Reinicio requerido:</b> Sí' : ''}
<b>Hora:</b> $nowStr
''';
      results.add(
        await sendTelegramMessage(config: config.telegram, htmlMessage: html),
      );
    }

    if (device.updatesNotifyViaEmail &&
        config.smtp.enabled &&
        config.smtp.isConfigured) {
      results.add(
        await sendSmtpEmail(
          config: config.smtp,
          subject:
              '[NetRadar] 🟡 ${device.displayName}: $totalUpdates actualizaciones pendientes',
          plainText:
              'El equipo ${device.displayName} (${device.sshTarget} / ${device.ip}) tiene $totalUpdates actualizaciones pendientes$secText$rebootText (umbral configurado: >= ${device.updatesAlertThreshold}).\nHora: $nowStr',
          htmlBody: '''
<div style="font-family: sans-serif; color: #1f2937;">
  <h2 style="color: #d97706;">🟡 Actualizaciones pendientes en ${_escapeHtml(device.displayName)}</h2>
  <ul>
    <li><b>Equipo:</b> ${_escapeHtml(device.displayName)}</li>
    <li><b>Destino SSH:</b> <code>${_escapeHtml(device.sshTarget)}</code></li>
    <li><b>IP Local:</b> <code>${_escapeHtml(device.ip.isEmpty ? "—" : device.ip)}</code></li>
    <li><b>Actualizaciones pendientes:</b> <b>$totalUpdates</b>${_escapeHtml(secText)}</li>
    <li><b>Umbral configurado:</b> ≥ ${device.updatesAlertThreshold}</li>${rebootRequired ? '<li><b>Reinicio requerido:</b> Sí</li>' : ''}
    <li><b>Fecha y hora:</b> $nowStr</li>
  </ul>
</div>
''',
        ),
      );
    }

    return results;
  }

  String _escapeHtml(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  String _formatTimestamp(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year;
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$d/$m/$y $h:$min:$s';
  }
}
