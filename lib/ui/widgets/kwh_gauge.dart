import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// Jauge circulaire statique (peinte une fois, pas de rebuild en boucle)
/// affichant le kWh restant par rapport à `kwhMax`, qui n'est PAS une
/// capacité fixe mais le total actuellement disponible (calculé par
/// CreditMaxService à chaque recharge, en tenant compte du crédit déjà
/// en cours). `kwhMax = 50` n'est qu'un repli si l'appelant n'a pas encore
/// de valeur connue.
class KwhGauge extends StatelessWidget {
  final double kwhRestant;
  final double kwhMax;

  const KwhGauge({
    super.key,
    required this.kwhRestant,
    this.kwhMax = 50,
  });

  Color get _color {
    final ratio = kwhMax == 0 ? 0 : kwhRestant / kwhMax;
    if (ratio <= 0.03) return AppColors.danger; // rouge : 0%-3%
    if (ratio <= 0.1) return AppColors.warning; // jaune : 3%-10%
    return AppColors.primary; // vert : 10%-100%
  }

  @override
  Widget build(BuildContext context) {
    final ratio = (kwhMax == 0 ? 0 : kwhRestant / kwhMax).clamp(0.0, 1.0);
    return SizedBox(
      width: 220,
      height: 220,
      child: CustomPaint(
        painter: _GaugePainter(ratio: ratio.toDouble(), color: _color),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                kwhRestant.toStringAsFixed(2),
                style: TextStyle(
                  fontSize: 42,
                  fontWeight: FontWeight.bold,
                  color: _color,
                ),
              ),
              const Text(
                'kWh restant',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 14),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double ratio;
  final Color color;

  _GaugePainter({required this.ratio, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 10;

    final backgroundPaint = Paint()
      ..color = AppColors.surfaceVariant
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    final foregroundPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    const startAngle = -pi / 2;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      0,
      2 * pi,
      false,
      backgroundPaint,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startAngle,
      2 * pi * ratio,
      false,
      foregroundPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) =>
      oldDelegate.ratio != ratio || oldDelegate.color != color;
}
