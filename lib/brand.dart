import 'package:material_ui/material_ui.dart';

/// Everything that makes the app "Quinteca" lives here.
/// Change these values (and the images in assets/brand/) to re-brand the app.
class Brand {
  Brand._();

  static const String appName = 'Quinteca';
  static const String company = 'Quinteca, Lda.';
  static const String tagline = 'Smart home control';
  static const String version = '1.0.0';

  /// Main brand colour (status bar while loading, buttons, splash).
  static const Color primary = Color(0xFF0E2A47);

  /// Accent colour (progress bars, highlights).
  static const Color accent = Color(0xFF2BB3A3);

  /// The dashboard page the app opens on the controller (Intellect
  /// Dashboard). The rest of Home Assistant's interface is never shown.
  static const String panelPath = '/intellect';

  /// Its address before version 1.138; newer versions forward it.
  static const String oldPanelPath = '/quint';

  /// Optional links shown under Settings > About. Leave empty to hide.
  static const String supportUrl = '';
  static const String supportEmail = '';

  /// Added to the web view user agent so you can recognise the app in logs.
  static const String userAgentSuffix = 'QuintecaApp/$version';
}
