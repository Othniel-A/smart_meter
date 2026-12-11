import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../services/providers.dart';
import '../widgets/ble_status_badge.dart';
import '../widgets/kwh_gauge.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readingAsync = ref.watch(readingsStreamProvider);
    final bleConnected =
        ref.watch(bleConnectedProvider).asData?.value ?? false;
    final kwhMaxAsync = ref.watch(kwhMaxProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('E-Compteur'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(child: BleStatusBadge(connected: bleConnected)),
          ),
        ],
      ),
      body: _buildBody(context, readingAsync, bleConnected, kwhMaxAsync),
    );
  }

  /// FIX : avant, tant qu'aucune donnée n'était encore arrivée, on affichait
  /// un simple CircularProgressIndicator plein écran, sans distinguer
  /// "pas du tout connecté" de "connecté mais en attente du premier relevé"
  /// — ce qui donnait l'impression que l'app était bloquée pendant un bon
  /// moment après la connexion (le firmware ne publiait rien avant sa
  /// première notification périodique). On distingue maintenant clairement
  /// les 3 états.
  Widget _buildBody(
    BuildContext context,
    AsyncValue readingAsync,
    bool bleConnected,
    AsyncValue<double> kwhMaxAsync,
  ) {
    if (!bleConnected) {
      return _EtatVide(
        icon: Icons.bluetooth_disabled,
        titre: 'Compteur non connecté',
        sousTitre: 'Va dans Paramètres pour appairer ton compteur E-Compteur.',
      );
    }

    return readingAsync.when(
      loading: () => const _EtatVide(
        icon: Icons.hourglass_top,
        titre: 'Connecté — en attente des données',
        sousTitre: 'Le premier relevé du compteur ne devrait plus tarder...',
        spinner: true,
      ),
      error: (e, _) => _EtatVide(
        icon: Icons.error_outline,
        titre: 'Erreur',
        sousTitre: '$e',
      ),
      data: (reading) {
        // Tant que le max n'est pas encore connu (aucune recharge
        // journalisée ce cycle), on se rabat sur le kwh restant courant
        // (ratio 100%, jauge verte) plutôt que d'afficher un ratio faux.
        final kwhMaxConnu = kwhMaxAsync.asData?.value ?? 0;
        final kwhMax = kwhMaxConnu > 0 ? kwhMaxConnu : reading.kwhRestant;

        return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const SizedBox(height: 12),
            KwhGauge(kwhRestant: reading.kwhRestant, kwhMax: kwhMax),
            const SizedBox(height: 32),
            Row(
              children: [
                Expanded(
                  child: _InfoCard(
                    icon: Icons.flash_on,
                    label: 'Conso. instantanée',
                    value:
                        '${reading.consommationInstantanee.toStringAsFixed(0)} W',
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _InfoCard(
                    icon: Icons.access_time,
                    label: 'Dernière mise à jour',
                    value: _formatHeure(reading.timestamp),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _InfoCard(
                    icon: Icons.bolt,
                    label: 'Tension',
                    value: reading.tension != null
                        ? '${reading.tension!.toStringAsFixed(0)} V'
                        : '—',
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _InfoCard(
                    icon: Icons.electrical_services,
                    label: 'Intensité',
                    value: reading.intensite != null
                        ? '${reading.intensite!.toStringAsFixed(2)} A'
                        : '—',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _InfoCard(
                    icon: Icons.speed,
                    label: 'Cos φ',
                    value: reading.cosphi != null
                        ? reading.cosphi!.toStringAsFixed(2)
                        : '—',
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _InfoCard(
                    icon: Icons.graphic_eq,
                    label: 'Fréquence',
                    value: reading.frequence != null
                        ? '${reading.frequence!.toStringAsFixed(1)} Hz'
                        : '—',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ..._buildBanniereCredit(reading.kwhRestant, kwhMax),
          ],
        ),
        );
      },
    );
  }

  /// Bannière à 3 états, alignée sur les mêmes seuils que la jauge
  /// (10 % et 3 % du max courant) :
  /// - ratio = 0 -> "Pas de crédit"
  /// - 0 < ratio <= 3% -> "Crédit bientôt épuisé" (rouge)
  /// - 3% < ratio <= 10% -> "Crédit bientôt épuisé" (orange)
  /// - au-dessus de 10% -> rien affiché
  List<Widget> _buildBanniereCredit(double kwhRestant, double kwhMax) {
    if (kwhRestant <= 0) {
      return [
        _BanniereCredit(
          couleur: AppColors.danger,
          icone: Icons.power_off,
          texte: 'Pas de crédit. Le compteur a coupé l\'alimentation.',
        ),
      ];
    }
    final ratio = kwhMax == 0 ? 0 : kwhRestant / kwhMax;
    if (ratio <= 0.03) {
      return [
        _BanniereCredit(
          couleur: AppColors.danger,
          icone: Icons.warning_amber_rounded,
          texte: 'Crédit presque épuisé. Rechargez dès que possible.',
        ),
      ];
    }
    if (ratio <= 0.1) {
      return [
        _BanniereCredit(
          couleur: AppColors.warning,
          icone: Icons.warning_amber_rounded,
          texte: 'Crédit bientôt épuisé. Rechargez pour éviter une coupure.',
        ),
      ];
    }
    return const [];
  }

  String _formatHeure(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
}

class _EtatVide extends StatelessWidget {
  final IconData icon;
  final String titre;
  final String sousTitre;
  final bool spinner;

  const _EtatVide({
    required this.icon,
    required this.titre,
    required this.sousTitre,
    this.spinner = false,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spinner)
              const Padding(
                padding: EdgeInsets.only(bottom: 20),
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
              )
            else
              Icon(icon, size: 48, color: AppColors.textSecondary),
            const SizedBox(height: 16),
            Text(
              titre,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              sousTitre,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _BanniereCredit extends StatelessWidget {
  final Color couleur;
  final IconData icone;
  final String texte;

  const _BanniereCredit({
    required this.couleur,
    required this.icone,
    required this.texte,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: couleur.withOpacity(0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icone, color: couleur),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              texte,
              style: const TextStyle(color: AppColors.textPrimary),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.primary, size: 20),
            const SizedBox(height: 8),
            Text(value,
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary)),
            const SizedBox(height: 2),
            Text(label,
                style: const TextStyle(
                    fontSize: 12, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }
}
