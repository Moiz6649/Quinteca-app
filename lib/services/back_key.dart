import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Back key / gesture for the whole app.
///
/// Android 16 lets the system handle Back itself on the first screen, so the
/// Android side sends every Back here: the dashboard (when it is on top) gets
/// it first, other screens simply close, and on the first screen the app
/// exits.
class BackKey {
  BackKey._();

  static const channel = MethodChannel('quinteca/app');
  static final navigatorKey = GlobalKey<NavigatorState>();

  /// Set by the dashboard while it is open: returns when Back was handled.
  static Future<void> Function()? dashboard;
  static BuildContext? dashboardContext;

  static void install() {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'back') {
        await _onBack();
      }
      return null;
    });
  }

  static Future<void> _onBack() async {
    final ctx = dashboardContext;
    final onTop =
        ctx != null && ctx.mounted && (ModalRoute.of(ctx)?.isCurrent ?? false);
    if (onTop && dashboard != null) {
      await dashboard!();
      return;
    }
    final nav = navigatorKey.currentState;
    if (nav != null && await nav.maybePop()) {
      return;
    }
    await exitApp();
  }

  static Future<void> exitApp() async {
    try {
      await channel.invokeMethod<void>('exit');
    } catch (_) {
      await SystemNavigator.pop();
    }
  }
}
