/// One customer home / controller the app can connect to.
class HomeServer {
  const HomeServer({
    required this.id,
    required this.name,
    required this.url,
    this.localUrl,
    this.allowSelfSigned = false,
  });

  final String id;
  final String name;

  /// Main address. Works from anywhere (remote / Nabu Casa / DDNS URL),
  /// or simply the only address for local-only systems.
  final String url;

  /// Optional local address (e.g. http://192.168.1.10:8123). When it is
  /// reachable the app uses it automatically, otherwise it falls back to [url].
  final String? localUrl;

  /// Accept self-signed HTTPS certificates for this home only.
  final bool allowSelfSigned;

  bool get hasLocalUrl => localUrl != null && localUrl!.isNotEmpty;

  /// Host names that belong to this home. Links to any other host are opened
  /// in the phone's browser instead of inside the app.
  Set<String> get hosts {
    final result = <String>{};
    final main = Uri.tryParse(url);
    if (main != null && main.host.isNotEmpty) {
      result.add(main.host);
    }
    if (hasLocalUrl) {
      final local = Uri.tryParse(localUrl!);
      if (local != null && local.host.isNotEmpty) {
        result.add(local.host);
      }
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'localUrl': localUrl,
        'allowSelfSigned': allowSelfSigned,
      };

  factory HomeServer.fromJson(Map<String, dynamic> json) => HomeServer(
        id: json['id'] as String,
        name: (json['name'] as String?) ?? 'Home',
        url: json['url'] as String,
        localUrl: json['localUrl'] as String?,
        allowSelfSigned: (json['allowSelfSigned'] as bool?) ?? false,
      );
}
