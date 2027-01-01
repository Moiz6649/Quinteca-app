import 'package:material_ui/material_ui.dart';

import '../brand.dart';

/// The Quinteca logo tile (assets/brand/mark.png), with a fallback.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 64});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: Image.asset(
        'assets/brand/mark.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => Container(
          width: size,
          height: size,
          color: Brand.primary,
          alignment: Alignment.center,
          child: Text(
            Brand.appName.substring(0, 1),
            style: TextStyle(
              color: Colors.white,
              fontSize: size * 0.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// White logo on transparent background (assets/brand/mark_white.png).
class BrandMarkWhite extends StatelessWidget {
  const BrandMarkWhite({super.key, this.size = 96});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      'assets/brand/mark_white.png',
      width: size,
      height: size,
      errorBuilder: (context, error, stack) =>
          Icon(Icons.home_rounded, size: size, color: Colors.white),
    );
  }
}
