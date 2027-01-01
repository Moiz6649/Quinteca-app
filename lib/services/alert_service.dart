import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:permission_handler/permission_handler.dart';

import '../brand.dart';
import '../models/home_server.dart';
import 'permissions.dart';
import 'phone_link.dart';
import 'storage.dart';

/// Android only: a small foreground service that stays connected to the
/// home controller, so alerts from the Quint panel (doorbell, alarm, ...)
/// arrive while the app is closed.
///
/// Without Google's push service (which only the official Home Assistant app
/// can use) this is the only way to get alerts when the app is not open.
/// Android requires such a service to show a permanent, silent notification.
class AlertService {
  AlertService._();

  static const _serverKey = 'alerts_server_id';
  static const _batteryAskedKey = 'alerts_battery_asked';

  /// Starts (or moves to [server]) the background service.
  /// Returns true when the service now receives the alerts, so the app
  /// itself must not open its own alert connection.
  static Future<bool> start(HomeServer server) async {
    if (!Platform.isAndroid || !appStorage.backgroundAlerts) {
      return false;
    }
    if (!isAllowed(await Permission.notification.status)) {
      return false;
    }
    try {
      _init();
      final running = await FlutterForegroundTask.isRunningService;
      final current =
          await FlutterForegroundTask.getData<String>(key: _serverKey);
      if (running && current == server.id) {
        return true;
      }
      await FlutterForegroundTask.saveData(key: _serverKey, value: server.id);
      final ServiceRequestResult result;
      if (running) {
        result = await FlutterForegroundTask.restartService();
      } else {
        result = await FlutterForegroundTask.startService(
          serviceId: 4711,
          serviceTypes: const [ForegroundServiceTypes.specialUse],
          notificationTitle: '${Brand.appName} alerts are on',
          notificationText: 'Connected to ${server.name}',
          notificationInitialRoute: '/',
          callback: alertServiceMain,
        );
      }
      if (result is ServiceRequestFailure) {
        debugPrint('AlertService start failed: ${result.error}');
        return false;
      }
      await _askBatteryOnce();
      return true;
    } catch (e) {
      debugPrint('AlertService start failed: $e');
      return false;
    }
  }

  /// Stops the service (sign out, setting switched off, home removed).
  static Future<void> stop() async {
    if (!Platform.isAndroid) {
      return;
    }
    try {
      await FlutterForegroundTask.removeData(key: _serverKey);
      if (await FlutterForegroundTask.isRunningService) {
        await FlutterForegroundTask.stopService();
      }
    } catch (e) {
      debugPrint('AlertService stop failed: $e');
    }
  }

  static void _init() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'quinteca_connection',
        channelName: 'Connection to your home',
        channelDescription:
            'Keeps Quinteca connected so home alerts arrive when the app is closed.',
        channelImportance: NotificationChannelImportance.MIN,
        priority: NotificationPriority.MIN,
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        // Check the connection every minute.
        eventAction: ForegroundTaskEventAction.repeat(60000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  /// Battery savers on many phones cut the connection while the screen is
  /// off; ask once to let Quinteca run (the phone shows its own dialog).
  static Future<void> _askBatteryOnce() async {
    final asked =
        await FlutterForegroundTask.getData<bool>(key: _batteryAskedKey);
    if (asked == true) {
      return;
    }
    await FlutterForegroundTask.saveData(key: _batteryAskedKey, value: true);
    if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
  }
}

@pragma('vm:entry-point')
void alertServiceMain() {
  FlutterForegroundTask.setTaskHandler(_AlertTask());
}

/// Runs inside the service (its own Dart isolate).
class _AlertTask extends TaskHandler {
  static bool _storageLoaded = false;
  PhoneLink? _link;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    if (!_storageLoaded) {
      appStorage = await AppStorage.load();
      _storageLoaded = true;
    } else {
      await appStorage.reload();
    }
    final id = await FlutterForegroundTask.getData<String>(
      key: AlertService._serverKey,
    );
    final server = appStorage.serverById(id);
    if (server == null) {
      await FlutterForegroundTask.stopService();
      return;
    }
    _link = PhoneLink(server: server, baseUrl: () => null, listenOnly: true);
    await _link!.start();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {
    _link?.ensureConnected();
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _link?.stop();
    _link = null;
  }
}
