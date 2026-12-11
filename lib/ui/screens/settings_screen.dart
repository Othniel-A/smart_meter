import 'package:flutter/material.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/theme/app_theme.dart';
import '../../services/app_settings.dart';
import '../../services/native_service_bridge.dart';
import '../../services/providers.dart';

/// NOUVEAU : le BLE (et le pipeline SMS de test) tournent dans l'isolate du
/// service d'arrière-plan, pas dans l'UI (voir background_service.dart).
/// Ce helper envoie une requête au service et attend UNE réponse
/// correspondante, avec un délai limite pour ne pas bloquer l'UI en cas de
/// souci (service pas encore démarré, etc.).
Future<Map<String, dynamic>?> _demanderAuService(
  String requete,
  String reponse, {
  Map<String, dynamic> donnees = const {},
}) async {
  final service = FlutterBackgroundService();
  final futurReponse = service
      .on(reponse)
      .first
      .timeout(const Duration(seconds: 15), onTimeout: () => null);
  service.invoke(requete, donnees);
  final event = await futurReponse;
  return event == null ? null : Map<String, dynamic>.from(event);
}

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _serviceActif = false;

  late final TextEditingController _numeroSmsController;
  late final TextEditingController _tauxController;
  late final TextEditingController _numeroAlerteController;
  bool _controllersInitialises = false;

  @override
  void initState() {
    super.initState();
    // NOUVEAU : le service démarre déjà tout seul au lancement de l'app
    // (autoStart, voir main.dart), donc le switch doit refléter son état
    // réel au lieu de rester bloqué sur "false" par défaut.
    FlutterBackgroundService().isRunning().then((actif) {
      if (mounted) setState(() => _serviceActif = actif);
    });
  }

  @override
  void dispose() {
    _numeroSmsController.dispose();
    _tauxController.dispose();
    _numeroAlerteController.dispose();
    super.dispose();
  }

  /// Les TextEditingController ont besoin d'une valeur initiale synchrone,
  /// mais les réglages persistés arrivent de façon asynchrone (lecture
  /// SharedPreferences). On les initialise donc dès que le provider a fini
  /// de charger, une seule fois.
  void _initControllersSiBesoin(AppSettings settings) {
    if (_controllersInitialises) return;
    _controllersInitialises = true;
    _numeroSmsController =
        TextEditingController(text: settings.numeroExpediteurAutorise);
    _tauxController =
        TextEditingController(text: settings.tauxConversion.toStringAsFixed(0));
    _numeroAlerteController = TextEditingController(text: settings.numeroAlerte);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final settingsCtrl = ref.read(appSettingsProvider.notifier);

    // FIX : tant que les réglages persistés n'ont pas fini de charger, on
    // n'initialise pas les TextEditingController — sinon ils se figeaient
    // avec les valeurs par défaut (vides) et ne se mettaient jamais à jour
    // ensuite, donnant l'impression que les numéros n'étaient pas sauvegardés.
    if (!settings.charge) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    _initControllersSiBesoin(settings);

    return Scaffold(
      appBar: AppBar(title: const Text('Paramètres')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SectionTitle('Service arrière-plan'),
          Card(
            child: SwitchListTile(
              title: const Text('Service actif',
                  style: TextStyle(color: AppColors.textPrimary)),
              subtitle: const Text(
                'Maintient la connexion BLE et l\'écoute SMS même app fermée',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              value: _serviceActif,
              activeColor: AppColors.primary,
              onChanged: (val) async {
                setState(() => _serviceActif = val);
                final service = FlutterBackgroundService();
                if (val) {
                  // Requis sur Android 13+ pour que la notification du
                  // service foreground soit visible.
                  await Permission.notification.request();
                  await service.startService();
                } else {
                  service.invoke('stopService');
                }
              },
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.battery_alert,
                  color: AppColors.warning),
              title: const Text('Réglages batterie (MIUI)',
                  style: TextStyle(color: AppColors.textPrimary)),
              subtitle: const Text(
                'Autoriser le démarrage auto pour éviter que le système ne ferme le service',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              onTap: NativeServiceBridge.openBatterySettings,
            ),
          ),
          const SizedBox(height: 24),
          _SectionTitle('Compteur BLE'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.bluetooth_searching,
                  color: AppColors.primary),
              title: const Text('Appairer un compteur',
                  style: TextStyle(color: AppColors.textPrimary)),
              subtitle: const Text('Rechercher les appareils à proximité',
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 12)),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                messenger.showSnackBar(
                  const SnackBar(content: Text('Recherche du compteur...')),
                );
                final resultat = await _demanderAuService(
                    'connect_request', 'action_result');
                final succes = resultat?['succes'] as bool? ?? false;
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(succes
                        ? 'Compteur connecté'
                        : 'Échec : ${resultat?['erreur'] ?? 'délai dépassé, le service est-il actif ?'}'),
                  ),
                );
              },
            ),
          ),
          // NOUVEAU : Déconnecter et Réinitialiser, visibles seulement
          // quand un compteur est effectivement connecté.
          Consumer(
            builder: (context, ref, _) {
              final connecte =
                  ref.watch(bleConnectedProvider).asData?.value ?? false;
              if (!connecte) return const SizedBox.shrink();

              return Column(
                children: [
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.bluetooth_disabled,
                          color: AppColors.textSecondary),
                      title: const Text('Déconnecter le compteur',
                          style: TextStyle(color: AppColors.textPrimary)),
                      onTap: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await _demanderAuService(
                            'disconnect_request', 'action_result');
                        messenger.showSnackBar(
                          const SnackBar(content: Text('Compteur déconnecté')),
                        );
                      },
                    ),
                  ),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.restart_alt,
                          color: AppColors.danger),
                      title: const Text('Réinitialiser le compteur',
                          style: TextStyle(color: AppColors.textPrimary)),
                      subtitle: const Text(
                        'Remet le kWh restant à 0 sur le compteur',
                        style: TextStyle(
                            color: AppColors.textSecondary, fontSize: 12),
                      ),
                      onTap: () => _confirmerReset(context),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          _SectionTitle('SMS & conversion'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    controller: _numeroSmsController,
                    style: const TextStyle(color: AppColors.textPrimary),
                    decoration: const InputDecoration(
                      labelText: 'Numéro expéditeur autorisé (Celtiis)',
                      labelStyle: TextStyle(color: AppColors.textSecondary),
                    ),
                    onChanged: settingsCtrl.setNumeroExpediteurAutorise,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _tauxController,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: AppColors.textPrimary),
                    decoration: const InputDecoration(
                      labelText: 'Taux de conversion (FCFA par kWh)',
                      labelStyle: TextStyle(color: AppColors.textSecondary),
                    ),
                    onChanged: (val) {
                      final taux = double.tryParse(val.trim());
                      if (taux != null && taux > 0) {
                        settingsCtrl.setTauxConversion(taux);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          _SectionTitle('Alerte crédit épuisé'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _numeroAlerteController,
                    keyboardType: TextInputType.phone,
                    style: const TextStyle(color: AppColors.textPrimary),
                    decoration: const InputDecoration(
                      labelText: 'Numéro à alerter quand le crédit atteint 0',
                      labelStyle: TextStyle(color: AppColors.textSecondary),
                    ),
                    onChanged: settingsCtrl.setNumeroAlerte,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          _SectionTitle('Outils de test'),
          Card(
            child: ListTile(
              leading: const Icon(Icons.science_outlined,
                  color: AppColors.primary),
              title: const Text('Simuler un SMS de recharge',
                  style: TextStyle(color: AppColors.textPrimary)),
              subtitle: const Text(
                'Fait passer un message test par le vrai pipeline (parsing, conversion, envoi BLE, journalisation)',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              onTap: () => _ouvrirDialogueTestSms(context, settings),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.sms_outlined, color: AppColors.primary),
              title: const Text('Tester l\'envoi SMS',
                  style: TextStyle(color: AppColors.textPrimary)),
              subtitle: const Text(
                'Envoie un vrai SMS de test (permission SEND_SMS + numéro), '
                'sans attendre que le crédit tombe à 0',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
              onTap: () => _ouvrirDialogueTestEnvoiSms(context, settings),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmerReset(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirme = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Réinitialiser le compteur ?'),
        content: const Text(
          'Le kWh restant sur le compteur sera remis à 0. Cette action est irréversible.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Réinitialiser'),
          ),
        ],
      ),
    );

    if (confirme != true) return;

    try {
      final resultat =
          await _demanderAuService('reset_request', 'action_result');
      final succes = resultat?['succes'] as bool? ?? false;
      if (!succes) {
        throw Exception(resultat?['erreur'] ?? 'délai dépassé');
      }
      messenger.showSnackBar(
        const SnackBar(content: Text('Compteur réinitialisé')),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Échec de la réinitialisation : $e')),
      );
    }
  }

  Future<void> _ouvrirDialogueTestEnvoiSms(
      BuildContext context, AppSettings settings) async {
    final numeroController = TextEditingController(
      text: settings.numeroAlerte,
    );
    final messageController = TextEditingController(
      text: 'Test E-Compteur : ceci est un SMS de test.',
    );

    final messenger = ScaffoldMessenger.of(context);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tester l\'envoi SMS'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: numeroController,
                decoration: const InputDecoration(labelText: 'Numéro destinataire'),
                keyboardType: TextInputType.phone,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: messageController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Message',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Envoie un VRAI SMS via le réseau (pas une simulation) — '
                'vérifiez les logs (console flutter run) pour voir si '
                'l\'envoi a réussi ou pourquoi il a échoué.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final numero = numeroController.text.trim();
              if (numero.isEmpty) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('Numéro requis')),
                );
                return;
              }
              final resultat = await _demanderAuService(
                'test_envoi_sms_request',
                'test_envoi_sms_result',
                donnees: {
                  'numero': numero,
                  'message': messageController.text,
                },
              );
              final description = resultat?['description'] as String? ??
                  'Délai dépassé — le service est-il actif ?';
              final succes = resultat?['succes'] as bool? ?? false;
              messenger.showSnackBar(
                SnackBar(
                  content: Text(description),
                  backgroundColor: succes ? null : AppColors.danger,
                  duration: const Duration(seconds: 5),
                ),
              );
            },
            child: const Text('Envoyer'),
          ),
        ],
      ),
    );
  }

  Future<void> _ouvrirDialogueTestSms(
      BuildContext context, AppSettings settings) async {
    // Modèle pré-rempli au format Celtiis exact, avec le numéro expéditeur
    // configuré pour que le test passe le filtre par défaut.
    final corpsController = TextEditingController(
      text: 'Vous avez recu 2000 FCFA de Jean Dupont.\n'
          'Ref: TX123456789.10.\n'
          'Nouveau solde: 15300 FCFA.\n'
          'Frais: 0 FCFA.\n'
          'Merci d\'utiliser Celtiis !',
    );
    final expediteurController = TextEditingController(
      text: settings.numeroExpediteurAutorise.isNotEmpty
          ? settings.numeroExpediteurAutorise
          : 'TEST',
    );

    final messenger = ScaffoldMessenger.of(context);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Simuler un SMS'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: expediteurController,
                decoration: const InputDecoration(labelText: 'Expéditeur'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: corpsController,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Corps du message',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Modifie le montant ou le numéro pour tester différents cas '
                '(bon format, expéditeur refusé, format inattendu...).',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final resultat = await _demanderAuService(
                'test_sms_request',
                'test_sms_result',
                donnees: {
                  'corps': corpsController.text,
                  'expediteur': expediteurController.text.trim(),
                },
              );
              final description = resultat?['description'] as String? ??
                  'Délai dépassé — le service est-il actif ?';
              final succes = resultat?['succes'] as bool? ?? false;
              messenger.showSnackBar(
                SnackBar(
                  content: Text(description),
                  backgroundColor: succes ? null : AppColors.danger,
                  duration: const Duration(seconds: 5),
                ),
              );
            },
            child: const Text('Envoyer le test'),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4),
      child: Text(
        title,
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
