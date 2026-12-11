import 'dart:async';

import 'package:android_sms_reader/android_sms_reader.dart';
import 'package:flutter/foundation.dart';
import 'package:native_sms_sender/native_sms_sender.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/db/database_helper.dart';
import '../data/models/credit.dart';
import '../data/models/reading.dart';
import 'ble_service.dart';
import 'credit_max_service.dart';

/// Résultat détaillé du traitement d'un SMS, utilisé par l'écran de test
/// pour afficher précisément ce qui s'est passé (et pourquoi, en cas d'échec).
enum SmsTraitementIssue {
  succes,
  expediteurNonAutorise,
  montantIntrouvable,
  tauxInvalide,
  echecEnvoiBle,
}

class SmsTraitementResultat {
  final SmsTraitementIssue issue;
  final double? montant;
  final double? kwh;

  const SmsTraitementResultat(this.issue, {this.montant, this.kwh});

  bool get succes => issue == SmsTraitementIssue.succes;

  String get description {
    switch (issue) {
      case SmsTraitementIssue.succes:
        return '${montant!.toStringAsFixed(0)} FCFA → ${kwh!.toStringAsFixed(2)} kWh envoyés au compteur';
      case SmsTraitementIssue.expediteurNonAutorise:
        return 'Expéditeur non autorisé — SMS ignoré';
      case SmsTraitementIssue.montantIntrouvable:
        return 'Aucun montant trouvé dans le texte (format inattendu)';
      case SmsTraitementIssue.tauxInvalide:
        return 'Taux de conversion invalide dans les réglages';
      case SmsTraitementIssue.echecEnvoiBle:
        return '${montant!.toStringAsFixed(0)} FCFA → ${kwh!.toStringAsFixed(2)} kWh calculés, mais échec de l\'envoi BLE (crédit tout de même journalisé)';
    }
  }
}

/// Écoute les SMS Celtiis entrants ("Vous avez recu [Montant] FCFA de ..."),
/// les convertit en kWh et les transmet au compteur en BLE. Gère aussi
/// l'envoi d'un SMS d'alerte quand le crédit est épuisé.
///
/// Lit les réglages (numéro expéditeur autorisé, taux, numéro d'alerte)
/// directement depuis SharedPreferences à chaque événement plutôt qu'une
/// seule fois au démarrage, pour toujours utiliser la valeur la plus
/// récente même si l'utilisateur les change en cours de route.
class SmsCreditService {
  SmsCreditService._();
  static final SmsCreditService instance = SmsCreditService._();

  StreamSubscription<AndroidSMSMessage>? _smsSub;
  StreamSubscription<Reading>? _readingSub;
  bool _dejaAlerte = false;
  bool _running = false;
  // NOUVEAU : dernier kwh_restant connu (mis à jour à chaque relevé BLE),
  // utilisé pour calculer le nouveau max de la jauge quand une recharge
  // arrive alors qu'il restait déjà du crédit en cours.
  double _dernierKwhRestant = 0;

  bool get isRunning => _running;

  /// Regex qui cible précisément le montant REÇU, pas le "Nouveau solde"
  /// qui apparaît plus loin dans le même SMS.
  /// Ex: "Vous avez recu 2000 FCFA de Jean Dupont." -> "2000"
  static final _regexMontantRecu = RegExp(
    r'(?:re[cç]u)\s+([\d][\d\s,]*)\s*FCFA',
    caseSensitive: false,
  );

  /// NOUVEAU : la demande de permission SMS a été centralisée côté UI
  /// (voir lib/services/permissions.dart, appelée depuis main.dart) —
  /// permission_handler ne peut plus être appelé ici puisque start()
  /// tourne dans l'isolate du service d'arrière-plan.

