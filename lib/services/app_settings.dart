import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Réglages réglables depuis l'écran Paramètres, persistés localement pour
/// survivre aux redémarrages de l'app et du service d'arrière-plan (c'est ce
/// service, pas juste l'écran Settings, qui doit pouvoir les relire).
class AppSettings {
  final String numeroExpediteurAutorise; // numéro Celtiis à filtrer en entrée
  final double tauxConversion; // FCFA par kWh
  final String numeroAlerte; // numéro qui reçoit le SMS "crédit épuisé"
  // NOUVEAU : false tant que la lecture de SharedPreferences n'est pas
  // terminée. Sans ça, l'UI initialisait ses champs texte avec les valeurs
  // par défaut (vides) AVANT que les valeurs persistées n'arrivent, et ne
  // les mettait jamais à jour ensuite -> numéros "oubliés" au redémarrage
  // alors qu'ils étaient bien sauvegardés.
  final bool charge;

  const AppSettings({
    this.numeroExpediteurAutorise = '',
    this.tauxConversion = 250,
    this.numeroAlerte = '',
    this.charge = false,
  });

  AppSettings copyWith({
    String? numeroExpediteurAutorise,
    double? tauxConversion,
    String? numeroAlerte,
    bool? charge,
  }) {
    return AppSettings(
      numeroExpediteurAutorise:
          numeroExpediteurAutorise ?? this.numeroExpediteurAutorise,
      tauxConversion: tauxConversion ?? this.tauxConversion,
      numeroAlerte: numeroAlerte ?? this.numeroAlerte,
      charge: charge ?? this.charge,
    );
  }
}

class AppSettingsController extends StateNotifier<AppSettings> {
  AppSettingsController() : super(const AppSettings()) {
    _charger();
  }

  static const _kNumeroExpediteur = 'numero_expediteur_autorise';
  static const _kTaux = 'taux_conversion';
  static const _kNumeroAlerte = 'numero_alerte';

  Future<void> _charger() async {
    final prefs = await SharedPreferences.getInstance();
    state = AppSettings(
      numeroExpediteurAutorise: prefs.getString(_kNumeroExpediteur) ?? '',
      tauxConversion: prefs.getDouble(_kTaux) ?? 250,
      numeroAlerte: prefs.getString(_kNumeroAlerte) ?? '',
      charge: true,
    );
  }

  Future<void> setNumeroExpediteurAutorise(String numero) async {
    state = state.copyWith(numeroExpediteurAutorise: numero);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kNumeroExpediteur, numero);
  }

  Future<void> setTauxConversion(double taux) async {
    state = state.copyWith(tauxConversion: taux);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kTaux, taux);
  }

  Future<void> setNumeroAlerte(String numero) async {
    state = state.copyWith(numeroAlerte: numero);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kNumeroAlerte, numero);
  }
}

final appSettingsProvider =
    StateNotifierProvider<AppSettingsController, AppSettings>(
  (ref) => AppSettingsController(),
);
