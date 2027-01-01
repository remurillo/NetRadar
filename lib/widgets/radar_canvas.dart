import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../models/device.dart';
import '../theme/app_theme.dart';

class RadarCanvas extends StatefulWidget {
  const RadarCanvas({
    super.key,
    required this.devices,
    required this.isScanning,
    this.scanProgress = 0.0,
    this.scanStatus = '',
    required this.showOffline,
    required this.subnetLabel,
    this.selectedMac,
    this.recentlyConnectedMacs = const {},
    required this.onSelectDevice,
  });

  final List<NetworkDevice> devices;
  final bool isScanning;
  final double scanProgress;
  final String scanStatus;
  final bool showOffline;
  final String subnetLabel;
  final String? selectedMac;
  final Set<String> recentlyConnectedMacs;
  final ValueChanged<NetworkDevice?> onSelectDevice;

  @override
  State<RadarCanvas> createState() => _RadarCanvasState();
}

class _RadarCanvasState extends State<RadarCanvas>
    with TickerProviderStateMixin {
  late final Ticker _sweepTicker;
  late final AnimationController _pulseController;
  final ValueNotifier<double> _sweepAngle = ValueNotifier<double>(0);
  final TransformationController _transformController =
      TransformationController();

  Duration _lastTick = Duration.zero;
  double _currentAngularSpeed = 1.05; // rad/s (smoothly lerps when scanning)
  String? _hoveredMac;

  // Layout cache so 1-second countdown ticks and scan progress never re-run collision physics
  String _cachedLayoutKey = '';
  List<_RadarNodePlacement> _cachedPlacements = const [];

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _sweepTicker = createTicker(_onSweepTick)..start();
  }

  void _onSweepTick(Duration elapsed) {
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final dt = ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.0, 0.05);
    _lastTick = elapsed;

    // Smoothly accelerate/decelerate without stopping or resetting the sweep
    final targetSpeed = widget.isScanning ? 2.55 : 1.05;
    _currentAngularSpeed += (targetSpeed - _currentAngularSpeed) * (dt * 4.5).clamp(0.0, 1.0);
    _sweepAngle.value = (_sweepAngle.value + _currentAngularSpeed * dt) % (2 * math.pi);
  }

  @override
  void dispose() {
    _sweepTicker.dispose();
    _sweepAngle.dispose();
    _pulseController.dispose();
    _transformController.dispose();
    super.dispose();
  }

  List<_RadarNodePlacement> _getPlacementsCached(Size size) {
    final buf = StringBuffer()
      ..write('${size.width.round()}x${size.height.round()}|${widget.showOffline}|');
    for (final d in widget.devices) {
      buf
        ..write(d.mac)
        ..write(d.isOnline ? '1' : '0')
        ..write(d.isAuthorized ? '1' : '0')
        ..write(d.isGateway ? '1' : '0')
        ..write(d.sshMonitorEnabled ? '1' : '0')
        ..write(d.pendingUpdatesCount ?? -1)
        ..write(d.rebootRequired ? '1' : '0')
        ..write(d.displayName)
        ..write(';');
    }
    final key = buf.toString();
    if (key != _cachedLayoutKey) {
      _cachedLayoutKey = key;
      _cachedPlacements = _computePlacements(size);
    }
    return _cachedPlacements;
  }

  void _zoomBy(double factor) {
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    final nextScale = (currentScale * factor).clamp(0.75, 2.5);
    final m = Matrix4.identity()..scaleByDouble(nextScale, nextScale, 1.0, 1.0);
    setState(() => _transformController.value = m);
  }

  void _resetZoom() {
    setState(() => _transformController.value = Matrix4.identity());
  }

  List<_RadarNodePlacement> _computePlacements(Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radarRadius = (math.min(size.width, size.height) / 2) - 48;
    if (radarRadius <= 40) return [];

    // Keep all rings strictly circular inside the painted radar disc
    final radiusX = radarRadius;
    final radiusY = radarRadius;

    final mutableNodes = <_MutableNode>[];
    final gateways = widget.devices.where((d) => d.isGateway).toList();
    final gateway = gateways.isNotEmpty ? gateways.first : null;

    if (gateway != null) {
      mutableNodes.add(
        _MutableNode(
          device: gateway,
          x: center.dx,
          y: center.dy,
          ringLevel: 0,
          fixed: true,
          halfW: _estimateHalfWidth(gateway),
          halfH: 42,
        ),
      );
    }

    final nonGateway =
        widget.devices.where((d) => d.mac != gateway?.mac).toList();

    final intruders =
        nonGateway.where((d) => d.isOnline && !d.isAuthorized).toList();
    final onlineAuth =
        nonGateway.where((d) => d.isOnline && d.isAuthorized).toList();
    final offlineAuth = widget.showOffline
        ? nonGateway.where((d) => !d.isOnline).toList()
        : <NetworkDevice>[];

    final hasIntruders = intruders.isNotEmpty;
    final hasOffline = offlineAuth.isNotEmpty;

    // 1. Active Intruders (innermost ring)
    if (hasIntruders) {
      _placeOnEllipse(
        nodes: mutableNodes,
        devices: intruders,
        center: center,
        rx: radiusX * 0.34,
        ry: radiusY * 0.34,
        ringLevel: 1,
        angleOffset: -math.pi / 2,
      );
    }

    // 2. Online Authorized devices — spread generously across 1 or 2 rings
    if (onlineAuth.isNotEmpty) {
      if (onlineAuth.length <= 8) {
        final factor = hasIntruders ? 0.64 : (hasOffline ? 0.52 : 0.68);
        _placeOnEllipse(
          nodes: mutableNodes,
          devices: onlineAuth,
          center: center,
          rx: radiusX * factor,
          ry: radiusY * factor,
          ringLevel: 2,
          angleOffset: -math.pi / 2 + 0.25,
        );
      } else {
        final innerCount = (onlineAuth.length * 0.42).floor().clamp(4, 7);
        final innerRingFactor = hasIntruders ? 0.54 : (hasOffline ? 0.40 : 0.46);
        final outerRingFactor = hasOffline ? 0.69 : 0.84;

        _placeOnEllipse(
          nodes: mutableNodes,
          devices: onlineAuth.sublist(0, innerCount),
          center: center,
          rx: radiusX * innerRingFactor,
          ry: radiusY * innerRingFactor,
          ringLevel: 2,
          angleOffset: -math.pi / 2 + 0.2,
        );
        _placeOnEllipse(
          nodes: mutableNodes,
          devices: onlineAuth.sublist(innerCount),
          center: center,
          rx: radiusX * outerRingFactor,
          ry: radiusY * outerRingFactor,
          ringLevel: 3,
          angleOffset: -math.pi / 2 + (math.pi / math.max(1, onlineAuth.length - innerCount)),
        );
      }
    }

    // 3. Offline known devices (outermost ring inside the radar disc)
    if (hasOffline) {
      _placeOnEllipse(
        nodes: mutableNodes,
        devices: offlineAuth,
        center: center,
        rx: radiusX * 0.92,
        ry: radiusY * 0.92,
        ringLevel: 4,
        angleOffset: -math.pi / 2,
      );
    }

    // 4. Iterative 2D bounding-box collision resolution clamped strictly inside radarRadius
    _resolveCollisions(mutableNodes, size, center, radarRadius);

    return mutableNodes
        .map(
          (n) => _RadarNodePlacement(
            device: n.device,
            position: Offset(n.x, n.y),
            ringLevel: n.ringLevel,
          ),
        )
        .toList();
  }

  double _estimateHalfWidth(NetworkDevice d) {
    final len = math.max(d.displayName.length, d.ip.length);
    // Compact actual visual width estimate (max box width is 144)
    final estimatedWidth = (len * 6.4 + 20).clamp(76.0, 144.0);
    return (estimatedWidth / 2) + 6;
  }

  void _placeOnEllipse({
    required List<_MutableNode> nodes,
    required List<NetworkDevice> devices,
    required Offset center,
    required double rx,
    required double ry,
    required int ringLevel,
    required double angleOffset,
  }) {
    if (devices.isEmpty) return;
    final step = (2 * math.pi) / devices.length;
    for (int i = 0; i < devices.length; i++) {
      final angle = angleOffset + (i * step);
      final d = devices[i];
      final twoLineName = d.displayName.length > 20;
      nodes.add(
        _MutableNode(
          device: d,
          x: center.dx + rx * math.cos(angle),
          y: center.dy + ry * math.sin(angle),
          ringLevel: ringLevel,
          fixed: false,
          halfW: _estimateHalfWidth(d),
          halfH: twoLineName ? 43 : 36,
        ),
      );
    }
  }

  void _resolveCollisions(
    List<_MutableNode> nodes,
    Size size,
    Offset center,
    double radarRadius,
  ) {
    const double marginX = 76;
    const double marginTop = 44;
    const double marginBottom = 48;
    const double padding = 8;
    final double maxRadial = radarRadius * 0.94;
    final double minRadial = math.max(72.0, radarRadius * 0.24);

    for (int iter = 0; iter < 60; iter++) {
      bool movedAny = false;

      for (int i = 0; i < nodes.length; i++) {
        for (int j = i + 1; j < nodes.length; j++) {
          final a = nodes[i];
          final b = nodes[j];

          final dx = b.x - a.x;
          final dy = b.y - a.y;
          final minDx = a.halfW + b.halfW + padding;
          final minDy = a.halfH + b.halfH + padding;

          final overlapX = minDx - dx.abs();
          final overlapY = minDy - dy.abs();

          if (overlapX > 0 && overlapY > 0) {
            movedAny = true;
            // Push along the axis of least penetration for natural, minimal displacement
            if (overlapX < overlapY) {
              final dir = dx == 0 ? (j.isEven ? 1.0 : -1.0) : dx.sign;
              final shift = (overlapX * 0.55) + 0.5;
              if (a.fixed) {
                b.x += dir * shift * 2;
              } else if (b.fixed) {
                a.x -= dir * shift * 2;
              } else {
                a.x -= dir * shift;
                b.x += dir * shift;
              }
            } else {
              final dir = dy == 0 ? (j.isEven ? 1.0 : -1.0) : dy.sign;
              final shift = (overlapY * 0.55) + 0.5;
              if (a.fixed) {
                b.y += dir * shift * 2;
              } else if (b.fixed) {
                a.y -= dir * shift * 2;
              } else {
                a.y -= dir * shift;
                b.y += dir * shift;
              }
            }
          }
        }
      }

      // Clamp all non-fixed nodes strictly inside the circular radar disc and viewport
      for (final n in nodes) {
        if (n.fixed) continue;

        final dxC = n.x - center.dx;
        final dyC = n.y - center.dy;
        final dist = math.sqrt(dxC * dxC + dyC * dyC);
        if (dist > maxRadial && dist > 0) {
          n.x = center.dx + (dxC / dist) * maxRadial;
          n.y = center.dy + (dyC / dist) * maxRadial;
        } else if (dist < minRadial && dist > 0) {
          n.x = center.dx + (dxC / dist) * minRadial;
          n.y = center.dy + (dyC / dist) * minRadial;
        }

        final minX = math.max(marginX, n.halfW);
        final maxX = math.max(minX, size.width - math.max(marginX, n.halfW));
        final minY = marginTop;
        final maxY = math.max(minY, size.height - marginBottom - n.halfH * 0.4);
        n.x = n.x.clamp(minX, maxX);
        n.y = n.y.clamp(minY, maxY);
      }

      if (!movedAny) break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final placements = _getPlacementsCached(size);
        final center = Offset(size.width / 2, size.height / 2);
        final maxRadius = (math.min(size.width, size.height) / 2) - 48;

        return GestureDetector(
          onTap: () => widget.onSelectDevice(null),
          child: Container(
            decoration: BoxDecoration(
              color: AppTheme.bgDark,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border),
              gradient: RadialGradient(
                center: Alignment.center,
                radius: 0.95,
                colors: [
                  AppTheme.cyan.withValues(alpha: 0.06),
                  AppTheme.bgDark,
                ],
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                children: [
                  // Interactive Zoomable / Pannable Radar Surface
                  Positioned.fill(
                    child: InteractiveViewer(
                      transformationController: _transformController,
                      minScale: 0.75,
                      maxScale: 2.5,
                      boundaryMargin: const EdgeInsets.all(140),
                      child: SizedBox(
                        width: size.width,
                        height: size.height,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            // Animated Radar Background & Sweep (isolated in RepaintBoundary for 60 FPS)
                            Positioned.fill(
                              child: RepaintBoundary(
                                child: AnimatedBuilder(
                                  animation: Listenable.merge(
                                    [_sweepAngle, _pulseController],
                                  ),
                                  builder: (context, _) {
                                    return CustomPaint(
                                      painter: _RadarPainter(
                                        sweepAngle: _sweepAngle.value,
                                        pulseValue: _pulseController.value,
                                        isScanning: widget.isScanning,
                                        maxRadius:
                                            maxRadius > 40 ? maxRadius : 40,
                                        placements: placements,
                                        selectedMac: widget.selectedMac,
                                        recentlyConnectedMacs:
                                            widget.recentlyConnectedMacs,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),

                            // Center placeholder if gateway not yet discovered
                            if (!placements.any((p) => p.ringLevel == 0))
                              Positioned(
                                left: center.dx - 24,
                                top: center.dy - 24,
                                child: Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppTheme.surfaceElevated,
                                    border: Border.all(
                                      color: AppTheme.cyan,
                                      width: 1.8,
                                    ),
                                  ),
                                  child: const Icon(
                                    Icons.router_rounded,
                                    color: AppTheme.cyan,
                                    size: 22,
                                  ),
                                ),
                              ),

                            // Interactive Device Nodes
                            for (final node in placements)
                              _buildNodeWidget(node),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Subnet label badge top-left
                  Positioned(
                    top: 12,
                    left: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.radar_rounded,
                            size: 14,
                            color: widget.isScanning
                                ? AppTheme.cyan
                                : AppTheme.emerald,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            widget.subnetLabel,
                            style: const TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Temporary banner when device(s) just connected
                  if (widget.recentlyConnectedMacs.isNotEmpty)
                    Positioned(
                      top: 12,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: Center(
                          child: _buildJustConnectedBanner(),
                        ),
                      ),
                    ),

                  // Zoom controls top-right
                  Positioned(
                    top: 12,
                    right: 14,
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _zoomIconButton(
                            icon: Icons.remove_rounded,
                            tooltip: 'Alejar',
                            onTap: () => _zoomBy(0.85),
                          ),
                          _zoomIconButton(
                            icon: Icons.center_focus_strong_rounded,
                            tooltip: 'Restablecer vista',
                            onTap: _resetZoom,
                          ),
                          _zoomIconButton(
                            icon: Icons.add_rounded,
                            tooltip: 'Acercar',
                            onTap: () => _zoomBy(1.18),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Legend bottom-left
                  Positioned(
                    bottom: 12,
                    left: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.88),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _LegendDot(color: AppTheme.cyan, label: 'Router'),
                          SizedBox(width: 12),
                          _LegendDot(
                              color: AppTheme.emerald, label: 'Autorizado'),
                          SizedBox(width: 12),
                          _LegendDot(color: AppTheme.crimson, label: 'Intruso'),
                          SizedBox(width: 12),
                          _LegendDot(color: AppTheme.slate, label: 'Offline'),
                        ],
                      ),
                    ),
                  ),

                  // Scan progress HUD pill bottom-right (visible while scanning)
                  Positioned(
                    bottom: 12,
                    right: 14,
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: widget.isScanning ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 220),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.surface.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: AppTheme.cyan.withValues(alpha: 0.55),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.cyan.withValues(alpha: 0.18),
                                blurRadius: 10,
                              ),
                            ],
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 11,
                                height: 11,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: AppTheme.cyan,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'ESCANEANDO ${(widget.scanProgress.clamp(0.0, 1.0) * 100).round()}%',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.cyan,
                                ),
                              ),
                              if (widget.scanStatus.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 210),
                                  child: Text(
                                    widget.scanStatus,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _zoomIconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(icon, size: 15, color: AppTheme.textSecondary),
        ),
      ),
    );
  }

  Widget _buildJustConnectedBanner() {
    final connectedNodes = widget.devices
        .where((d) => widget.recentlyConnectedMacs.contains(d.mac))
        .toList();
    if (connectedNodes.isEmpty) return const SizedBox.shrink();

    final summary = connectedNodes.length == 1
        ? '${connectedNodes.first.displayName} (${connectedNodes.first.ip})'
        : '${connectedNodes.length} dispositivos recién conectados';
    final hasIntruder = connectedNodes.any((d) => !d.isAuthorized);
    final accent = hasIntruder ? AppTheme.crimson : AppTheme.emerald;

    return AnimatedBuilder(
      animation: _pulseController,
      builder: (context, child) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: AppTheme.surface.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: accent.withValues(alpha: 0.55 + (_pulseController.value * 0.45)),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.28),
                blurRadius: 12,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'CONECTADO: $summary',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildNodeWidget(_RadarNodePlacement node) {
    final d = node.device;
    final isSelected = widget.selectedMac == d.mac;
    final isHovered = _hoveredMac == d.mac;
    final isGateway = node.ringLevel == 0;
    final isIntruder = d.isOnline && !d.isAuthorized;
    final isRecentlyConnected = widget.recentlyConnectedMacs.contains(d.mac);

    final Color nodeColor;
    if (isGateway) {
      nodeColor = AppTheme.cyan;
    } else if (isIntruder) {
      nodeColor = AppTheme.crimson;
    } else if (d.isOnline) {
      nodeColor = AppTheme.emerald;
    } else {
      nodeColor = AppTheme.slate;
    }

    final double circleSize = isGateway ? 42 : (isIntruder ? 36 : 32);
    const double labelBoxWidth = 144;
    final double extraTop = isRecentlyConnected ? 20.0 : 0.0;

    final updatesTooltip = d.hasPendingUpdatesBadge
        ? '\n⚠ ${(d.pendingUpdatesCount ?? 0) > 0 ? "${d.pendingUpdatesCount} actualizaciones pendientes" : "Reinicio requerido"}${d.securityUpdatesCount > 0 ? " (${d.securityUpdatesCount} de seguridad)" : ""}'
        : '';

    return Positioned(
      left: node.position.dx - (labelBoxWidth / 2),
      top: node.position.dy - (circleSize / 2) - extraTop,
      width: labelBoxWidth,
      child: Tooltip(
        message:
            '${d.displayName}\n${d.ip.isNotEmpty ? "${d.ip} • " : ""}${d.mac}$updatesTooltip',
        waitDuration: const Duration(milliseconds: 350),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hoveredMac = d.mac),
          onExit: (_) => setState(() {
            if (_hoveredMac == d.mac) _hoveredMac = null;
          }),
          child: GestureDetector(
            onTap: () => widget.onSelectDevice(d),
            child: isRecentlyConnected
                ? AnimatedBuilder(
                    animation: _pulseController,
                    builder: (context, _) => _buildNodeBody(
                      d: d,
                      isGateway: isGateway,
                      isIntruder: isIntruder,
                      isSelected: isSelected,
                      isHovered: isHovered,
                      isRecentlyConnected: true,
                      nodeColor: nodeColor,
                      circleSize: circleSize,
                      labelBoxWidth: labelBoxWidth,
                      pulse: _pulseController.value,
                    ),
                  )
                : _buildNodeBody(
                    d: d,
                    isGateway: isGateway,
                    isIntruder: isIntruder,
                    isSelected: isSelected,
                    isHovered: isHovered,
                    isRecentlyConnected: false,
                    nodeColor: nodeColor,
                    circleSize: circleSize,
                    labelBoxWidth: labelBoxWidth,
                    pulse: 0.0,
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildNodeBody({
    required NetworkDevice d,
    required bool isGateway,
    required bool isIntruder,
    required bool isSelected,
    required bool isHovered,
    required bool isRecentlyConnected,
    required Color nodeColor,
    required double circleSize,
    required double labelBoxWidth,
    required double pulse,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isRecentlyConnected) ...[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 7,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: nodeColor.withValues(alpha: 0.78 + pulse * 0.22),
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: nodeColor.withValues(alpha: 0.6),
                  blurRadius: 10,
                ),
              ],
            ),
            child: const Text(
              '● CONECTADO',
              style: TextStyle(
                fontSize: 8.8,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                color: AppTheme.bgDark,
              ),
            ),
          ),
          const SizedBox(height: 3),
        ],
        Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: circleSize,
              height: circleSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isRecentlyConnected
                    ? nodeColor.withValues(alpha: 0.22 + pulse * 0.30)
                    : (isSelected || isHovered
                        ? nodeColor.withValues(alpha: 0.28)
                        : AppTheme.surfaceElevated.withValues(
                            alpha: d.isOnline ? 0.95 : 0.72,
                          )),
                border: Border.all(
                  color: isSelected
                      ? Colors.white
                      : (isRecentlyConnected
                          ? Color.lerp(nodeColor, Colors.white, pulse * 0.65)!
                          : nodeColor),
                  width: isRecentlyConnected
                      ? 2.6
                      : (isSelected ? 2.4 : (isIntruder ? 2.0 : 1.5)),
                ),
                boxShadow: [
                  if (d.isOnline || isSelected || isRecentlyConnected)
                    BoxShadow(
                      color: nodeColor.withValues(
                        alpha: isRecentlyConnected
                            ? 0.45 + pulse * 0.45
                            : (isIntruder ? 0.55 : (isSelected ? 0.5 : 0.26)),
                      ),
                      blurRadius: isRecentlyConnected
                          ? 14 + pulse * 10
                          : (isSelected || isIntruder ? 14 : 8),
                      spreadRadius: isRecentlyConnected
                          ? 1.5 + pulse * 2.0
                          : (isIntruder ? 1.5 : 0.5),
                    ),
                ],
              ),
              child: Icon(
                isGateway ? Icons.router_rounded : d.category.icon,
                size: isGateway ? 20 : 16,
                color: isRecentlyConnected
                    ? Colors.white
                    : (d.isOnline ? nodeColor : AppTheme.textSecondary),
              ),
            ),
            if (d.hasPendingUpdatesBadge)
              Positioned(
                right: -14,
                top: -5,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.amber,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: AppTheme.bgDark, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.amber.withValues(alpha: 0.55),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  child: Text(
                    (d.pendingUpdatesCount ?? 0) > 0
                        ? '↑${d.pendingUpdatesCount}'
                        : '↻',
                    style: const TextStyle(
                      fontSize: 8.5,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.bgDark,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Container(
          constraints: BoxConstraints(maxWidth: labelBoxWidth),
          padding: const EdgeInsets.symmetric(
            horizontal: 6,
            vertical: 2,
          ),
          decoration: BoxDecoration(
            color: AppTheme.bgDark.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isRecentlyConnected
                  ? nodeColor.withValues(alpha: 0.55 + pulse * 0.45)
                  : (isSelected
                      ? nodeColor
                      : (isIntruder
                          ? AppTheme.crimson.withValues(alpha: 0.6)
                          : Colors.transparent)),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                d.displayName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.2,
                  height: 1.12,
                  fontWeight:
                      isSelected || isIntruder || isRecentlyConnected
                          ? FontWeight.w700
                          : FontWeight.w500,
                  color: d.isOnline
                      ? AppTheme.textPrimary
                      : AppTheme.textSecondary,
                ),
              ),
              if (d.ip.isNotEmpty)
                Text(
                  d.ip,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.2,
                    fontFamily: 'monospace',
                    color: isIntruder
                        ? AppTheme.crimson
                        : (d.isOnline ? AppTheme.cyan : AppTheme.slate),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MutableNode {
  _MutableNode({
    required this.device,
    required this.x,
    required this.y,
    required this.ringLevel,
    required this.fixed,
    required this.halfW,
    required this.halfH,
  });

  final NetworkDevice device;
  double x;
  double y;
  final int ringLevel;
  final bool fixed;
  final double halfW;
  final double halfH;
}

class _RadarNodePlacement {
  const _RadarNodePlacement({
    required this.device,
    required this.position,
    required this.ringLevel,
  });

  final NetworkDevice device;
  final Offset position;
  final int ringLevel;
}

class _RadarPainter extends CustomPainter {
  const _RadarPainter({
    required this.sweepAngle,
    required this.pulseValue,
    required this.isScanning,
    required this.maxRadius,
    required this.placements,
    required this.selectedMac,
    this.recentlyConnectedMacs = const {},
  });

  final double sweepAngle;
  final double pulseValue;
  final bool isScanning;
  final double maxRadius;
  final List<_RadarNodePlacement> placements;
  final String? selectedMac;
  final Set<String> recentlyConnectedMacs;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);

    // Concentric rings
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = AppTheme.cyan.withValues(alpha: 0.14);

    for (final factor in [0.25, 0.50, 0.75, 1.0]) {
      canvas.drawCircle(center, maxRadius * factor, ringPaint);
    }

    // Crosshair lines & diagonal axes
    final axisPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = AppTheme.cyan.withValues(alpha: 0.08);

    for (int i = 0; i < 4; i++) {
      final a = i * (math.pi / 4);
      final p1 = Offset(
        center.dx + maxRadius * math.cos(a),
        center.dy + maxRadius * math.sin(a),
      );
      final p2 = Offset(
        center.dx - maxRadius * math.cos(a),
        center.dy - maxRadius * math.sin(a),
      );
      canvas.drawLine(p1, p2, axisPaint);
    }

    // Subtle links from center to online devices
    for (final node in placements) {
      if (node.ringLevel == 0 || !node.device.isOnline) continue;
      final isIntruder = !node.device.isAuthorized;
      final isSelected = selectedMac == node.device.mac;
      final linkPaint = Paint()
        ..strokeWidth = isSelected ? 1.6 : (isIntruder ? 1.2 : 0.7)
        ..color = (isIntruder ? AppTheme.crimson : AppTheme.emerald)
            .withValues(alpha: isSelected ? 0.55 : (isIntruder ? 0.32 : 0.14));
      canvas.drawLine(center, node.position, linkPaint);

      // Pulsing danger ring for active intruders
      if (isIntruder) {
        final haloRadius = 22 + (pulseValue * 16);
        final haloPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = AppTheme.crimson.withValues(alpha: (1 - pulseValue) * 0.7);
        canvas.drawCircle(node.position, haloRadius, haloPaint);
      }

      // Double expanding sonar ripple for recently connected devices
      if (recentlyConnectedMacs.contains(node.device.mac)) {
        final rippleColor = isIntruder ? AppTheme.crimson : AppTheme.emerald;
        final r1 = 20 + (pulseValue * 30);
        final p1 = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = rippleColor.withValues(alpha: (1 - pulseValue) * 0.85);
        canvas.drawCircle(node.position, r1, p1);

        final staggered = (pulseValue + 0.5) % 1.0;
        final r2 = 20 + (staggered * 30);
        final p2 = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = AppTheme.cyan.withValues(alpha: (1 - staggered) * 0.7);
        canvas.drawCircle(node.position, r2, p2);
      }
    }

    // Radar sweep cone
    final sweepRect = Rect.fromCircle(center: center, radius: maxRadius);
    final sweepGradient = SweepGradient(
      startAngle: 0,
      endAngle: math.pi / 3,
      colors: [
        AppTheme.cyan.withValues(alpha: 0.0),
        AppTheme.cyan.withValues(alpha: isScanning ? 0.24 : 0.12),
      ],
      transform: GradientRotation(sweepAngle - math.pi / 3),
    );
    final sweepPaint = Paint()..shader = sweepGradient.createShader(sweepRect);
    canvas.drawArc(
      sweepRect,
      sweepAngle - math.pi / 3,
      math.pi / 3,
      true,
      sweepPaint,
    );

    // Leading radar beam line
    final beamEnd = Offset(
      center.dx + maxRadius * math.cos(sweepAngle),
      center.dy + maxRadius * math.sin(sweepAngle),
    );
    final beamPaint = Paint()
      ..strokeWidth = isScanning ? 2.2 : 1.3
      ..color = AppTheme.cyan.withValues(alpha: isScanning ? 0.90 : 0.45);
    canvas.drawLine(center, beamEnd, beamPaint);

    // Active scan visual feedback: smooth expanding sonar wave from center to perimeter
    if (isScanning) {
      final waveRadius = maxRadius * ((sweepAngle / (2 * math.pi)) % 1.0);
      final waveAlpha = (1.0 - (waveRadius / maxRadius)).clamp(0.0, 1.0);
      final wavePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = AppTheme.cyan.withValues(alpha: waveAlpha * 0.45);
      canvas.drawCircle(center, waveRadius, wavePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _RadarPainter oldDelegate) => true;
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
        ),
      ],
    );
  }
}
