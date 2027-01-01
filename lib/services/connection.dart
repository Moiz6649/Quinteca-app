import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/home_server.dart';

/// Result of checking an address.
class ProbeResult {
  const ProbeResult._(this.reachable, this.isHomeAssistant, this.message);

  const ProbeResult.ok() : this._(true, true, null);
  const ProbeResult.notHomeAssistant(String message)
      : this._(true, false, message);
  const ProbeResult.failed(String message) : this._(false, false, message);

  final bool reachable;
  final bool isHomeAssistant;
  final String? message;

  bool get isGood => reachable && isHomeAssistant;
}

/// Address handling and reachability checks.
class Connection {
  Connection._();

  /// Turns what the user typed into a clean base URL:
  ///   "192.168.1.10:8123"      -> "http://192.168.1.10:8123"
  ///   "home.example.com/"      -> "https://home.example.com"
  ///   "https://x.ui.nabu.casa/lovelace/0" -> "https://x.ui.nabu.casa"
  static String normalizeUrl(String input) {
    var s = input.trim().replaceAll(' ', '');
    if (s.isEmpty) {
      return s;
    }
    if (!s.contains('://')) {
      final host = s.split('/').first.split(':').first.toLowerCase();
      s = '${_isLocalHost(host) ? 'http' : 'https'}://$s';
    }
    final uri = Uri.tryParse(s);
    if (uri == null || uri.host.isEmpty) {
      return s;
    }
    final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme.toLowerCase()}://$host$port';
  }

  static bool _isLocalHost(String host) =>
      RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host) ||
      host == 'localhost' ||
      !host.contains('.') ||
      host.endsWith('.local') ||
      host.endsWith('.lan') ||
      host.endsWith('.home');

  /// Form validator. Returns an error text or null.
  static String? validate(String input, {bool required = true}) {
    if (input.trim().isEmpty) {
      return required ? 'Please enter the controller address' : null;
    }
    final uri = Uri.tryParse(normalizeUrl(input));
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return 'Enter a valid address, e.g. http://192.168.1.10:8123';
    }
    return null;
  }

  /// Checks that [baseUrl] answers and looks like a Home Assistant controller.
  static Future<ProbeResult> probe(
    String baseUrl, {
    bool allowSelfSigned = false,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final client = _client(allowSelfSigned, timeout);
    try {
      final manifest =
          await _get(client, Uri.parse('$baseUrl/manifest.json'), timeout);
      if (manifest.status == 200 &&
          manifest.body.toLowerCase().contains('home assistant')) {
        return const ProbeResult.ok();
      }
      final api = await _get(client, Uri.parse('$baseUrl/api/'), timeout);
      if (api.status == 401 || api.status == 200) {
        return const ProbeResult.ok();
      }
      return ProbeResult.notHomeAssistant(
        'The address answered (HTTP ${api.status}), but it does not look '
        'like a Home Assistant controller.',
      );
    } on TlsException {
      return const ProbeResult.failed(
        'The secure connection failed because the certificate is not trusted. '
        'If this controller uses a self-signed certificate, open "Advanced" '
        'and turn on "Trust self-signed certificate".',
      );
    } on SocketException {
      return const ProbeResult.failed(
        'Could not reach this address. Check that it is correct and that the '
        'phone has network access.',
      );
    } on TimeoutException {
      return const ProbeResult.failed('The controller did not answer in time.');
    } on HttpException catch (e) {
      return ProbeResult.failed('Connection error: ${e.message}');
    } catch (e) {
      return ProbeResult.failed('Connection error: $e');
    } finally {
      client.close(force: true);
    }
  }

  /// Quick check used to decide between the local and the remote address.
  static Future<bool> isReachable(
    String baseUrl, {
    bool allowSelfSigned = false,
    Duration timeout = const Duration(milliseconds: 1800),
  }) async {
    final client = _client(allowSelfSigned, timeout);
    try {
      final r =
          await _get(client, Uri.parse('$baseUrl/manifest.json'), timeout);
      return r.status < 500;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Local address when the phone is at home, otherwise the main address.
  static Future<String> pickBaseUrl(HomeServer server) async {
    if (server.hasLocalUrl) {
      final local = server.localUrl!;
      final ok =
          await isReachable(local, allowSelfSigned: server.allowSelfSigned);
      if (ok) {
        return local;
      }
    }
    return server.url;
  }

  static HttpClient _client(bool allowSelfSigned, Duration timeout) {
    final client = HttpClient()..connectionTimeout = timeout;
    if (allowSelfSigned) {
      client.badCertificateCallback = (cert, host, port) => true;
    }
    return client;
  }

  static Future<_Response> _get(
    HttpClient client,
    Uri uri,
    Duration timeout,
  ) async {
    final request = await client.getUrl(uri).timeout(timeout);
    request.headers.set(HttpHeaders.acceptHeader, '*/*');
    final response = await request.close().timeout(timeout);
    final body = await response
        .transform(const Utf8Decoder(allowMalformed: true))
        .join()
        .timeout(timeout);
    return _Response(response.statusCode, body);
  }
}

class _Response {
  const _Response(this.status, this.body);
  final int status;
  final String body;
}
