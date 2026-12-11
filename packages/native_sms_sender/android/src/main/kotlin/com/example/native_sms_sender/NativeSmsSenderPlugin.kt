package com.example.native_sms_sender

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.telephony.SmsManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

/**
 * Envoie des SMS via SmsManager en utilisant UNIQUEMENT le contexte
 * applicatif (jamais l'Activity). C'est la raison d'être de ce plugin :
 * "telephony" et "telephony_sms" échouent tous les deux ("Permission
 * Denied" même quand la permission SEND_SMS est réellement accordée)
 * quand ils sont appelés depuis l'isolate de flutter_background_service,
 * où il n'y a aucune Activity attachée. SmsManager n'a en réalité besoin
 * que du contexte applicatif et de la permission — pas d'Activity.
 *
 * PAS de ActivityAware ici volontairement : ce plugin doit fonctionner
 * aussi bien dans l'engine principal (UI) que dans celui du service
 * d'arrière-plan (app complètement fermée).
 */
class NativeSmsSenderPlugin : FlutterPlugin, MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var appContext: Context

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "native_sms_sender")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "sendSms" -> {
                val numero = call.argument<String>("numero")
                val message = call.argument<String>("message")
                if (numero.isNullOrBlank() || message.isNullOrBlank()) {
                    result.error("ARGUMENTS_INVALIDES", "numero et message sont requis", null)
                    return
                }
                envoyerSms(numero, message, result)
            }
            "hasPermission" -> {
                result.success(aLaPermission())
            }
            else -> result.notImplemented()
        }
    }

    private fun aLaPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            appContext,
            Manifest.permission.SEND_SMS
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun envoyerSms(numero: String, message: String, result: Result) {
        if (!aLaPermission()) {
            result.error(
                "PERMISSION_REFUSEE",
                "Permission SEND_SMS non accordée (vérifier Réglages Android > Apps > Autorisations)",
                null
            )
            return
        }

        try {
            val smsManager: SmsManager =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    appContext.getSystemService(SmsManager::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    SmsManager.getDefault()
                }

            if (message.length > 160) {
                val parts = smsManager.divideMessage(message)
                smsManager.sendMultipartTextMessage(numero, null, parts, null, null)
            } else {
                smsManager.sendTextMessage(numero, null, message, null, null)
            }
            result.success(true)
        } catch (e: Exception) {
            result.error("ECHEC_ENVOI", e.message ?: "Échec de l'envoi SMS", e.toString())
        }
    }
}
