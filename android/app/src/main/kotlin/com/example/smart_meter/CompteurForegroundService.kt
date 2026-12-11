package com.example.smart_meter

import android.app.*
import android.os.Build
import android.os.IBinder
import android.content.Intent

/**
 * Service de premier plan qui maintient l'app active en arrière-plan :
 * - garde la connexion BLE avec le compteur ouverte,
 * - permet à l'écoute SMS (BroadcastReceiver) de continuer à fonctionner
 *   même quand l'app est fermée (swipe recent apps).
 *
 * Structure reprise du service de test (CounterService.kt) : on garde le
 * même schéma startForeground + START_STICKY, mais ici le service ne fait
 * qu'assurer la présence du process ; la logique BLE/SMS réelle sera pilotée
 * depuis Flutter via MethodChannel et des receivers natifs séparés.
 */
class CompteurForegroundService : Service() {

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(NOTIF_ID, buildNotification())
        // START_STICKY : si le système tue le service (manque de mémoire),
        // il est relancé automatiquement dès que possible.
        return START_STICKY
    }

    override fun onDestroy() {
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun buildNotification(): Notification {
        val channelId = "e_compteur_service_channel"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "Service E-Compteur",
                // IMPORTANCE_LOW : pas de son/vibration, notification discrète
                NotificationManager.IMPORTANCE_LOW
            )
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(channel)
        }
        return Notification.Builder(this, channelId)
            .setContentTitle("E-Compteur actif")
            .setContentText("Suivi du compteur et réception des recharges en cours")
            .setSmallIcon(android.R.drawable.ic_lock_idle_charging)
            .build()
    }

    companion object {
        const val NOTIF_ID = 2001
    }
}
