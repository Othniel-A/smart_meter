import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/theme/app_theme.dart';
import 'services/background_service.dart';
import 'services/permissions.dart';
import 'ui/widgets/root_scaffold.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('fr_FR', null);
  runApp(const ProviderScope(child: ECompteurApp()));
}

class ECompteurApp extends StatefulWidget {
  const ECompteurApp({super.key});

  @override
  State<ECompteurApp> createState() => _ECompteurAppState();
}

class _ECompteurAppState extends State<ECompteurApp> {
  @override
  void initState() {
    super.initState();
    // NOUVEAU : les permissions DOIVENT être demandées ici, côté UI, APRÈS
    // le premier frame (Activity garantie prête) et AVANT de démarrer le
    // service d'arrière-plan — permission_handler ne fonctionne plus une
    // fois qu'on est dans l'isolate du service (voir permissions.dart).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await demanderPermissionsInitiales();
      // Configure + démarre le service d'arrière-plan (BLE + SMS). Avant,
      // tout tournait dans l'isolate UI, qui meurt quand l'app est fermée
      // (swipe) — d'où la nécessité de se reconnecter en BLE à chaque
      // réouverture. Maintenant, un isolate séparé (background_service.dart)
      // s'en charge, indépendamment de l'UI.
      await initialiserServiceArrierePlan();
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'E-Compteur',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.dark,
      home: const RootScaffold(),
    );
  }
}
