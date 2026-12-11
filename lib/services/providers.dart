import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/credit.dart';
import '../data/models/reading.dart';
import '../data/repositories/compteur_repository.dart';
import 'credit_max_service.dart';

/// Remplacer MockCompteurRepository() par l'implémentation réelle
/// une fois le BLE + SQLite branchés.
final compteurRepositoryProvider = Provider<CompteurRepository>((ref) {
  // return MockCompteurRepository(); // données factices pour dev UI
  return RealCompteurRepository(); // BLE + SQLite réels
});

final readingsStreamProvider = StreamProvider<Reading>((ref) {
  final repo = ref.watch(compteurRepositoryProvider);
  return repo.readingsStream;
});

final historiqueProvider = StreamProvider<List<Reading>>((ref) {
  final repo = ref.watch(compteurRepositoryProvider);
  return repo.historiqueStream;
});

final creditsProvider = StreamProvider<List<Credit>>((ref) {
  final repo = ref.watch(compteurRepositoryProvider);
  return repo.creditsStream;
});

final bleConnectedProvider = StreamProvider<bool>((ref) {
  final repo = ref.watch(compteurRepositoryProvider);
  return repo.bleConnectionStream;
});

// NOUVEAU : référence dynamique de la jauge (voir CreditMaxService).
// La recharge est traitée dans l'isolate du service (voir
// background_service.dart), donc le stream local ne sert qu'à la valeur
// initiale déjà persistée ; les mises à jour arrivent via invoke('kwh_max').
final kwhMaxProvider = StreamProvider<double>((ref) async* {
  yield await CreditMaxService.instance.getKwhMax();
  yield* FlutterBackgroundService()
      .on('kwh_max')
      .map((e) => (e?['value'] as num?)?.toDouble() ?? 0);
});
