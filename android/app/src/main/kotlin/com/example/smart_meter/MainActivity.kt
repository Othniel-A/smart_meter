package com.example.smart_meter

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val CHANNEL = "com.example.smart_meter/service"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // NOUVEAU : startService/stopService/sendSms supprimés — le BLE et
        // le SMS tournent maintenant dans flutter_background_service
        // (voir background_service.dart), et l'envoi de SMS d'alerte passe
        // par le package "telephony" (déjà un vrai plugin Flutter, donc
        // disponible aussi dans l'isolate d'arrière-plan) au lieu de ce
        // MethodChannel — qui n'existe de toute façon que dans CETTE
        // Activity, pas dans l'isolate séparé du service.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "openBatterySettings" -> {
                    try {
                        // Écran MIUI dédié à l'économie de batterie par app
                        val intent = Intent()
                        intent.component = android.content.ComponentName(
                            "com.miui.securitycenter",
                            "com.miui.permcenter.autostart.AutoStartManagementActivity"
                        )
                        startActivity(intent)
                    } catch (e: Exception) {
                        // Repli sur les réglages Android standards si MIUI indisponible
                        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                        intent.data = Uri.parse("package:$packageName")
                        startActivity(intent)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}