  Future<void> start() async {
    if (_running) return;

    // FIX : demanderPermissions() (permission_handler) ne doit plus être
    // appelé ici — cette méthode tourne dans l'isolate du service
    // d'arrière-plan, où permission_handler lève "should only be used in
    // the main isolate". La permission SMS doit déjà avoir été accordée
    // côté UI avant que ce service ne démarre (voir main.dart).
    _running = true;

    _smsSub = AndroidSMSReader.observeIncomingMessages().listen(
      traiterSms,
      onError: (e) => debugPrint('[SMS] Erreur du flux SMS : $e'),
    );

    // Surveille le crédit restant remonté par le compteur pour l'alerte.
    _readingSub = BleService.instance.readingsStream.listen(_onReading);

    debugPrint('[SMS] Service SMS démarré');
  }

  Future<void> stop() async {
    await _smsSub?.cancel();
    await _readingSub?.cancel();
    _smsSub = null;
    _readingSub = null;
    _running = false;
    debugPrint('[SMS] Service SMS arrêté');
  }

  /// NOUVEAU : permet de tester tout le pipeline (filtrage, parsing,
  /// conversion, envoi BLE, journalisation) sans attendre un vrai SMS
  /// Celtiis — pratique en dev ou pour vérifier le format exact d'un
  /// message avant de le recevoir "pour de vrai".
  /// N'exige pas que le service tourne (`start()`), fonctionne aussi à l'arrêt.
  Future<SmsTraitementResultat> simulerSms({
    required String corps,
    String expediteur = 'TEST',
  }) async {
    debugPrint('[SMS] Simulation d\'un SMS reçu');
    return traiterSms(
      AndroidSMSMessage(
        id: 'test-${DateTime.now().millisecondsSinceEpoch}',
        address: expediteur,
        body: corps,
        date: DateTime.now().millisecondsSinceEpoch,
        type: 'inbox',
      ),
    );
  }

  Future<SmsTraitementResultat> traiterSms(AndroidSMSMessage sms) async {
    debugPrint('[SMS] Reçu de "${sms.address}": ${sms.body}');

    final prefs = await SharedPreferences.getInstance();
    final numeroAutorise = prefs.getString('numero_expediteur_autorise') ?? '';
    final taux = prefs.getDouble('taux_conversion') ?? 250;

    if (numeroAutorise.trim().isNotEmpty &&
        !_memeNumero(sms.address, numeroAutorise)) {
      debugPrint('[SMS] Ignoré : expéditeur "${sms.address}" non autorisé');
      return const SmsTraitementResultat(
          SmsTraitementIssue.expediteurNonAutorise);
    }

    final montant = _extraireMontant(sms.body);
    if (montant == null) {
      debugPrint('[SMS] Impossible d\'extraire un montant du message');
      return const SmsTraitementResultat(
          SmsTraitementIssue.montantIntrouvable);
    }

    if (taux <= 0) {
      debugPrint('[SMS] Taux de conversion invalide ($taux), crédit ignoré');
      return const SmsTraitementResultat(SmsTraitementIssue.tauxInvalide);
    }

    final kwh = montant / taux;
    debugPrint('[SMS] $montant FCFA -> ${kwh.toStringAsFixed(2)} kWh');

    // NOUVEAU : le max de référence de la jauge doit tenir compte du crédit
    // déjà en cours au moment de la recharge (pas juste du kwh ajouté).
    await CreditMaxService.instance.enregistrerRecharge(
      kwhRestantAvant: _dernierKwhRestant,
      kwhAjoute: kwh,
    );

    CreditStatus status;
    SmsTraitementIssue issue;
    try {
      await BleService.instance.sendCredit(kwh);
      status = CreditStatus.envoyeAuCompteur;
      issue = SmsTraitementIssue.succes;
      debugPrint('[SMS] Crédit transmis au compteur avec succès');
    } catch (e) {
      status = CreditStatus.echec;
      issue = SmsTraitementIssue.echecEnvoiBle;
      debugPrint('[SMS] Échec de l\'envoi BLE du crédit : $e');
    }

    await DatabaseHelper.instance.insertCredit(
      Credit(
        montant: montant,
        kwhConverti: kwh,
        timestamp: DateTime.now(),
        status: status,
      ),
    );

    return SmsTraitementResultat(issue, montant: montant, kwh: kwh);
  }

