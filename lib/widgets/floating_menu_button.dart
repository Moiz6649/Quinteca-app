import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../brand.dart';
import '../services/storage.dart';
import 'brand_mark.dart';

/// Small round Quinteca button floating above the dashboard.
/// Tap: open the app menu. Drag: move it anywhere (position is remembered).
class FloatingMenuButton extends StatefulWidget {
  const FloatingMenuButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<FloatingMenuButton> createState() => _FloatingMenuButtonState();
}

class _FloatingMenuButtonState extends State<FloatingMenuButton> {
  static const double _size = 46;
  Offset? _offset;

  /// The button fades back after a few seconds so it doesn't cover the panel.
  bool _active = true;
  Timer? _fade;

  @override
  void initState() {
    super.initState();
    _wake();
  }

  @override
  void dispose() {
    _fade?.cancel();
    super.dispose();
  }

  void _wake() {
    _fade?.cancel();
    if (!_active) {
      setState(() => _active = true);
    }
    _fade = Timer(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() => _active = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxX = math.max(0.0, constraints.maxWidth - _size);
        final maxY = math.max(0.0, constraints.maxHeight - _size);
        final current = _offset ??
            Offset(appStorage.buttonX * maxX, appStorage.buttonY * maxY);
        final left = current.dx.clamp(0.0, maxX).toDouble();
        final top = current.dy.clamp(0.0, maxY).toDouble();

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: GestureDetector(
                onTap: () {
                  _wake();
                  widget.onPressed();
                },
                onPanDown: (_) => _wake(),
                onPanUpdate: (details) => setState(
                  () => _offset = Offset(left, top) + details.delta,
                ),
                onPanEnd: (_) {
                  _wake();
                  final o = _offset;
                  if (o == null) {
                    return;
                  }
                  final fx = maxX == 0
                      ? 0.0
                      : (o.dx.clamp(0.0, maxX) / maxX).toDouble();
                  final fy = maxY == 0
                      ? 0.0
                      : (o.dy.clamp(0.0, maxY) / maxY).toDouble();
                  appStorage.setButtonPosition(fx, fy);
                },
                child: Semantics(
                  button: true,
                  label: '${Brand.appName} menu',
                  child: AnimatedOpacity(
                    opacity: _active ? 1 : 0.45,
                    duration: const Duration(milliseconds: 400),
                    child: AnimatedScale(
                      scale: _active ? 1 : 0.88,
                      duration: const Duration(milliseconds: 400),
                      curve: Curves.easeOutCubic,
                      child: Container(
                        width: _size,
                        height: _size,
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Brand.primary.withValues(alpha: 0.9),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.75),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const BrandMarkWhite(size: 30),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
