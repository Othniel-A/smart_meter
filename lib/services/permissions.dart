import 'package:permission_handler/permission_handler.dart';

/// NOUVEAU : toutes les permissions nécessaires au BLE et au SMS,
/// centralisées ici et demandées UNE FOIS côté UI (voir main.dart), AVANT
/// de démarrer le service d'arrière-plan.
///
/// C'est indispensable : permission_handler lève une exception
/// ("This class should only be used in the main isolate") s'il est appelé
/// depuis l'isolate du service — donc ni BleService ni SmsCreditService ne
/// peuvent plus demander leurs propres permissions une fois qu'ils y
/// tournent. Elles doivent déjà être accordées avant que le service ne
/// démarre.
Future<void> demanderPermissionsInitiales() async {
  await [
    // BLE
    Permission.bluetoothScan,
    Permission.bluetoothConnect,
    Permission.bluetoothAdvertise,
    Permission.locationWhenInUse, // repli pour Android < 12
    // SMS (couvre READ_SMS/RECEIVE_SMS/SEND_SMS sur Android)
    Permission.sms,
    // Notification du service foreground (obligatoire à partir d'Android 13)
    Permission.notification,
  ].request();
}
