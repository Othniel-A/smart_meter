import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// Référence ("max") utilisée par la jauge kWh : ce n'est PAS une capacité
/// fixe, mais le total actuellement disponible.
///
/// Règle : au moment d'une recharge, le nouveau max = kwh restant juste
/// avant la recharge + kwh ajouté. Si aucun crédit n'était en cours
/// (kwh restant = 0), le max redevient simplement le kwh ajouté. Si une
/// recharge arrive alors qu'il restait déjà du crédit, ce reliquat est
/// bien pris en compte dans le nouveau max (sinon la jauge redeviendrait
/// pleine avec une base trop petite).
class CreditMaxService {
  CreditMaxService._();
  static final CreditMaxService instance = CreditMaxService._();

  static const _kKwhMax = 'kwh_max';

  final _controller = StreamController<double>.broadcast();

  Future<double> getKwhMax() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_kKwhMax) ?? 0;
  }

  /// À appeler juste après une recharge réussie (envoi BLE OK ou non, peu
  /// importe : le crédit est de toute façon déjà journalisé côté SMS).
  Future<double> enregistrerRecharge({
    required double kwhRestantAvant,
    required double kwhAjoute,
  }) async {
    final nouveauMax = kwhRestantAvant + kwhAjoute;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kKwhMax, nouveauMax);
    _controller.add(nouveauMax);
    return nouveauMax;
  }

  /// Flux : valeur courante immédiatement, puis mises à jour à chaque
  /// nouvelle recharge.
  Stream<double> get kwhMaxStream async* {
    yield await getKwhMax();
    yield* _controller.stream;
  }

  void dispose() => _controller.close();
}
