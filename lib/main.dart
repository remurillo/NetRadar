import 'package:material_ui/material_ui.dart';

import 'controllers/radar_controller.dart';
import 'screens/home_shell.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = RadarController();
  await controller.initialize(startInitialScan: false);
  runApp(NetRadarApp(controller: controller));
}

class NetRadarApp extends StatefulWidget {
  const NetRadarApp({super.key, required this.controller});

  final RadarController controller;

  @override
  State<NetRadarApp> createState() => _NetRadarAppState();
}

class _NetRadarAppState extends State<NetRadarApp> {
  @override
  void initState() {
    super.initState();
    widget.controller.startMonitoring();
  }

  @override
  void dispose() {
    widget.controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NetRadar',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      home: HomeShell(controller: widget.controller),
    );
  }
}
