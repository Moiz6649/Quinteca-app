import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_routes.dart';
import '../brand.dart';
import '../models/home_server.dart';
import '../services/display.dart';
import '../services/ha_auth.dart';
import '../services/phone_link.dart';
import '../services/storage.dart';
import '../services/alert_service.dart';
import '../theme.dart';
import '../widgets/brand_background.dart';
import '../widgets/brand_mark.dart';
import 'homes_screen.dart';
import 'permissions_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.server, this.base});

  /// The home that is open (for "Sign out").
  final HomeServer? server;

  /// The address currently in use for it.
  final String? base;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _set(Future<void> Function() save) async {
    HapticFeedback.selectionClick();
    await save();
    await applyDisplaySettings();
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _signOut(HomeServer server) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Sign out of ${server.name}?'),
        content: const Text(
            'You will need your username and password to sign in again.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Sign out')),
        ],
      ),
    );
    if (ok != true) {
      return;
    }
    await HaAuth.signOut(server, widget.base ?? server.url);
    await AlertService.stop();
    try {
      await WebStorageManager.instance().deleteAllData();
      await CookieManager.instance().deleteAllCookies();
    } catch (_) {}
    if (mounted) {
      openServer(context, server);
    }
  }

  Future<void> _open(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final server = widget.server;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: const Color(0xFF07182B),
      ),
      child: BrandBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              if (server != null) ...[
                _AccountCard(server: server, base: widget.base),
                const SizedBox(height: 20),
              ],
              const _Header('Phone'),
              _Group(children: [
                _NavTile(
                  icon: Icons.verified_user_outlined,
                  title: 'Phone access',
                  subtitle: 'Notifications, location, camera, microphone',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) => const PermissionsScreen()),
                  ),
                ),
                _SwitchTile(
                  icon: Icons.battery_charging_full_rounded,
                  title: 'Share phone sensors',
                  subtitle: 'Battery level and charging',
                  value: appStorage.shareSensors,
                  onChanged: (v) => _set(() => appStorage.setShareSensors(v)),
                ),
                _SwitchTile(
                  icon: Icons.my_location_rounded,
                  title: 'Share location',
                  subtitle: 'Home / away automations',
                  value: appStorage.shareLocation,
                  onChanged: (v) => _set(() => appStorage.setShareLocation(v)),
                ),
                if (Platform.isAndroid)
                  _SwitchTile(
                    icon: Icons.notifications_active_rounded,
                    title: 'Alerts when the app is closed',
                    subtitle: 'Doorbell and alarm alerts at any time',
                    value: appStorage.backgroundAlerts,
                    onChanged: (v) => _set(() async {
                      await appStorage.setBackgroundAlerts(v);
                      if (v && server != null) {
                        await AlertService.start(server);
                      } else {
                        await AlertService.stop();
                      }
                    }),
                  ),
                ValueListenableBuilder<String>(
                  valueListenable: PhoneLink.status,
                  builder: (context, value, _) => _InfoTile(
                    icon: Icons.link_rounded,
                    title: 'Home link',
                    subtitle: value,
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              const _Header('Display'),
              _Group(children: [
                _SwitchTile(
                  icon: Icons.light_mode_outlined,
                  title: 'Keep screen on',
                  subtitle: 'For wall-mounted tablets',
                  value: appStorage.keepAwake,
                  onChanged: (v) => _set(() => appStorage.setKeepAwake(v)),
                ),
                _SwitchTile(
                  icon: Icons.fullscreen_rounded,
                  title: 'Full screen',
                  subtitle: 'Hide the status and navigation bars',
                  value: appStorage.fullscreen,
                  onChanged: (v) => _set(() => appStorage.setFullscreen(v)),
                ),
                _SwitchTile(
                  icon: Icons.refresh_rounded,
                  title: 'Pull down to refresh',
                  subtitle: 'Reload the dashboard by pulling down',
                  value: appStorage.pullToRefresh,
                  onChanged: (v) => _set(() => appStorage.setPullToRefresh(v)),
                ),
              ]),
              const SizedBox(height: 20),
              const _Header('Homes'),
              _Group(children: [
                _NavTile(
                  icon: Icons.home_work_outlined,
                  title: 'My homes',
                  subtitle: 'Add, edit or remove controllers',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) => const HomesScreen()),
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              const _Header('About'),
              _Group(children: [
                const ListTile(
                  leading: BrandMark(size: 36),
                  title: Text(Brand.appName,
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text('Version ${Brand.version} · ${Brand.company}'),
                ),
                if (Brand.supportUrl.isNotEmpty)
                  _NavTile(
                    icon: Icons.support_agent_rounded,
                    title: 'Help & support',
                    onTap: () => _open(Uri.parse(Brand.supportUrl)),
                  ),
                if (Brand.supportEmail.isNotEmpty)
                  _NavTile(
                    icon: Icons.email_outlined,
                    title: 'Contact us',
                    subtitle: Brand.supportEmail,
                    onTap: () =>
                        _open(Uri(scheme: 'mailto', path: Brand.supportEmail)),
                  ),
              ]),
              if (server != null) ...[
                const SizedBox(height: 28),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFF8A80),
                    side: const BorderSide(color: Color(0x66FF8A80)),
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: () => _signOut(server),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Sign out',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.server, required this.base});

  final HomeServer server;
  final String? base;

  @override
  Widget build(BuildContext context) {
    final local = server.hasLocalUrl && base == server.localUrl;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [
            Brand.accent.withValues(alpha: 0.28),
            Brand.accent.withValues(alpha: 0.08)
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: Brand.accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: Brand.accent,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.home_rounded,
                color: BrandColors.onAccent, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  server.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: Color(0xFF4ADE80),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Connected · ${local ? 'at home' : 'remote'}',
                        style: const TextStyle(
                            color: Colors.white70, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(const Divider(height: 1, indent: 60));
      }
      items.add(children[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(children: items),
      ),
    );
  }
}

class _IconBox extends StatelessWidget {
  const _IconBox(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: Brand.accent.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(icon, size: 20, color: Brand.accent),
    );
  }
}

class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: _IconBox(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing:
          const Icon(Icons.chevron_right_rounded, color: BrandColors.textFaint),
      onTap: onTap,
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      secondary: _IconBox(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      value: value,
      onChanged: onChanged,
    );
  }
}

class _InfoTile extends StatelessWidget {
  const _InfoTile(
      {required this.icon, required this.title, required this.subtitle});

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: _IconBox(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          color: Brand.accent,
          fontSize: 12,
          letterSpacing: 1.4,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