  double? _extraireMontant(String body) {
    final match = _regexMontantRecu.firstMatch(body);
    if (match == null) return null;
    final brut = match.group(1)!.replaceAll(RegExp(r'[\s,]'), '');
    return double.tryParse(brut);
  }

  /// Compare deux numéros en ignorant espaces/tirets/indicatif pays :
  /// "+229 XX XX XX XX" doit correspondre à "XXXXXXXX" reçu dans le SMS.
  bool _memeNumero(String a, String b) {
    String normalise(String s) => s.replaceAll(RegExp(r'\D'), '');
    final na = normalise(a);
    final nb = normalise(b);
    if (na.isEmpty || nb.isEmpty) return false;
    return na.endsWith(nb) || nb.endsWith(na);
  }

  Future<void> _onReading(Reading r) async {
    _dernierKwhRestant = r.kwhRestant;
    final prefs = await SharedPreferences.getInstance();
    final numeroAlerte = prefs.getString('numero_alerte') ?? '';

    if (r.kwhRestant <= 0) {
      debugPrint(
          '[SMS] Crédit à 0 détecté (dejaAlerte=$_dejaAlerte, numeroAlerte="$numeroAlerte")');
      if (_dejaAlerte) {
        debugPrint('[SMS] Alerte déjà envoyée pour cet épuisement, on ignore');
        return;
      }
      if (numeroAlerte.trim().isEmpty) {
        debugPrint(
            '[SMS] Aucun numéro à alerter configuré (Réglages) -> envoi annulé');
        return;
      }

      // On marque tout de suite pour éviter d'envoyer plusieurs SMS si
      // plusieurs relevés à 0 arrivent avant la fin de cet appel.
      _dejaAlerte = true;
      debugPrint('[SMS] Tentative d\'envoi de l\'alerte à $numeroAlerte...');
      try {
        // NOUVEAU : android_sms_reader ne fait QUE lire les SMS ; l'envoi
        // passe par notre plugin maison "native_sms_sender" (contexte
        // applicatif, pas d'Activity) — telephony ET telephony_sms
        // échouent tous les deux depuis cet isolate d'arrière-plan.
        await NativeSmsSender.sendSms(
          numero: numeroAlerte,
          message: 'E-Compteur : votre crédit est épuisé (0 kWh restant). '
              'Rechargez pour rétablir l\'alimentation.',
        );
        debugPrint('[SMS] ✅ Alerte crédit épuisé envoyée à $numeroAlerte');
      } catch (e, st) {
        debugPrint('[SMS] ❌ Échec de l\'envoi de l\'alerte crédit épuisé : $e');
        debugPrint('[SMS] Stack : $st');
        // On retentera au prochain relevé à 0 puisqu'on n'est pas resté
        // marqué "déjà alerté" suite à cet échec.
        _dejaAlerte = false;
      }
    } else {
      // Le solde est remonté au-dessus de 0 (nouvelle recharge) : on
      // réarme l'alerte pour la prochaine fois que le crédit s'épuisera.
      _dejaAlerte = false;
    }
  }

  /// NOUVEAU : envoi de test manuel (bouton "Tester l'envoi SMS" dans
  /// Réglages), indépendant du déclenchement automatique par le kWh à 0 —
  /// permet de vérifier que l'envoi fonctionne (permission accordée, numéro
  /// valide...) sans attendre que le crédit s'épuise réellement.
  Future<({bool succes, String description})> envoyerSmsTest({
    required String numero,
    required String message,
  }) async {
    debugPrint('[SMS] Test manuel -> envoi à $numero : "$message"');
    try {
      await NativeSmsSender.sendSms(numero: numero, message: message);
      debugPrint('[SMS] ✅ Test manuel : SMS envoyé à $numero');
      return (succes: true, description: 'SMS envoyé à $numero');
    } catch (e, st) {
      debugPrint('[SMS] ❌ Test manuel : échec de l\'envoi à $numero : $e');
      debugPrint('[SMS] Stack : $st');
      return (succes: false, description: 'Échec de l\'envoi : $e');
    }
  }
}
