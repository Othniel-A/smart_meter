import 'dart:async';
import 'dart:ui';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../data/db/database_helper.dart';
import 'ble_service.dart';
import 'credit_max_service.dart';
import 'sms_credit_service.dart';

const _notifChannelId = 'e_compteur_service';

/// À appeler une fois au démarrage de l'app (voir main.dart), APRÈS que les
/// permissions ont été demandées côté UI (voir demanderPermissionsInitiales
/// dans main.dart) — l'isolate du service ne peut PAS demander de
/// permissions lui-même (permission_handler l'interdit, voir plus bas).
/// Configure le service et le démarre automatiquement (autoStart +
/// autoStartOnBoot) : plus besoin d'un bouton pour que le BLE/SMS tournent.
Future<void> initialiserServiceArrierePlan() async {
  final service = FlutterBackgroundService();

  // FIX : sans ça, startForeground() plante avec "Bad notification for
  // startForeground" / "invalid channel for service notification:
  // channel=null" — sur Android 8+, le canal DOIT exister avant le tout
  // premier appel à startForeground(), et le configure() du plugin ne le
  // crée pas assez tôt de façon fiable.
  const channel = AndroidNotificationChannel(
    _notifChannelId,
    'E-Compteur',
    description: 'Connexion au compteur et écoute des recharges',
    importance: Importance.low,
  );
  await FlutterLocalNotificationsPlugin()
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);

  await service.configure(
    androidConfiguration: AndroidConfiguration(
      onStart: demarrerArrierePlan,
      autoStart: true,
      isForegroundMode: true,
      autoStartOnBoot: true, // relance après un redémarrage du téléphone
      notificationChannelId: _notifChannelId,
      initialNotificationTitle: 'E-Compteur actif',
      initialNotificationContent:
          'Connexion au compteur et écoute des recharges en cours',
      foregroundServiceNotificationId: 2001,
    ),
    iosConfiguration: IosConfiguration(
      autoStart: true,
      onForeground: demarrerArrierePlan,
      onBackground: (service) async => true,
    ),
  );
}

