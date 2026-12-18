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
