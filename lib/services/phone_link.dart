import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient, Platform;
import 'dart:math' show min;

import 'package:battery_plus/battery_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../brand.dart';
import '../models/home_server.dart';
import 'alert_service.dart';
import 'ha_auth.dart';
import 'permissions.dart';
import 'storage.dart';

/// Links the phone to Home Assistant the same way the official companion app
/// does (the "Mobile App" integration):
///
/// * registers the phone as a device,
/// * sends battery sensors and the location (device tracker),
/// * receives `notify.mobile_app_<phone>` notifications over the websocket
///   while the app is running and shows them as phone notifications.
///
/// It reuses the sign-in the customer made in the dashboard: Home Assistant
/// keeps the tokens in the page's local storage when "Keep me logged in" is
/// ticked, and we read them from there.
class PhoneLink {
  PhoneLink({
    required this.server,
    required this.baseUrl,
    this.onOpenPath,
    this.listenOnly = false,
  });

  final HomeServer server;

  /// The address the dashboard is currently using (local or remote).
  final String? Function() baseUrl;

  /// Called when the user taps a notification that carries a `url`.
  final void Function(String path)? onOpenPath;

  /// Used by the background alert service: only receive alerts (no sensors,
  /// no location).
  final bool listenOnly;

  static const _storage = FlutterSecureStorage();
  static final _notifications = FlutterLocalNotificationsPlugin();
  static bool _notificationsReady = false;
  static void Function(String path)? _tapHandler;

  _LinkData? _data;
  WebSocketChannel? _socket;
  http.Client? _http;
  StreamSubscription<dynamic>? _socketSub;
  Timer? _sensorTimer;
  Timer? _reconnectTimer;
  Timer? _retryTimer;
  int _retrySeconds = 10;
  bool _socketAlive = false;
  int _messageId = 1;
  bool _running = false;
  bool _starting = false;

  /// Shown in Settings.
  static final ValueNotifier<String> status = ValueNotifier('Not linked yet');

  String get _key => 'phone_link_${server.id}';

  // ------------------------------------------------------------ lifecycle

  /// Call once the user is signed in (uses the app's own sign-in).
  Future<void> start() async {
    if (_running || _starting) {
      return;
    }
    _starting = true;
    _retryTimer?.cancel();
    try {
      if (!await HaAuth.isSignedIn(server)) {
        status.value = 'Sign in to link this phone';
        return;
      }
      final data = _data ??= await _load() ?? _LinkData();
      await _initNotifications();
      if (data.webhookId.isEmpty) {
        await _register();
      }
      _running = true;
      _retrySeconds = 10;
      status.value = 'Linked to ${server.name}';
    } catch (e) {
      debugPrint('PhoneLink start failed: $e');
      status.value = 'Could not link the phone yet. Trying again...';
      _scheduleRetry();
      return;
    } finally {
      _starting = false;
    }

    if (listenOnly) {
      _connectSocket();
      return;
    }
    // On Android the background service receives the alerts (also while the
    // app is closed). Only one connection may listen, so the app itself
    // listens only when the service is not running.
    if (!await AlertService.start(server)) {
      _connectSocket();
    }
    try {
      await _registerSensors();
      await sendUpdate();
    } catch (e) {
      debugPrint('PhoneLink sensors failed: $e');
    }
    _sensorTimer?.cancel();
    _sensorTimer =
        Timer.periodic(const Duration(minutes: 15), (_) => sendUpdate());
  }

