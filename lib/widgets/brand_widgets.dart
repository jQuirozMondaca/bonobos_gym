import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';

/// Marca de agua de fondo con el rostro/silueta estilizada de un gorila
/// inspirada en los afiches de Bonobos Gym.
/// Se envuelve en [IgnorePointer] para que nunca bloquee toques en la UI.
class GorillaWatermarkBackground extends StatelessWidget {
  final double opacity;

  const GorillaWatermarkBackground({super.key, this.opacity = 0.08});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Positioned.fill(
        child: CustomPaint(painter: _GorillaWatermarkPainter(opacity: opacity)),
      ),
    );
  }
}

/// Pintor vectorial para la silueta estilizada del gorila en verde limón ácido.
class _GorillaWatermarkPainter extends CustomPainter {
  final double opacity;

  _GorillaWatermarkPainter({required this.opacity});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.acidLime.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fillPaint = Paint()
      ..color = AppTheme.acidLime.withValues(alpha: opacity * 0.35)
      ..style = PaintingStyle.fill;

    final center = Offset(size.width * 0.5, size.height * 0.54);
    final scale = math.min(size.width, size.height) * 0.42;

    // 1. Cráneo / contorno superior de la cabeza del gorila
    final headPath = Path();
    headPath.moveTo(center.dx - scale * 0.55, center.dy - scale * 0.15);
    headPath.cubicTo(
      center.dx - scale * 0.65,
      center.dy - scale * 0.78,
      center.dx + scale * 0.65,
      center.dy - scale * 0.78,
      center.dx + scale * 0.55,
      center.dy - scale * 0.15,
    );

    // 2. Mandíbula y mentón robusto
    headPath.quadraticBezierTo(
      center.dx + scale * 0.52,
      center.dy + scale * 0.42,
      center.dx,
      center.dy + scale * 0.58,
    );
    headPath.quadraticBezierTo(
      center.dx - scale * 0.52,
      center.dy + scale * 0.42,
      center.dx - scale * 0.55,
      center.dy - scale * 0.15,
    );
    headPath.close();

    canvas.drawPath(headPath, fillPaint);
    canvas.drawPath(headPath, paint);

    // 3. Cresta / ceja pronunciada característica del gorila
    final browPath = Path();
    browPath.moveTo(center.dx - scale * 0.46, center.dy - scale * 0.12);
    browPath.quadraticBezierTo(
      center.dx,
      center.dy - scale * 0.26,
      center.dx + scale * 0.46,
      center.dy - scale * 0.12,
    );
    canvas.drawPath(browPath, paint);

    // 4. Ojos intensos bajo la cresta
    final leftEye = Offset(center.dx - scale * 0.20, center.dy - scale * 0.03);
    final rightEye = Offset(center.dx + scale * 0.20, center.dy - scale * 0.03);
    canvas.drawCircle(leftEye, scale * 0.055, paint);
    canvas.drawCircle(rightEye, scale * 0.055, paint);

    // 5. Nariz ancha y fosas nasales
    final nosePath = Path();
    nosePath.moveTo(center.dx - scale * 0.16, center.dy + scale * 0.14);
    nosePath.quadraticBezierTo(
      center.dx,
      center.dy + scale * 0.04,
      center.dx + scale * 0.16,
      center.dy + scale * 0.14,
    );
    nosePath.quadraticBezierTo(
      center.dx,
      center.dy + scale * 0.24,
      center.dx - scale * 0.16,
      center.dy + scale * 0.14,
    );
    canvas.drawPath(nosePath, paint);

    // 6. Línea de boca / expresión firme
    final mouthPath = Path();
    mouthPath.moveTo(center.dx - scale * 0.24, center.dy + scale * 0.34);
    mouthPath.quadraticBezierTo(
      center.dx,
      center.dy + scale * 0.29,
      center.dx + scale * 0.24,
      center.dy + scale * 0.34,
    );
    canvas.drawPath(mouthPath, paint);
  }

  @override
  bool shouldRepaint(covariant _GorillaWatermarkPainter oldDelegate) {
    return oldDelegate.opacity != opacity;
  }
}

/// Emblema circular de Bonobos Gym con la estética del logo:
/// fondo negro, acentos en verde limón ácido, título BONOBOS en blanco
/// y GYM destacado en verde limón.
class BonobosLogoBadge extends StatelessWidget {
  final double size;
  final bool showSubtitle;

  const BonobosLogoBadge({
    super.key,
    this.size = 132,
    this.showSubtitle = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppTheme.backgroundBlack,
        border: Border.all(color: AppTheme.acidLime, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: AppTheme.acidLime.withValues(alpha: 0.22),
            blurRadius: 18,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Marca de agua sutil del gorila dentro del círculo
          GorillaWatermarkBackground(opacity: 0.12),

          // Anillo interior decorativo tipo trazo de pincel/aro
          Container(
            width: size * 0.86,
            height: size * 0.86,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: AppTheme.textMuted.withValues(alpha: 0.35),
                width: 1.2,
              ),
            ),
          ),

          // Tipografía principal del emblema
          Padding(
            padding: EdgeInsets.symmetric(horizontal: size * 0.08),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showSubtitle) ...[
                  Text(
                    'GIMNASIO PRIVADO',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppTheme.textWhite,
                      fontSize: math.max(6.5, size * 0.052),
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  'BONOBOS',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.textWhite,
                    fontSize: math.max(13, size * 0.145),
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    letterSpacing: 0.6,
                    height: 1.0,
                  ),
                ),
                Text(
                  'GYM',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppTheme.acidLime,
                    fontSize: math.max(12, size * 0.135),
                    fontWeight: FontWeight.w900,
                    fontStyle: FontStyle.italic,
                    letterSpacing: 1.2,
                    height: 1.05,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
