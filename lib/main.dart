import 'package:material_ui/material_ui.dart';

import 'brand.dart';
import 'screens/add_server_screen.dart';
import 'screens/dashboard_screen.dart';
import 'services/back_key.dart';
import 'services/display.dart';
import 'services/storage.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  appStorage = await AppStorage.load();
  await applyDisplaySettings();
  BackKey.install();
  runApp(const QuintecaApp());
}

class QuintecaApp extends StatelessWidget {
  const QuintecaApp({super.key});

  @override
  Widget build(BuildContext context) {
    final servers = appStorage.servers;
    final start = appStorage.serverById(appStorage.lastServerId) ??
        (servers.isEmpty ? null : servers.first);

    return MaterialApp(
      navigatorKey: BackKey.navigatorKey,
      title: Brand.appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      home: start == null
          ? const AddServerScreen(isFirstRun: true)
          : DashboardScreen(server: start),
    );
  }
}