/// Point d'entrée de l'isolate d'arrière-plan.
///
/// IMPORTANT : cet isolate ne partage AUCUN état Dart avec l'UI (pas de
/// Riverpod, pas de widgets, pas le même `BleService.instance` que l'UI).
/// C'est ICI, et seulement ici, que BleService/SmsCreditService doivent
/// tourner pour survivre à la fermeture de l'app. Tout ce que l'UI doit
/// voir en direct (relevé courant, état connexion, max de jauge, mises à
/// jour historique/crédits) est relayé via `service.invoke(...)`, lu côté
/// UI avec `FlutterBackgroundService().on(...)` (voir compteur_repository.dart
/// et providers.dart).
///
/// NE JAMAIS appeler permission_handler ici (Permission.xxx.request() OU
/// .status) : ce plugin est réservé à l'isolate principal (UI) et lève une
/// exception sinon ("This class should only be used in the main isolate").
/// Toutes les permissions nécessaires doivent déjà avoir été accordées côté
/// UI avant que ce service ne démarre (voir main.dart).
@pragma('vm:entry-point')
void demarrerArrierePlan(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();

  if (service is AndroidServiceInstance) {
    service.setAsForegroundService();
  }

  final ble = BleService.instance;
  final db = DatabaseHelper.instance;

  // NOUVEAU : mémorise le dernier état connu, pour pouvoir répondre
  // immédiatement quand l'UI redémarre (voir 'get_status' plus bas). Avant,
  // l'UI qui rouvrait n'écoutait que les CHANGEMENTS futurs d'état — si la
  // connexion BLE était déjà établie (ou déjà perdue) depuis un moment, rien
  // ne se passait et l'écran restait bloqué sur "Compteur non connecté".
  bool connecteActuellement = false;
  Map<String, dynamic>? dernierReadingConnu;

  // Relaie chaque relevé vers l'UI ET le persiste (c'est ICI que
  // l'insertion doit avoir lieu maintenant, plus côté UI, puisque c'est cet
  // isolate qui reçoit réellement les notifications BLE).
  ble.readingsStream.listen((reading) {
    dernierReadingConnu = reading.toMap();
    service.invoke('reading', dernierReadingConnu);
    if (reading.kwhRestant > 0) {
      db.insertReading(reading);
    }
  });

  ble.connectionStream.listen((connected) {
    connecteActuellement = connected;
    service.invoke('connexion', {'connected': connected});
    if (service is AndroidServiceInstance) {
      service.setForegroundNotificationInfo(
        title: 'E-Compteur',
        content: connected
            ? 'Connecté au compteur'
            : 'Compteur déconnecté, reconnexion en cours...',
      );
    }
  });

  // Relaie les changements de max de jauge (déclenchés par une recharge SMS
  // traitée ici même, voir SmsCreditService plus bas) vers l'UI.
  CreditMaxService.instance.kwhMaxStream.listen((max) {
    service.invoke('kwh_max', {'value': max});
  });

  // Relaie les changements d'historique/crédits (insert fait ici) vers l'UI,
  // qui ne peut plus les recevoir via son propre DatabaseHelper.onXChanged
  // (isolate différent).
  db.onReadingsChanged.listen((_) => service.invoke('db_changed', {'type': 'reading'}));
  db.onCreditsChanged.listen((_) => service.invoke('db_changed', {'type': 'credit'}));

  // Connexion + reconnexion BLE automatique en boucle.
  unawaited(ble.demarrerAutoConnexion());

  // Écoute des SMS Celtiis entrants + alerte crédit épuisé.
  await SmsCreditService.instance.start();

  // --- Actions demandées par l'UI (pairer/déconnecter/réinitialiser/tester
  // un SMS) : doivent s'exécuter ICI, sur l'instance BLE réellement
  // connectée, pas sur celle -jamais connectée- de l'isolate UI.
  service.on('connect_request').listen((event) async {
    try {
      await ble.scanAndConnect(
        deviceName: event?['deviceName'] as String? ?? 'E-COMPTEUR',
      );
      service.invoke('action_result', {'action': 'connect', 'succes': true});
    } catch (e) {
      service.invoke('action_result',
          {'action': 'connect', 'succes': false, 'erreur': e.toString()});
    }
  });

  service.on('disconnect_request').listen((event) async {
    await ble.disconnect();
    service.invoke('action_result', {'action': 'disconnect', 'succes': true});
  });

  service.on('reset_request').listen((event) async {
    try {
      await ble.resetCompteur();
      service.invoke('action_result', {'action': 'reset', 'succes': true});
    } catch (e) {
      service.invoke('action_result',
          {'action': 'reset', 'succes': false, 'erreur': e.toString()});
    }
  });

  service.on('test_sms_request').listen((event) async {
    final resultat = await SmsCreditService.instance.simulerSms(
      corps: event?['corps'] as String? ?? '',
      expediteur: event?['expediteur'] as String? ?? 'TEST',
    );
    service.invoke('test_sms_result', {
      'description': resultat.description,
      'succes': resultat.succes,
    });
  });

  // NOUVEAU : test manuel d'ENVOI de SMS (indépendant de la simulation de
  // réception ci-dessus), pour vérifier que telephony/permission SEND_SMS
  // fonctionnent réellement sans attendre que le crédit tombe à 0.
  service.on('test_envoi_sms_request').listen((event) async {
    final resultat = await SmsCreditService.instance.envoyerSmsTest(
      numero: event?['numero'] as String? ?? '',
      message: event?['message'] as String? ?? '',
    );
    service.invoke('test_envoi_sms_result', {
      'description': resultat.description,
      'succes': resultat.succes,
    });
  });

  service.on('stopService').listen((event) {
    service.stopSelf();
  });

  // NOUVEAU : synchronisation demandée par l'UI à chaque (re)démarrage
  // (voir compteur_repository.dart) — renvoie l'état déjà connu tout de
  // suite, sans attendre un futur changement.
  service.on('get_status').listen((event) {
    service.invoke('connexion', {'connected': connecteActuellement});
    if (dernierReadingConnu != null) {
      service.invoke('reading', dernierReadingConnu);
    }
  });
}
