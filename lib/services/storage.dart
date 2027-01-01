import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/home_server.dart';

/// Global storage, initialised once in main().
late final AppStorage appStorage;

/// Saved homes and app settings (stored on the phone only).
class AppStorage {
  AppStorage._(this._prefs);

  final SharedPreferences _prefs;

  static Future<AppStorage> load() async =>
      AppStorage._(await SharedPreferences.getInstance());

  /// Re-reads values another isolate (the alert service or the app) saved.
  Future<void> reload() => _prefs.reload();

  static const _kServers = 'servers_v1';
  static const _kLastServer = 'last_server_id';
  static const _kKeepAwake = 'keep_screen_awake';
  // New key: full screen is now on by default, also for phones that had
  // switched the old setting off.
  static const _kFullscreen = 'fullscreen_mode';
  static const _kPullToRefresh = 'pull_to_refresh';
  static const _kButtonX = 'menu_button_x';
  static const _kButtonY = 'menu_button_y';

  // ---------------------------------------------------------------- homes

  List<HomeServer> get servers {
    final raw = _prefs.getString(_kServers);
    if (raw == null || raw.isEmpty) {
      return [];
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => HomeServer.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  HomeServer? serverById(String? id) {
    if (id == null) {
      return null;
    }
    for (final s in servers) {
      if (s.id == id) {
        return s;
      }
    }
    return null;
  }

  Future<void> _saveServers(List<HomeServer> list) => _prefs.setString(
        _kServers,
        jsonEncode(list.map((s) => s.toJson()).toList()),
      );

  Future<void> upsertServer(HomeServer server) async {
    final list = servers;
    final index = list.indexWhere((s) => s.id == server.id);
    if (index >= 0) {
      list[index] = server;
    } else {
      list.add(server);
    }
    await _saveServers(list);
  }

  Future<void> removeServer(String id) async {
    final list = servers..removeWhere((s) => s.id == id);
    await _saveServers(list);
    if (lastServerId == id) {
      await _prefs.remove(_kLastServer);
    }
  }

  String? get lastServerId => _prefs.getString(_kLastServer);

  Future<void> setLastServerId(String id) => _prefs.setString(_kLastServer, id);

  // ------------------------------------------------------------- settings

  bool get keepAwake => _prefs.getBool(_kKeepAwake) ?? false;
  Future<void> setKeepAwake(bool value) => _prefs.setBool(_kKeepAwake, value);

  /// Address of the dashboard last found on a controller.
  String? panelPath(String serverId) =>
      _prefs.getString('panel_path_$serverId');
  Future<void> setPanelPath(String serverId, String path) =>
      _prefs.setString('panel_path_$serverId', path);

  bool get fullscreen => _prefs.getBool(_kFullscreen) ?? true;
  Future<void> setFullscreen(bool value) => _prefs.setBool(_kFullscreen, value);

  /// Off by default: Home Assistant dashboards scroll internally, so a
  /// pull-down gesture can trigger by accident.
  bool get pullToRefresh => _prefs.getBool(_kPullToRefresh) ?? false;
  Future<void> setPullToRefresh(bool value) =>
      _prefs.setBool(_kPullToRefresh, value);

  /// Position of the floating Quinteca button, as a fraction of the screen.
  double get buttonX => _prefs.getDouble(_kButtonX) ?? 0.94;
  double get buttonY => _prefs.getDouble(_kButtonY) ?? 0.82;

  Future<void> setButtonPosition(double x, double y) async {
    await _prefs.setDouble(_kButtonX, x);
    await _prefs.setDouble(_kButtonY, y);
  }

  // ---------------------------------------------------------- phone link

  /// True once the "Phone access" screen has been shown after first login.
  bool get permissionsAsked => _prefs.getBool(_kPermissionsAsked) ?? false;
  Future<void> setPermissionsAsked(bool value) =>
      _prefs.setBool(_kPermissionsAsked, value);

  /// Send battery and other phone sensors to Home Assistant.
  bool get shareSensors => _prefs.getBool(_kShareSensors) ?? true;
  Future<void> setShareSensors(bool value) =>
      _prefs.setBool(_kShareSensors, value);

  /// Send the phone's location (presence detection).
  bool get shareLocation => _prefs.getBool(_kShareLocation) ?? true;
  Future<void> setShareLocation(bool value) =>
      _prefs.setBool(_kShareLocation, value);

  /// Android: keep a small background service connected so alerts from
  /// the home arrive while the app is closed.
  bool get backgroundAlerts => _prefs.getBool(_kBackgroundAlerts) ?? true;
  Future<void> setBackgroundAlerts(bool value) =>
      _prefs.setBool(_kBackgroundAlerts, value);

  /// Random id for this installation, used when registering the phone.
  String get deviceId {
    var id = _prefs.getString(_kDeviceId);
    if (id == null) {
      final random = Random.secure();
      id = List.generate(
              16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
      _prefs.setString(_kDeviceId, id);
    }
    return id;
  }

  static const _kPermissionsAsked = 'permissions_asked';
  static const _kShareSensors = 'share_sensors';
  static const _kShareLocation = 'share_location';
  static const _kDeviceId = 'device_id';
  static const _kBackgroundAlerts = 'background_alerts';
}
