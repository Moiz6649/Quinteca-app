import 'dart:ui' show Color;

/// Parses "#rgb", "#rrggbb", "#rrggbbaa", "rgb(r, g, b)" and "rgba(...)".
/// Returns null for anything else or for fully transparent colours.
Color? parseCssColor(String? input) {
  if (input == null) {
    return null;
  }
  final s = input.trim().toLowerCase();
  if (s.isEmpty) {
    return null;
  }

  if (s.startsWith('#')) {
    var hex = s.substring(1);
    if (hex.length == 3) {
      hex = hex.split('').map((c) => '$c$c').join();
    }
    if (hex.length == 6) {
      hex = 'ff$hex';
    } else if (hex.length == 8) {
      final alpha = hex.substring(6);
      if (alpha == '00') {
        return null;
      }
      hex = 'ff${hex.substring(0, 6)}';
    } else {
      return null;
    }
    final value = int.tryParse(hex, radix: 16);
    return value == null ? null : Color(value);
  }

  final match = RegExp(r'rgba?\(([^)]+)\)').firstMatch(s);
  if (match != null) {
    final parts = match
        .group(1)!
        .split(RegExp(r'[\s,/]+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length < 3) {
      return null;
    }
    if (parts.length > 3) {
      final a = parts[3];
      final alpha = a.endsWith('%')
          ? (double.tryParse(a.substring(0, a.length - 1)) ?? 100) / 100
          : (double.tryParse(a) ?? 1);
      if (alpha <= 0) {
        return null;
      }
    }
    return Color.fromARGB(
      255,
      _channel(parts[0]),
      _channel(parts[1]),
      _channel(parts[2]),
    );
  }
  return null;
}

int _channel(String p) {
  final double v;
  if (p.endsWith('%')) {
    v = (double.tryParse(p.substring(0, p.length - 1)) ?? 0) * 2.55;
  } else {
    v = double.tryParse(p) ?? 0;
  }
  return v.round().clamp(0, 255).toInt();
}
