import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../brand.dart';
import '../services/permissions.dart';
import '../services/storage.dart';
import '../theme.dart';
import '../widgets/brand_background.dart';

/// Shows every phone permission with its state and a switch to allow it.
/// Also used once after sign-in as an onboarding step ([isOnboarding]).
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key, this.isOnboarding = false});

  final bool isOnboarding;

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen>
    with WidgetsBindingObserver {
  final Map<Permission, PermissionStatus> _status = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the phone's settings app.
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    for (final access in phoneAccessList) {
      _status[access.permission] = await access.permission.status;
    }
    if (mounted) {
      setState(() {});
    }
  }

  bool get _allAllowed => phoneAccessList.every((a) {
        final s = _status[a.permission];
        return s != null && isAllowed(s);
      });

  Future<void> _request(PhoneAccess access) async {
    HapticFeedback.selectionClick();
    final current = _status[access.permission];
    if (current != null &&
        (isAllowed(current) || current.isPermanentlyDenied)) {
      // Turning a permission off, or one the phone blocks: only the phone's
      // settings can change it.
      await openAppSettings();
      return;
    }
    await access.permission.request();
    await _refresh();
  }

  Future<void> _allowAll() async {
    setState(() => _busy = true);
    await requestAllPhoneAccess();
    await _refresh();
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    if (widget.isOnboarding) {
      await _finish();
    }
  }

  Future<void> _finish() async {
    await appStorage.setPermissionsAsked(true);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final allowedCount = phoneAccessList.where((a) {
      final s = _status[a.permission];
      return s != null && isAllowed(s);
    }).length;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          appStorage.setPermissionsAsked(true);
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: const Color(0xFF07182B),
        ),
        child: BrandBackground(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: widget.isOnboarding
                ? null
                : AppBar(title: const Text('Phone access')),
            body: SafeArea(
              top: widget.isOnboarding,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    children: [
                      if (widget.isOnboarding) ...[
                        const SizedBox(height: 12),
                        Center(
                          child: Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [
                                  Brand.accent,
                                  Brand.accent.withValues(alpha: 0.55)
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Brand.accent.withValues(alpha: 0.35),
                                  blurRadius: 24,
                                ),
                              ],
                            ),
                            child: const Icon(Icons.shield_rounded,
                                size: 38, color: BrandColors.onAccent),
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'Make ${Brand.appName} work for you',
                          textAlign: TextAlign.center,
                          style: text.headlineSmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Allow these so your home can alert you, know when '
                          'you arrive, and let you talk at the door.',
                          textAlign: TextAlign.center,
                          style:
                              text.bodyMedium?.copyWith(color: Colors.white70),
                        ),
                        const SizedBox(height: 24),
                      ] else ...[
                        Text(
                          '$allowedCount of ${phoneAccessList.length} allowed',
                          style:
                              text.bodyMedium?.copyWith(color: Colors.white70),
                        ),
                        const SizedBox(height: 14),
                      ],
                      for (final access in phoneAccessList) ...[
                        _PermissionCard(
                          access: access,
                          status: _status[access.permission],
                          onTap: () => _request(access),
                        ),
                        const SizedBox(height: 10),
                      ],
                      const SizedBox(height: 14),
                      if (!_allAllowed)
                        BrandButton(
                          label: 'Allow all',
                          busyLabel: 'Asking...',
                          busy: _busy,
                          onPressed: _allowAll,
                        )
                      else if (widget.isOnboarding)
                        BrandButton(label: 'Continue', onPressed: _finish),
                      if (widget.isOnboarding && !_allAllowed) ...[
                        const SizedBox(height: 6),
                        TextButton(
                          style: TextButton.styleFrom(
                              foregroundColor: Colors.white70),
                          onPressed: _finish,
                          child: const Text('Not now'),
                        ),
                      ],
                      if (!widget.isOnboarding) ...[
                        const SizedBox(height: 6),
                        TextButton.icon(
                          style: TextButton.styleFrom(
                              foregroundColor: Colors.white70),
                          onPressed: openAppSettings,
                          icon: const Icon(Icons.open_in_new_rounded, size: 18),
                          label: const Text('Open phone settings'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    required this.access,
    required this.status,
    required this.onTap,
  });

  final PhoneAccess access;
  final PermissionStatus? status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final allowed = status != null && isAllowed(status!);
    final blocked = status?.isPermanentlyDenied ?? false;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        color: allowed
            ? Brand.accent.withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: allowed
              ? Brand.accent.withValues(alpha: 0.45)
              : Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: allowed
                        ? Brand.accent
                        : Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    access.icon,
                    color: allowed ? BrandColors.onAccent : Colors.white,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        access.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        blocked
                            ? 'Blocked - tap to open phone settings'
                            : access.reason,
                        style: TextStyle(
                          color: blocked
                              ? const Color(0xFFFFB4A9)
                              : Colors.white60,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IgnorePointer(
                  child: Switch(value: allowed, onChanged: (_) {}),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
