import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

/// One phone permission the app can use, with the reason shown to the user.
class PhoneAccess {
  const PhoneAccess({
    required this.permission,
    required this.title,
    required this.reason,
    required this.icon,
  });

  final Permission permission;
  final String title;
  final String reason;
  final IconData icon;
}

/// Everything the app asks for. Order = order on the permissions screen.
final List<PhoneAccess> phoneAccessList = [
  const PhoneAccess(
    permission: Permission.notification,
    title: 'Notifications',
    reason: 'Alerts from your home: doorbell, alarms, automations.',
    icon: Icons.notifications_active_outlined,
  ),
  const PhoneAccess(
    permission: Permission.locationWhenInUse,
    title: 'Location',
    reason: 'Lets your home know when you arrive or leave (presence).',
    icon: Icons.location_on_outlined,
  ),
  const PhoneAccess(
    permission: Permission.camera,
    title: 'Camera',
    reason: 'Scan QR codes, take photos and use video intercoms.',
    icon: Icons.photo_camera_outlined,
  ),
  const PhoneAccess(
    permission: Permission.microphone,
    title: 'Microphone',
    reason: 'Voice control and two-way audio on intercoms.',
    icon: Icons.mic_none_rounded,
  ),
  const PhoneAccess(
    permission: Permission.photos,
    title: 'Photos',
    reason: 'Upload pictures to your dashboard (for example a floor plan).',
    icon: Icons.photo_library_outlined,
  ),
];

bool isAllowed(PermissionStatus status) =>
    status.isGranted || status.isLimited || status.isProvisional;

/// Asks for every permission that has not been answered yet.
Future<void> requestAllPhoneAccess() async {
  for (final access in phoneAccessList) {
    final status = await access.permission.status;
    if (!isAllowed(status) && !status.isPermanentlyDenied) {
      await access.permission.request();
    }
  }
}

/// Asks for one permission if needed. Returns true when it is allowed.
Future<bool> ensurePermission(Permission permission) async {
  var status = await permission.status;
  if (isAllowed(status)) {
    return true;
  }
  if (status.isPermanentlyDenied) {
    return false;
  }
  status = await permission.request();
  return isAllowed(status);
}
