import 'package:flutter/services.dart';

/// Pont vers le peu de code natif Android qui reste nécessaire.
/// startService/stopService/sendSms ont été retirés : le BLE et le SMS
/// tournent maintenant dans flutter_background_service (voir
/// background_service.dart), et l'envoi de SMS passe par le package
/// "telephony" (voir SmsCreditService), pas par un MethodChannel custom —
/// qui de toute façon n'existerait pas dans l'isolate séparé du service.
class NativeServiceBridge {
  static const _channel = MethodChannel('com.example.smart_meter/service');

  static Future<void> openBatterySettings() =>
      _channel.invokeMethod('openBatterySettings');
}

