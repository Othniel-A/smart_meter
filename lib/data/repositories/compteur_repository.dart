import 'dart:async';

import 'package:flutter_background_service/flutter_background_service.dart';

import '../db/database_helper.dart';
import '../models/credit.dart';
import '../models/reading.dart';

/// Contrat que devra respecter la future implémentation réelle
/// (BLE + SQLite + SMS). Permet de construire l'UI dès maintenant
/// sans dépendre du matériel.
abstract class CompteurRepository {
  Stream<Reading> get readingsStream;
  Future<List<Reading>> getHistorique({int limit = 100});
  // NOUVEAU : flux qui réémet l'historique à chaque nouveau relevé, pour que
  // l'écran Historique reste à jour sans redémarrer l'app (avant, il restait
  // figé sur l'état capturé au tout premier chargement).
  Stream<List<Reading>> get historiqueStream;
  Future<List<Credit>> getCredits({int limit = 50});
  // NOUVEAU : flux qui réémet la liste des crédits à chaque nouvelle
  // insertion (SMS traité), pour que l'écran Notifications se mette à jour
  // sans que l'utilisateur ait à revenir sur l'écran.
  Stream<List<Credit>> get creditsStream;
  Stream<bool> get bleConnectionStream;
}

/// Implémentation réelle : BLE pour le flux temps réel, SQLite pour l'historique.
///
/// NOUVEAU : le BLE (et l'insertion des relevés en base) tourne maintenant
/// dans l'isolate du service d'arrière-plan (voir background_service.dart),
/// PAS dans cet isolate UI — un `BleService.instance` lu ici serait un objet
/// différent, jamais connecté. On écoute donc les événements relayés par le
/// service via `invoke()`, et on ne fait plus l'insertion ici (déjà faite
/// côté service).
class RealCompteurRepository implements CompteurRepository {
  final _db = DatabaseHelper.instance;
  final _bgService = FlutterBackgroundService();

  /// NOUVEAU : `service.on(...)` ne relaie que les futurs événements — si
  /// l'UI se (ré)abonne alors que l'état (connecté/dernier relevé) est déjà
  /// établi depuis un moment côté service, rien n'arrive jamais et l'écran
  /// reste bloqué (ex : "Compteur non connecté" après réouverture de
  /// l'app alors que le BLE est toujours connecté en arrière-plan).
  /// Ce flux demande donc l'état courant ('get_status') dès qu'on s'y
  /// abonne, en plus d'écouter les changements futurs.
  Stream<T> _flux<T>(String evenement, T Function(Map) map) {
    late final StreamController<T> controller;
    StreamSubscription? sub;
    controller = StreamController<T>.broadcast(
      onListen: () {
        sub = _bgService.on(evenement).listen((event) {
          if (event != null) controller.add(map(event));
        });
        _bgService.invoke('get_status');
      },
      onCancel: () => sub?.cancel(),
    );
    return controller.stream;
  }

  @override
  Stream<Reading> get readingsStream =>
      _flux('reading', (event) => Reading.fromMap(Map<String, dynamic>.from(event)));

  @override
  Stream<bool> get bleConnectionStream => _flux(
      'connexion', (event) => event['connected'] as bool? ?? false);

  @override
  Future<List<Reading>> getHistorique({int limit = 100}) =>
      _db.getReadings(limit: limit);

  @override
  Stream<List<Reading>> get historiqueStream async* {
    yield await _db.getReadings();
    yield* _bgService
        .on('db_changed')
        .where((e) => e?['type'] == 'reading')
        .asyncMap((_) => _db.getReadings());
  }

  @override
  Future<List<Credit>> getCredits({int limit = 50}) =>
      _db.getCredits(limit: limit);

  @override
  Stream<List<Credit>> get creditsStream async* {
    yield await _db.getCredits();
    yield* _bgService
        .on('db_changed')
        .where((e) => e?['type'] == 'credit')
        .asyncMap((_) => _db.getCredits());
  }
}

/// Implémentation factice (mock) utilisée le temps de développer les écrans.
/// À remplacer par une implémentation branchée sur BleService + DatabaseHelper.
class MockCompteurRepository implements CompteurRepository {
  final _readingsController = Stream<Reading>.periodic(
    const Duration(seconds: 5),
    (i) => Reading(
      kwhRestant: (50 - i * 0.3).clamp(0, 50).toDouble(),
      consommationInstantanee: 120 + (i % 5) * 15,
      timestamp: DateTime.now(),
    ),
  ).asBroadcastStream();

  @override
  Stream<Reading> get readingsStream => _readingsController;

  @override
  Stream<bool> get bleConnectionStream => Stream.value(true);

  @override
  Future<List<Reading>> getHistorique({int limit = 100}) async {
    final now = DateTime.now();
    return List.generate(
      20,
      (i) => Reading(
        id: i,
        kwhRestant: (48 - i * 1.2).clamp(0, 50).toDouble(),
        consommationInstantanee: 100 + (i % 7) * 20,
        timestamp: now.subtract(Duration(minutes: i * 2)),
      ),
    ).reversed.toList();
  }

  @override
  Stream<List<Reading>> get historiqueStream =>
      Stream.fromFuture(getHistorique().then((l) => l.reversed.toList()));

  @override
  Future<List<Credit>> getCredits({int limit = 50}) async {
    final now = DateTime.now();
    return [
      Credit(
        id: 1,
        montant: 2000,
        kwhConverti: 8.0,
        timestamp: now.subtract(const Duration(hours: 3)),
        status: CreditStatus.envoyeAuCompteur,
      ),
      Credit(
        id: 2,
        montant: 1000,
        kwhConverti: 4.0,
        timestamp: now.subtract(const Duration(days: 1)),
        status: CreditStatus.envoyeAuCompteur,
      ),
      Credit(
        id: 3,
        montant: 5000,
        kwhConverti: 20.0,
        timestamp: now.subtract(const Duration(days: 3)),
        status: CreditStatus.envoyeAuCompteur,
      ),
    ];
  }

  @override
  Stream<List<Credit>> get creditsStream => Stream.fromFuture(getCredits());
}
