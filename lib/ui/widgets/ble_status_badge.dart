import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

class BleStatusBadge extends StatelessWidget {
  final bool connected;

  const BleStatusBadge({super.key, required this.connected});

  @override
  Widget build(BuildContext context) {
    final color = connected ? AppColors.primary : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.bluetooth, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            connected ? 'Connecté' : 'Déconnecté',
            style: TextStyle(fontSize: 12, color: color),
          ),
        ],
      ),
    );
  }
}
