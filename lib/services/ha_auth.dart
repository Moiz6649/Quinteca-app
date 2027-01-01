import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../models/home_server.dart';

/// Tokens for one home, kept in the phone's secure storage.
class HaTokens {
  HaTokens({
    required this.clientId,
    required this.refreshToken,
    this.accessToken = '',
    this.expiresAt = 0,
  });

  final String clientId;
  final String refreshToken;
  String accessToken;

  /// Milliseconds since epoch.
  int expiresAt;

  bool get accessValid =>
      accessToken.isNotEmpty &&
      expiresAt - DateTime.now().millisecondsSinceEpoch > 60000;

  factory HaTokens.fromJson(Map<String, dynamic> json) => HaTokens(
        clientId: json['clientId'] as String,
        refreshToken: json['refreshToken'] as String,
        accessToken: (json['accessToken'] as String?) ?? '',
        expiresAt: (json['expiresAt'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'clientId': clientId,
        'refreshToken': refreshToken,
        'accessToken': accessToken,
        'expiresAt': expiresAt,
      };

  /// The `hassTokens` value the Home Assistant web frontend reads from
  /// local storage, so the panel opens already signed in.
  String toFrontendJson(String hassUrl) => jsonEncode({
        'access_token': accessToken,
        'token_type': 'Bearer',
        'expires_in':
            ((expiresAt - DateTime.now().millisecondsSinceEpoch) / 1000)
                .round()
                .clamp(0, 1 << 31),
        'hassUrl': hassUrl,
        'clientId': clientId,
        'expires': expiresAt,
        'refresh_token': refreshToken,
      });
}

/// One step of the sign-in: a form to fill (username/password, 2FA code),
/// or the finished sign-in.
class LoginStep {
  const LoginStep({
    required this.flowId,
    required this.clientId,
    required this.stepId,
    this.fields = const [],
    this.error,
    this.code,
  });

  final String flowId;
  final String clientId;
  final String stepId;

  /// Names of the fields Home Assistant asks for (username, password, code...).
  final List<LoginField> fields;
  final String? error;

  /// Authorization code once the sign-in succeeded.
  final String? code;

  bool get done => code != null;
  bool get needsCode => fields.any((f) => f.name == 'code');
}

class LoginField {
  const LoginField(this.name, this.options);

  final String name;

  /// Choices for select fields (e.g. which 2FA method).
  final List<String> options;
}

class AuthException implements Exception {
  const AuthException(this.message, {this.signInAgain = false});

  final String message;

  /// The saved sign-in is no longer valid.
  final bool signInAgain;

  @override
  String toString() => message;
}

/// Signs in to Home Assistant with its login API (no Home Assistant pages)
/// and keeps the access token fresh.
class HaAuth {
  HaAuth._();

  static const _storage = FlutterSecureStorage();
  static final Map<String, HaTokens> _cache = {};
  static final Map<String, Future<String>> _refreshing = {};

  static String _key(HomeServer s) => 'ha_tokens_${s.id}';

  /// HTTP client that honours "Trust self-signed certificate".
  static http.Client client(HomeServer server) {
    final io = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    if (server.allowSelfSigned) {
      io.badCertificateCallback =
          (cert, host, port) => server.hosts.contains(host);
    }
    return IOClient(io);
  }

  // ------------------------------------------------------------- storage

  static Future<HaTokens?> load(HomeServer server) async {
    final cached = _cache[server.id];
    if (cached != null) {
      return cached;
    }
    try {
      // The phone's key store can be slow or stuck (just after the phone
      // started): never wait for it without end.
      final raw = await _storage
          .read(key: _key(server))
          .timeout(const Duration(seconds: 15));
      if (raw == null) {
        return null;
      }
      final tokens = HaTokens.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      _cache[server.id] = tokens;
      return tokens;
    } on TimeoutException {
      // Still signed in: the saved sign-in just could not be read now.
      throw const AuthException(
          'The phone is still starting up. Trying again...');
    } catch (_) {
      return null;
    }
  }

  static Future<bool> isSignedIn(HomeServer server) async {
    try {
      return await load(server) != null;
    } on AuthException {
      return true; // Saved, only not readable at this moment.
    }
  }

  static Future<void> _save(HomeServer server, HaTokens tokens) async {
    _cache[server.id] = tokens;
    await _storage.write(key: _key(server), value: jsonEncode(tokens.toJson()));
  }

  static Future<void> clear(HomeServer server) async {
    _cache.remove(server.id);
    await _storage.delete(key: _key(server));
  }

  // -------------------------------------------------------------- sign-in

  /// Starts a sign-in on [base]. The client id is the controller's own
  /// address, the same as when signing in from a browser.
  static Future<LoginStep> start(HomeServer server, String base) async {
    final clientId = '$base/';
    final http.Client c = client(server);
    try {
      var handler = <Object?>['homeassistant', null];
      try {
        final providers = await c
            .get(Uri.parse('$base/auth/providers'))
            .timeout(const Duration(seconds: 12));
        if (providers.statusCode == 200) {
          final body = jsonDecode(providers.body);
          final list =
              (body is Map ? body['providers'] : body) as List<dynamic>;
          if (list.isNotEmpty) {
            final preferred = list.cast<Map<String, dynamic>>().firstWhere(
                  (p) => p['type'] == 'homeassistant',
                  orElse: () => list.first as Map<String, dynamic>,
                );
            handler = [preferred['type'], preferred['id']];
          }
        }
      } catch (_) {
        // Older controllers: keep the default provider.
      }
      final response = await c
          .post(
            Uri.parse('$base/auth/login_flow'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'client_id': clientId,
              'handler': handler,
              'redirect_uri': '$base/?auth_callback=1',
            }),
          )
          .timeout(const Duration(seconds: 15));
      return _parseStep(response, clientId);
    } on SocketException {
      throw const AuthException('Could not reach the controller.');
    } on TimeoutException {
      throw const AuthException('The controller did not answer in time.');
    } on HandshakeException {
      throw const AuthException(
          'The secure connection failed (certificate not trusted).');
    } finally {
      c.close();
    }
  }

  /// Sends the filled-in form. Returns the next step, or a finished one.
  static Future<LoginStep> submit(
    HomeServer server,
    String base,
    LoginStep step,
    Map<String, String> values,
  ) async {
    final c = client(server);
    try {
      final body = <String, Object>{'client_id': step.clientId};
      for (final field in step.fields) {
        final value = values[field.name];
        if (value != null) {
          body[field.name] = value;
        } else if (field.options.isNotEmpty) {
          body[field.name] = field.options.first;
        }
      }
      final response = await c
          .post(
            Uri.parse('$base/auth/login_flow/${step.flowId}'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      final next = _parseStep(response, step.clientId);
      if (next.done) {
        await _exchange(server, base, step.clientId, next.code!, c);
      }
      return next;
    } on SocketException {
      throw const AuthException('Could not reach the controller.');
    } on TimeoutException {
      throw const AuthException('The controller did not answer in time.');
    } finally {
      c.close();
    }
  }

  static LoginStep _parseStep(http.Response response, String clientId) {
    if (response.statusCode == 404) {
      throw const AuthException('This sign-in has expired. Please try again.');
    }
    // 400 still carries a readable form or message, so only fail on the rest.
    if (response.statusCode > 400) {
      throw AuthException(
          'The controller refused the sign-in (HTTP ${response.statusCode}).');
    }
    final map = jsonDecode(response.body) as Map<String, dynamic>;
    final type = map['type'];
    if (type == 'create_entry') {
      return LoginStep(
        flowId: map['flow_id'] as String? ?? '',
        clientId: clientId,
        stepId: 'done',
        code: map['result'] as String,
      );
    }
    if (type == 'abort') {
      throw AuthException(_reason(map['reason']?.toString()));
    }
    if (type != 'form') {
      throw AuthException(map['message']?.toString() ??
          'Unexpected answer from the controller.');
    }
    final schema = (map['data_schema'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final errors = map['errors'] as Map<String, dynamic>? ?? const {};
    return LoginStep(
      flowId: map['flow_id'] as String,
      clientId: clientId,
      stepId: map['step_id']?.toString() ?? 'init',
      fields: [
        for (final f in schema)
          LoginField(
            f['name'] as String,
            _options(f['options']),
          ),
      ],
      error: errors.isEmpty ? null : _reason(errors.values.first?.toString()),
    );
  }

  static List<String> _options(Object? raw) {
    if (raw is Map) {
      return raw.keys.map((k) => k.toString()).toList();
    }
    if (raw is List) {
      return [
        for (final o in raw)
          if (o is List && o.isNotEmpty) o.first.toString() else o.toString(),
      ];
    }
    return const [];
  }

  static String _reason(String? code) => switch (code) {
        'invalid_auth' => 'Wrong username or password.',
        'invalid_code' => 'That code is not correct. Try again.',
        'login_expired' => 'The sign-in took too long. Please try again.',
        'too_many_retry' =>
          'Too many attempts. Please wait a moment and try again.',
        'invalid_login' ||
        'not_allowed' =>
          'This user may not sign in from here.',
        null => 'Sign-in failed.',
        _ => 'Sign-in failed ($code).',
      };

  static Future<void> _exchange(
    HomeServer server,
    String base,
    String clientId,
    String code,
    http.Client c,
  ) async {
    final response = await c.post(
      Uri.parse('$base/auth/token'),
      body: {
        'grant_type': 'authorization_code',
        'code': code,
        'client_id': clientId,
      },
    ).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw AuthException(
          'Sign-in could not be completed (HTTP ${response.statusCode}).');
    }
    final map = jsonDecode(response.body) as Map<String, dynamic>;
    await _save(
      server,
      HaTokens(
        clientId: clientId,
        refreshToken: map['refresh_token'] as String,
        accessToken: map['access_token'] as String,
        expiresAt: DateTime.now().millisecondsSinceEpoch +
            ((map['expires_in'] as num?)?.toInt() ?? 1800) * 1000,
      ),
    );
  }

  // --------------------------------------------------------------- tokens

  /// A valid access token, refreshed on [base] when needed.
  static Future<String> accessToken(HomeServer server, String base) async {
    final tokens = await load(server);
    if (tokens == null) {
      throw const AuthException('Not signed in.', signInAgain: true);
    }
    if (tokens.accessValid) {
      return tokens.accessToken;
    }
    // One refresh at a time per home.
    return _refreshing[server.id] ??= _refresh(server, base, tokens)
        .whenComplete(() => _refreshing.remove(server.id));
  }

  /// Fresh tokens for injecting into the panel page.
  static Future<HaTokens> freshTokens(HomeServer server, String base) async {
    await accessToken(server, base);
    return (await load(server))!;
  }

  static Future<String> _refresh(
      HomeServer server, String base, HaTokens tokens) async {
    final c = client(server);
    try {
      final response = await c.post(
        Uri.parse('$base/auth/token'),
        body: {
          'grant_type': 'refresh_token',
          'refresh_token': tokens.refreshToken,
          'client_id': tokens.clientId,
        },
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode == 400 ||
          response.statusCode == 401 ||
          response.statusCode == 403) {
        await clear(server);
        throw const AuthException('Please sign in again.', signInAgain: true);
      }
      if (response.statusCode != 200) {
        throw AuthException(
            'The controller answered with HTTP ${response.statusCode}.');
      }
      final map = jsonDecode(response.body) as Map<String, dynamic>;
      tokens
        ..accessToken = map['access_token'] as String
        ..expiresAt = DateTime.now().millisecondsSinceEpoch +
            ((map['expires_in'] as num?)?.toInt() ?? 1800) * 1000;
      await _save(server, tokens);
      return tokens.accessToken;
    } on SocketException {
      throw const AuthException('Could not reach the controller.');
    } on TimeoutException {
      throw const AuthException('The controller did not answer in time.');
    } on AuthException {
      rethrow;
    } catch (_) {
      // TLS handshake, connection reset, bad answer, ... while offline.
      throw const AuthException('Could not reach the controller.');
    } finally {
      c.close();
    }
  }

  /// Signs out: revokes the sign-in on the controller and forgets it here.
  static Future<void> signOut(HomeServer server, String base) async {
    HaTokens? tokens;
    try {
      tokens = await load(server);
    } on AuthException {
      // Could not be read: still forget it on the phone.
    }
    await clear(server);
    if (tokens == null) {
      return;
    }
    final c = client(server);
    try {
      await c.post(
        Uri.parse('$base/auth/revoke'),
        body: {'token': tokens.refreshToken},
      ).timeout(const Duration(seconds: 8));
    } catch (_) {
      // Offline: the token is forgotten on the phone anyway.
    } finally {
      c.close();
    }
  }
}
