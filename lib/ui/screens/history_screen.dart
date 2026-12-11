import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/reading.dart';
import '../../services/providers.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historiqueAsync = ref.watch(historiqueProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Historique')),
      body: historiqueAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (readings) {
          if (readings.isEmpty) {
            return Center(
              child: Text('Aucune donnée disponible',
                  style: TextStyle(color: AppColors.textSecondary)),
            );
          }
          // FIX : `readings` est trié du plus récent au plus ancien (DESC,
          // comme la requête SQL). L'ancien code faisait `.reversed.take(30)`
          // ce qui prenait les 30 relevés les plus ANCIENS de la liste
          // (jusqu'à 100) au lieu des plus récents — d'où les relevés à
          // 0.0 kWh du tout début affichés à la place des relevés actuels.
          final recents = readings.take(30).toList();

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 20, 20, 8),
                  child: SizedBox(
                    height: 200,
                    // Le graphique se lit de gauche (ancien) à droite
                    // (récent), donc on repasse en ordre chronologique ici.
                    child: _ConsoChart(readings: recents.reversed.toList()),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text('Relevés récents',
                  style: TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              ...recents.map((r) => _ReadingTile(r)),
            ],
          );
        },
      ),
    );
  }
}

class _ConsoChart extends StatelessWidget {
  final List<Reading> readings;

  const _ConsoChart({required this.readings});

  @override
  Widget build(BuildContext context) {
    final spots = <FlSpot>[
      for (var i = 0; i < readings.length; i++)
        FlSpot(i.toDouble(), readings[i].consommationInstantanee),
    ];

    return LineChart(
      LineChartData(
        gridData: const FlGridData(show: false),
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: false),
        lineTouchData: const LineTouchData(enabled: false),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            color: AppColors.primary,
            barWidth: 2,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: AppColors.primary.withOpacity(0.08),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadingTile extends StatelessWidget {
  final Reading reading;

  const _ReadingTile(this.reading);

  @override
  Widget build(BuildContext context) {
    final dateStr =
        DateFormat('dd/MM HH:mm', 'fr_FR').format(reading.timestamp);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const Icon(Icons.circle, size: 8, color: AppColors.textSecondary),
          const SizedBox(width: 12),
          Text(dateStr,
              style: const TextStyle(color: AppColors.textSecondary)),
          const Spacer(),
          Text(
            '${reading.kwhRestant.toStringAsFixed(2)} kWh',
            style: const TextStyle(
                color: AppColors.textPrimary, fontWeight: FontWeight.w500),
          ),
          const SizedBox(width: 10),
          Text(
            '${reading.consommationInstantanee.toStringAsFixed(0)} W',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