  /// Tries the whole link again later: 10 s, 20 s, 40 s ... up to 5 minutes.
  void _scheduleRetry() {
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: _retrySeconds), start);
    _retrySeconds = min(_retrySeconds * 2, 300);
  }

  /// Called regularly by the alert service: reconnects if the connection
  /// dropped, or links again if linking failed.
  void ensureConnected() {
    if (!_running) {
      if (!_starting && !(_retryTimer?.isActive ?? false)) {
        start();
      }
      return;
    }
    if (!_socketAlive && !(_reconnectTimer?.isActive ?? false)) {
      _connectSocket();
    }
  }

  void stop() {
    _running = false;
    _socketAlive = false;
    _retryTimer?.cancel();
    _http?.close();
    _http = null;
    _sensorTimer?.cancel();
    _reconnectTimer?.cancel();
    _socketSub?.cancel();
    _socket?.sink.close();
    _socket = null;
  }

  /// Forget this phone for this home (the next start registers again).
  static Future<void> forget(HomeServer server) =>
      _storage.delete(key: 'phone_link_${server.id}');

  // --------------------------------------------------------------- tokens

  Future<_LinkData?> _load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null) {
        return null;
      }
      return _LinkData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> _save() async {
    final data = _data;
    if (data != null) {
      await _storage.write(key: _key, value: jsonEncode(data.toJson()));
    }
  }

  Future<String> _accessToken() => HaAuth.accessToken(server, _base());

  /// HTTP client that honours "Trust self-signed certificate".
  http.Client get _client => _http ??= HaAuth.client(server);

  String _base() {
    final base = baseUrl() ?? server.url;
    return base.endsWith('/') ? base.substring(0, base.length - 1) : base;
  }

  // ---------------------------------------------------------- registration

  Future<void> _register() async {
    final device = await _deviceDetails();
    final token = await _accessToken();
    final response = await _client
        .post(
          Uri.parse('${_base()}/api/mobile_app/registrations'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'device_id': appStorage.deviceId,
            'app_id': 'pt.quinteca.quinteca_home',
            'app_name': Brand.appName,
            'app_version': Brand.version,
            'device_name': device.name,
            'manufacturer': device.manufacturer,
            'model': device.model,
            'os_name': device.osName,
            'os_version': device.osVersion,
            'supports_encryption': false,
            'app_data': {'push_websocket_channel': true},
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw 'registration refused (HTTP ${response.statusCode})';
    }
    final map = jsonDecode(response.body) as Map<String, dynamic>;
    _data!.webhookId = map['webhook_id'] as String;
    await _save();
  }

  Future<_Device> _deviceDetails() async {
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final a = await info.androidInfo;
      return _Device(
        name: '${a.manufacturer} ${a.model}',
        manufacturer: a.manufacturer,
        model: a.model,
        osName: 'Android',
        osVersion: a.version.release,
      );
    }
    final i = await info.iosInfo;
    return _Device(
      name: i.name,
      manufacturer: 'Apple',
      model: i.utsname.machine,
      osName: i.systemName,
      osVersion: i.systemVersion,
    );
  }

  /// Sends one webhook message. Re-registers if the integration was deleted.
  Future<void> _webhook(String type, Object data, {bool retry = true}) async {
    final link = _data;
    if (link == null || link.webhookId.isEmpty) {
      return;
    }
    final response = await _client
        .post(
          Uri.parse('${_base()}/api/webhook/${link.webhookId}'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'type': type, 'data': data}),
        )
        .timeout(const Duration(seconds: 15));
    if ((response.statusCode == 410 || response.statusCode == 404) && retry) {
      // The phone was removed in Home Assistant - register it again.
      link.webhookId = '';
      await _register();
      await _registerSensors();
      await _webhook(type, data, retry: false);
    }
  }

  // --------------------------------------------------------------- sensors

  Future<void> _registerSensors() async {
    if (!appStorage.shareSensors) {
      return;
    }
    final battery = await _battery();
    for (final sensor in battery) {
      await _webhook('register_sensor', sensor);
    }
  }

  Future<List<Map<String, dynamic>>> _battery() async {
    final battery = Battery();
    final level = await battery.batteryLevel;
    final state = await battery.batteryState;
    final charging =
        state == BatteryState.charging || state == BatteryState.full;
    final stateName = switch (state) {
      BatteryState.charging => 'charging',
      BatteryState.full => 'full',
      BatteryState.discharging => 'discharging',
      BatteryState.connectedNotCharging => 'not_charging',
      _ => 'unknown',
    };
    return [
      {
        'type': 'sensor',
        'unique_id': 'battery_level',
        'name': 'Battery level',
        'state': level,
        'unit_of_measurement': '%',
        'device_class': 'battery',
        'state_class': 'measurement',
        'entity_category': 'diagnostic',
        'icon': _batteryIcon(level, charging),
      },
      {
        'type': 'sensor',
        'unique_id': 'battery_state',
        'name': 'Battery state',
        'state': stateName,
        'entity_category': 'diagnostic',
        'icon': charging ? 'mdi:battery-charging' : 'mdi:battery',
      },
      {
        'type': 'binary_sensor',
        'unique_id': 'is_charging',
        'name': 'Charging',
        'state': charging,
        'device_class': 'battery_charging',
        'entity_category': 'diagnostic',
        'icon': charging ? 'mdi:power-plug' : 'mdi:power-plug-off',
      },
    ];
  }

  String _batteryIcon(int level, bool charging) {
    final step = (level / 10).round() * 10;
    if (charging) {
      return step >= 100
          ? 'mdi:battery-charging-100'
          : 'mdi:battery-charging-${step.clamp(10, 90)}';
    }
    if (step >= 100) {
      return 'mdi:battery';
    }
    if (step <= 0) {
      return 'mdi:battery-outline';
    }
    return 'mdi:battery-$step';
  }

  /// Sends sensors and location now (also every 15 minutes and on resume).
  Future<void> sendUpdate() async {
    final link = _data;
    if (link == null || link.webhookId.isEmpty) {
      return;
    }
    try {
      int? batteryLevel;
      if (appStorage.shareSensors) {
        final sensors = await _battery();
        batteryLevel = sensors.first['state'] as int;
        await _webhook(
          'update_sensor_states',
          [
            for (final s in sensors)
              {
                'type': s['type'],
                'unique_id': s['unique_id'],
                'state': s['state'],
                'icon': s['icon'],
              },
          ],
        );
      }
      if (appStorage.shareLocation) {
        await _sendLocation(batteryLevel);
      }
    } catch (e) {
      debugPrint('PhoneLink update failed: $e');
    }
  }

  Future<void> _sendLocation(int? batteryLevel) async {
    if (!isAllowed(await Permission.locationWhenInUse.status)) {
      return;
    }
    if (!await Geolocator.isLocationServiceEnabled()) {
      return;
    }
    // On Android use the plain location service: Google's fused provider
    // pops up a "Location Accuracy" dialog over the dashboard.
    final position = await Geolocator.getCurrentPosition(
      locationSettings: Platform.isAndroid
          ? AndroidSettings(
              accuracy: LocationAccuracy.high,
              forceLocationManager: true,
              timeLimit: const Duration(seconds: 30),
            )
          : const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 30),
            ),
    );
    await _webhook('update_location', {
      'gps': [position.latitude, position.longitude],
      'gps_accuracy': position.accuracy.round(),
      if (batteryLevel != null) 'battery': batteryLevel,
      'altitude': position.altitude.round(),
      'speed': position.speed.round(),
      'course': position.heading.round(),
      'vertical_accuracy': position.altitudeAccuracy.round(),
    });
  }

  // --------------------------------------------------------- notifications

  Future<void> _initNotifications() async {
    _tapHandler = onOpenPath;
    if (_notificationsReady) {
      return;
    }
    await _notifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final path = response.payload;
        if (path != null && path.isNotEmpty) {
          _tapHandler?.call(path);
        }
      },
    );
    _notificationsReady = true;
  }

  Future<void> _connectSocket() async {
    if (!_running) {
      return;
    }
    _socketSub?.cancel();
    _socket?.sink.close();
    try {
      final base = Uri.parse(_base());
      final wsUri = base.replace(
        scheme: base.scheme == 'https' ? 'wss' : 'ws',
        path: '${base.path}/api/websocket',
      );
      final io = HttpClient();
      if (server.allowSelfSigned) {
        io.badCertificateCallback =
            (cert, host, port) => server.hosts.contains(host);
      }
      final socket = IOWebSocketChannel.connect(wsUri, customClient: io);
      _socket = socket;
      // A failed connection is reported on the stream below as well.
      socket.ready.catchError((_) {});
      _socketSub = socket.stream.listen(
        _onSocketMessage,
        onDone: _scheduleReconnect,
        onError: (_) => _scheduleReconnect(),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    _socketAlive = false;
    if (!_running) {
      return;
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 20), _connectSocket);
  }

  void _send(Map<String, dynamic> message) =>
      _socket?.sink.add(jsonEncode(message));

  Future<void> _onSocketMessage(dynamic raw) async {
    try {
      await _handleMessage(raw);
    } catch (e) {
      // e.g. no valid sign-in at the moment: connect again later.
      debugPrint('PhoneLink message failed: $e');
      if (!_socketAlive) {
        _socketSub?.cancel();
        _socket?.sink.close();
        _scheduleReconnect();
      }
    }
  }

  Future<void> _handleMessage(dynamic raw) async {
    final msg = jsonDecode(raw as String) as Map<String, dynamic>;
    switch (msg['type']) {
      case 'auth_required':
        _send({'type': 'auth', 'access_token': await _accessToken()});
      case 'auth_ok':
        _socketAlive = true;
        _send({
          'id': _messageId++,
          'type': 'mobile_app/push_notification_channel',
          'webhook_id': _data!.webhookId,
          'support_confirm': true,
        });
      case 'auth_invalid':
        _scheduleReconnect();
      case 'event':
        final event = msg['event'];
        if (event is Map<String, dynamic>) {
          await _onPush(event);
        }
    }
  }

  Future<void> _onPush(Map<String, dynamic> event) async {
    final confirmId = event['hass_confirm_id'];
    if (confirmId != null) {
      _send({
        'id': _messageId++,
        'type': 'mobile_app/push_notification_confirm',
        'webhook_id': _data!.webhookId,
        'confirm_id': confirmId,
      });
    }
    final message = (event['message'] ?? '').toString();
    final data = event['data'] is Map
        ? Map<String, dynamic>.from(event['data'] as Map)
        : {};
    final tag = data['tag']?.toString();
    final id = (tag ?? DateTime.now().toIso8601String()).hashCode & 0x7fffffff;

    // Special commands, same names as the official app.
    if (message == 'request_location_update') {
      await sendUpdate();
      return;
    }
    if (message == 'clear_notification') {
      if (tag != null) {
        await _notifications.cancel(id: id);
      }
      return;
    }

    if (!isAllowed(await Permission.notification.status)) {
      return;
    }
    final url = (data['url'] ?? data['clickAction'])?.toString();
    await _notifications.show(
      id: id,
      title: event['title']?.toString() ?? server.name,
      body: message,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'home_${(data['channel'] ?? 'default').toString().toLowerCase()}',
          (data['channel'] ?? 'Home notifications').toString(),
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(message),
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      payload: url,
    );
  }
}

/// What the controller gave us when the phone was registered.
class _LinkData {
  String webhookId = '';

  _LinkData();

  factory _LinkData.fromJson(Map<String, dynamic> json) =>
      _LinkData()..webhookId = (json['webhookId'] as String?) ?? '';

  Map<String, dynamic> toJson() => {'webhookId': webhookId};
}

class _Device {
  const _Device({
    required this.name,
    required this.manufacturer,
    required this.model,
    required this.osName,
    required this.osVersion,
  });

  final String name;
  final String manufacturer;
  final String model;
  final String osName;
  final String osVersion;
}
