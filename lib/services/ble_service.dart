import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../data/models/reading.dart';

/// UUIDs à faire correspondre exactement à ceux définis côté firmware ESP32.
class BleUuids {
  static final serviceUuid = Guid('0000181a-0000-1000-8000-00805f9b34fb');
  static final dataCharUuid = Guid('00002a6e-0000-1000-8000-00805f9b34fb');
  static final creditCharUuid = Guid('00002a6f-0000-1000-8000-00805f9b34fb');
}

class BleService {
  BleService._();
  static final BleService instance = BleService._();

  BluetoothDevice? _device;
  BluetoothCharacteristic? _dataChar;
  BluetoothCharacteristic? _creditChar;

  StreamSubscription<BluetoothConnectionState>? _connStateSub;
  StreamSubscription<List<int>>? _dataValueSub;

  final _readingsController = StreamController<Reading>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();

  Stream<Reading> get readingsStream => _readingsController.stream;
  // FIX : c'était exposé comme `Future<bool> get isBleConnected` côté repository,
  // donc l'UI ne se mettait jamais à jour après le premier appel. On garde le
  // stream ici et on corrige le repository/provider pour l'utiliser (voir plus bas).
  Stream<bool> get connectionStream => _connectionController.stream;

  bool get isConnected => _device != null && _dataChar != null;

  // NOUVEAU : connexion + reconnexion automatique, pensée pour tourner dans
  // l'isolate d'arrière-plan (voir background_service.dart) qui, lui,
  // survit à la fermeture de l'app. Sans ça, une coupure BLE (compteur hors
  // portée, redémarrage du compteur...) laissait l'app déconnectée pour de
  // bon tant que l'utilisateur ne rappuyait pas sur "Appairer un compteur".
  bool _autoConnexionActive = false;
  Timer? _reconnexionTimer;

  Future<void> demarrerAutoConnexion({String deviceName = 'E-COMPTEUR'}) async {
    if (_autoConnexionActive) return; // déjà en cours, évite les doublons
    _autoConnexionActive = true;

    connectionStream.listen((connected) {
      if (!connected) _planifierReconnexion(deviceName);
    });

    await _tenterConnexion(deviceName);
  }

  Future<void> _tenterConnexion(String deviceName) async {
    if (isConnected) return;
    try {
      await scanAndConnect(deviceName: deviceName);
      debugPrint('[BLE] Auto-connexion réussie');
    } catch (e) {
      debugPrint('[BLE] Auto-connexion échouée, nouvelle tentative dans 15s : $e');
      _planifierReconnexion(deviceName);
    }
  }

  void _planifierReconnexion(String deviceName) {
    _reconnexionTimer?.cancel();
    _reconnexionTimer = Timer(const Duration(seconds: 15), () {
      _tenterConnexion(deviceName);
    });
  }

  /// Scanne et se connecte au premier compteur trouvé (nom du device en paramètre).
  /// FIX : ne demande PLUS les permissions ici — cette méthode tourne
  /// maintenant dans l'isolate du service d'arrière-plan (voir
  /// demarrerAutoConnexion / background_service.dart), où permission_handler
  /// ne peut pas être utilisé (lève "should only be used in the main
  /// isolate"). Les permissions BLE doivent déjà avoir été accordées côté
  /// UI avant le démarrage du service (voir main.dart).
  Future<void> scanAndConnect({String deviceName = 'E-COMPTEUR'}) async {
    await _verifierBluetoothActif();
    debugPrint('[BLE] Bluetooth actif');

    // FIX : on s'abonne à scanResults AVANT de démarrer le scan.
    // Avant, startScan() était attendu en premier : si l'ESP32 répondait très
    // vite, le résultat pouvait arriver avant que le listener soit posé et
    // être perdu (scanResults est un flux "live", pas rejoué).
    final completer = Completer<BluetoothDevice>();
    late final StreamSubscription sub;
    sub = FlutterBluePlus.scanResults.listen((results) {
      for (final r in results) {
        debugPrint('[BLE] Vu: "${r.device.platformName}" (${r.device.remoteId})');
        if (r.device.platformName == deviceName && !completer.isCompleted) {
          completer.complete(r.device);
        }
      }
    });

    debugPrint('[BLE] Démarrage du scan (8s)...');
    await FlutterBluePlus.startScan(timeout: const Duration(seconds: 8));

    late final BluetoothDevice device;
    try {
      device = await completer.future.timeout(const Duration(seconds: 9));
    } on TimeoutException {
      debugPrint('[BLE] Timeout : compteur "$deviceName" non trouvé');
      throw Exception(
          'Compteur "$deviceName" introuvable (vérifie qu\'il est allumé et à portée)');
    } finally {
      await sub.cancel();
      await FlutterBluePlus.stopScan();
    }

    debugPrint('[BLE] Trouvé, connexion...');
    await _connect(device);
    debugPrint('[BLE] Connecté et services découverts');
  }

  Future<void> _verifierBluetoothActif() async {
    if (await FlutterBluePlus.isSupported == false) {
      throw Exception('Bluetooth non supporté sur cet appareil');
    }
    final etat = await FlutterBluePlus.adapterState.first;
    if (etat != BluetoothAdapterState.on) {
      throw Exception('Le Bluetooth est désactivé, active-le et réessaie');
    }
  }

  /// NOUVEAU : cette logique de permissions BLE a été déplacée côté UI
  /// (voir lib/services/permissions.dart, appelée depuis main.dart) —
  /// permission_handler ne peut plus être utilisé ici puisque cette classe
  /// tourne désormais dans l'isolate du service d'arrière-plan.

