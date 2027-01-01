import 'package:material_ui/material_ui.dart';

import 'models/home_server.dart';
import 'screens/add_server_screen.dart';
import 'screens/dashboard_screen.dart';
import 'services/storage.dart';

/// Soft fade between full screens (welcome -> sign-in -> dashboard).
Route<void> fadeRoute(Widget page) => PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 350),
      pageBuilder: (_, a, b) => page,
      transitionsBuilder: (_, animation, b, child) =>
          FadeTransition(opacity: animation, child: child),
    );

/// Opens the dashboard of [server] and clears the navigation stack. The
/// dashboard sends the user to the sign-in screen if needed.
void openServer(BuildContext context, HomeServer server) {
  appStorage.setLastServerId(server.id);
  Navigator.of(context).pushAndRemoveUntil(
    fadeRoute(DashboardScreen(key: ValueKey(server.id), server: server)),
    (route) => false,
  );
}

/// Shows the welcome / "add your first home" screen and clears the stack.
void openFirstRun(BuildContext context) {
  Navigator.of(context).pushAndRemoveUntil(
    fadeRoute(const AddServerScreen(isFirstRun: true)),
    (route) => false,
  );
}
