import 'package:flutter/services.dart';

/// Envoi de SMS via SmsManager, en utilisant le contexte applicatif — pas
/// l'Activity. Fonctionne donc aussi bien depuis l'UI que depuis l'isolate
/// de flutter_background_service (app fermée), contrairement à
/// telephony/telephony_sms qui échouent dans ce second cas.
class NativeSmsSender {
  static const _channel = MethodChannel('native_sms_sender');

  /// Envoie [message] au numéro [numero]. Lève une [PlatformException] en
  /// cas d'échec (permission refusée, argument invalide, erreur SmsManager).
  static Future<void> sendSms({
    required String numero,
    required String message,
  }) async {
    await _channel.invokeMethod('sendSms', {
      'numero': numero,
      'message': message,
    });
  }

  /// Vérifie si la permission SEND_SMS est actuellement accordée, sans la
  /// demander (aucune demande de permission ne doit se faire depuis
  /// l'isolate d'arrière-plan — voir permissions.dart, appelé côté UI).
  static Future<bool> hasPermission() async {
    final ok = await _channel.invokeMethod<bool>('hasPermission');
    return ok ?? false;
  }
}
