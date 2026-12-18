import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';

/// Logo oficial de Bonobos Gym.
class BonobosLogoBadge extends StatelessWidget {
  final double size;

  const BonobosLogoBadge({super.key, this.size = 132});

  @override
  Widget build(BuildContext context) {
    final borderWidth = size < 60 ? 1.5 : 2.5;

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(borderWidth),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppTheme.backgroundBlack,
        border: Border.all(color: AppTheme.acidLime, width: borderWidth),
        boxShadow: [
          BoxShadow(
            color: AppTheme.acidLime.withValues(alpha: 0.22),
            blurRadius: 18,
            spreadRadius: 1,
          ),
        ],
      ),
      child: ClipOval(
        child: Image.asset(
          'assets/images/bonobos_logo.png',
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
        ),
      ),
    );
  }
}