  Future<void> _connect(BluetoothDevice device) async {
    // FIX : si on se reconnecte après un disconnect(), on évite d'empiler
    // plusieurs abonnements sur connectionState / lastValueStream.
    await _connStateSub?.cancel();
    await _dataValueSub?.cancel();

    _device = device;

    _connStateSub = device.connectionState.listen((state) {
      final connected = state == BluetoothConnectionState.connected;
      _connectionController.add(connected);
      if (!connected) {
        _dataChar = null;
        _creditChar = null;
      }
    });

    // FIX : autoConnect: true est fait pour une reconnexion en tâche de fond
    // vers un appareil déjà connu, PAS pour une connexion immédiate après
    // scan — sur Android, connect() peut alors retourner avant que la
    // connexion GATT réelle soit établie, et discoverServices() ci-dessous
    // échoue ou plante de façon imprévisible. On force autoConnect: false
    // avec un timeout explicite.
    try {
      await device.connect(autoConnect: false, timeout: const Duration(seconds: 12));
    } catch (e) {
      throw Exception('Connexion au compteur impossible : $e');
    }

    // FIX : négociation MTU manquante. Le payload JSON envoyé par l'ESP32
    // (ex: {"kwh_restant":12.4,"consommation":145}) dépasse les 20 octets
    // utiles du MTU BLE par défaut (23 octets). Sans requestMtu, les
    // notifications peuvent être tronquées silencieusement côté Android et
    // provoquer des erreurs de parsing JSON intermittentes.
    try {
      await device.requestMtu(512);
    } catch (e) {
      debugPrint('[BLE] requestMtu a échoué (non bloquant) : $e');
    }

    final services = await device.discoverServices();

    if (kDebugMode) {
      for (final s in services) {
        debugPrint('[BLE] Service trouvé: ${s.uuid.str}');
      }
    }

    final service = services.firstWhere(
      (s) => s.uuid == BleUuids.serviceUuid,
      orElse: () => throw Exception(
          'Service BLE introuvable sur le compteur (${services.length} service(s) vu(s))'),
    );

    // FIX : pas de `orElse` sur les caractéristiques -> en cas d'absence,
    // firstWhere levait un `Bad state: No element` illisible. On lève une
    // exception explicite à la place.
    _dataChar = service.characteristics.firstWhere(
      (c) => c.uuid == BleUuids.dataCharUuid,
      orElse: () => throw Exception('Caractéristique DATA introuvable'),
    );
    _creditChar = service.characteristics.firstWhere(
      (c) => c.uuid == BleUuids.creditCharUuid,
      orElse: () => throw Exception('Caractéristique CREDIT introuvable'),
    );

    // Lecture immédiate de la valeur courante, pour ne pas attendre la
    // première notification (jusqu'à 2 minutes côté firmware).
    try {
      final initial = await _dataChar!.read();
      _onData(initial);
    } catch (_) {
      // Pas grave, la première notification suffira.
    }

    await _dataChar!.setNotifyValue(true);
    _dataValueSub = _dataChar!.lastValueStream.listen(_onData);
  }

  /// Le compteur envoie un payload JSON UTF-8, ex:
  /// {"kwh_restant": 12.4, "consommation": 145, "tension": 230.1,
  ///  "intensite": 0.63, "energie_totale": 4.2, "cosphi": 0.98, "frequence": 50.0}
  /// Les champs mesures (tension/intensite/energie_totale/cosphi/frequence)
  /// sont optionnels côté parsing : un ancien firmware qui ne les envoie pas
  /// encore ne doit pas faire échouer tout le parsing.
  void _onData(List<int> bytes) {
    if (bytes.isEmpty) return;
    try {
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      final reading = Reading(
        kwhRestant: (json['kwh_restant'] as num).toDouble(),
        consommationInstantanee: (json['consommation'] as num).toDouble(),
        tension: (json['tension'] as num?)?.toDouble(),
        intensite: (json['intensite'] as num?)?.toDouble(),
        energieTotale: (json['energie_totale'] as num?)?.toDouble(),
        cosphi: (json['cosphi'] as num?)?.toDouble(),
        frequence: (json['frequence'] as num?)?.toDouble(),
        timestamp: DateTime.now(),
      );
      _readingsController.add(reading);
    } catch (_) {
      // Payload malformé : ignoré, la prochaine notification (1 min après) suffit.
    }
  }

  /// Envoie le kWh converti au compteur après réception d'un SMS de recharge.
  Future<void> sendCredit(double kwh) async {
    if (_creditChar == null) {
      throw Exception('Compteur non connecté');
    }
    final payload = utf8.encode(jsonEncode({'kwh_ajoute': kwh}));
    await _creditChar!.write(payload, withoutResponse: false);
  }

  /// NOUVEAU : remet le compteur à zéro (bouton "Réinitialiser le compteur").
  /// Nécessite le firmware mis à jour qui gère {"reset": true} sur CREDIT.
  Future<void> resetCompteur() async {
    if (_creditChar == null) {
      throw Exception('Compteur non connecté');
    }
    final payload = utf8.encode(jsonEncode({'reset': true}));
    await _creditChar!.write(payload, withoutResponse: false);
  }

  Future<void> disconnect() async {
    await _connStateSub?.cancel();
    await _dataValueSub?.cancel();
    await _device?.disconnect();
    _device = null;
    _dataChar = null;
    _creditChar = null;
    _connectionController.add(false);
  }

  void dispose() {
    _reconnexionTimer?.cancel();
    _connStateSub?.cancel();
    _dataValueSub?.cancel();
    _readingsController.close();
    _connectionController.close();
  }
}
