package com.stackobea.android_sms_reader

import android.Manifest
import android.app.Activity
import android.content.*
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.*

class AndroidSmsReaderPlugin : FlutterPlugin, MethodChannel.MethodCallHandler,
    EventChannel.StreamHandler, ActivityAware {

    companion object {
        private const val METHOD_CHANNEL_NAME = "android_sms_reader"
        private const val EVENT_CHANNEL_NAME  = "sms_observer"
        private const val STATUS_CHANNEL_NAME = "sms_status"
    }

    private lateinit var channel       : MethodChannel
    private lateinit var eventChannel  : EventChannel
    private lateinit var statusChannel : EventChannel

    private var context     : Context?  = null
    private var activity    : Activity? = null
    private var smsReceiver : BroadcastReceiver?      = null
    private var eventSink   : EventChannel.EventSink? = null
    private var statusSink  : EventChannel.EventSink? = null
    private var smsObserver : ContentObserver?        = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext

        channel       = MethodChannel(binding.binaryMessenger, METHOD_CHANNEL_NAME)
        eventChannel  = EventChannel(binding.binaryMessenger, EVENT_CHANNEL_NAME)
        statusChannel = EventChannel(binding.binaryMessenger, STATUS_CHANNEL_NAME)

        channel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)

        statusChannel.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                statusSink = events
                registerSmsObserver()
            }
            override fun onCancel(arguments: Any?) {
                unregisterSmsObserver()
                statusSink = null
            }
        })
    }

    private fun registerSmsObserver() {
        val currentContext = context ?: return
        if (smsObserver != null) return

        smsObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean, uri: Uri?) {
                super.onChange(selfChange, uri)
                if (statusSink != null) checkStatusChanges()
            }
        }

        try {
            currentContext.contentResolver.registerContentObserver(
                Telephony.Sms.CONTENT_URI,
                true,
                smsObserver!!
            )
        } catch (e: Exception) {
            android.util.Log.e("SmsPlugin", "registerSmsObserver error: ${e.message}")
        }
    }

    private fun unregisterSmsObserver() {
        smsObserver?.let {
            context?.contentResolver?.unregisterContentObserver(it)
        }
        smsObserver = null
    }

    private fun checkStatusChanges() {
        val currentContext = context ?: return
        val sink = statusSink ?: return

        try {
            currentContext.contentResolver.query(
                Telephony.Sms.CONTENT_URI,
                arrayOf("_id", "read"),
                null,
                null,
                "date DESC LIMIT 30"
            )?.use { cursor ->
                val idIdx   = cursor.getColumnIndex("_id")
                val readIdx = cursor.getColumnIndex("read")

                while (cursor.moveToNext()) {
                    val smsId = if (idIdx >= 0) cursor.getString(idIdx) ?: continue else continue
                    val read  = if (readIdx >= 0) cursor.getInt(readIdx) else continue

                    sink.success(mapOf("id" to smsId, "read" to read))
                }
            }
        } catch (e: Exception) {
            android.util.Log.e("SmsPlugin", "checkStatusChanges error: ${e.message}")
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val currentContext = context
        if (currentContext == null) {
            result.error("NULL_CONTEXT", "Context is not available", null)
            return
        }

        when (call.method) {
            "requestPermissions" -> {
                val hasPermission = ContextCompat.checkSelfPermission(
                    currentContext, Manifest.permission.READ_SMS
                ) == PackageManager.PERMISSION_GRANTED
                result.success(hasPermission)
            }

            "fetchMessages" -> {
                val type  = call.argument<String>("type")
                val start = call.argument<Int>("start") ?: 0
                val count = call.argument<Int>("count") ?: 50
                val query = call.argument<String>("query")

                if (type.isNullOrEmpty()) {
                    result.error("INVALID_ARGUMENT", "Missing required argument: type", null)
                    return
                }
                result.success(fetchMessages(type, start, count, query))
            }

            "getMessageCount" -> {
                val type = call.argument<String>("type")
                if (type.isNullOrEmpty()) {
                    result.error("INVALID_ARGUMENT", "Missing required argument: type", null)
                    return
                }
                result.success(getMessageCount(type))
            }

            "getUnreadCount" -> {
                val type = call.argument<String>("type") ?: "inbox"
                result.success(getUnreadCount(type))
            }

            else -> result.notImplemented()
        }
    }

    private fun fetchMessages(
        type: String, start: Int, count: Int, query: String?
    ): List<Map<String, Any>> {
        val currentContext = context ?: return emptyList()

        val uri = when (type.lowercase()) {
            "inbox" -> Telephony.Sms.Inbox.CONTENT_URI
            "sent"  -> Telephony.Sms.Sent.CONTENT_URI
            "draft" -> Telephony.Sms.Draft.CONTENT_URI
            else    -> Telephony.Sms.Inbox.CONTENT_URI
        }

        val selection     = if (!query.isNullOrEmpty()) "body LIKE ? OR address LIKE ?" else null
        val selectionArgs = if (!query.isNullOrEmpty()) arrayOf("%$query%", "%$query%") else null
        val sortOrder     = "date DESC LIMIT $count OFFSET $start"
        val list          = mutableListOf<Map<String, Any>>()

        currentContext.contentResolver.query(
            uri, null, selection, selectionArgs, sortOrder
        )?.use { cursor ->
            val idIdx      = cursor.getColumnIndex("_id")
            val bodyIdx    = cursor.getColumnIndex("body")
            val addressIdx = cursor.getColumnIndex("address")
            val dateIdx    = cursor.getColumnIndex("date")
            val typeIdx    = cursor.getColumnIndex("type")
            val readIdx    = cursor.getColumnIndex("read")
            val seenIdx    = cursor.getColumnIndex("seen")
            val threadIdx  = cursor.getColumnIndex("thread_id")

            while (cursor.moveToNext()) {
                list.add(mapOf(
                    "id"       to (if (idIdx >= 0) cursor.getString(idIdx) else ""),
                    "body"     to (if (bodyIdx >= 0) cursor.getString(bodyIdx) else ""),
                    "address"  to (if (addressIdx >= 0) cursor.getString(addressIdx) else ""),
                    "date"     to (if (dateIdx >= 0) cursor.getLong(dateIdx) else 0L),
                    "type"     to (if (typeIdx >= 0) cursor.getString(typeIdx) else ""),
                    "read"     to (if (readIdx >= 0) cursor.getInt(readIdx) else 1),
                    "seen"     to (if (seenIdx >= 0) cursor.getInt(seenIdx) else 1),
                    "threadId" to (if (threadIdx >= 0) cursor.getString(threadIdx) else "")
                ))
            }
        }
        return list
    }

    private fun getMessageCount(type: String): Int {
        val currentContext = context ?: return 0
        val uri = when (type.lowercase()) {
            "inbox" -> Telephony.Sms.Inbox.CONTENT_URI
            "sent"  -> Telephony.Sms.Sent.CONTENT_URI
            "draft" -> Telephony.Sms.Draft.CONTENT_URI
            else    -> Telephony.Sms.Inbox.CONTENT_URI
        }
        return currentContext.contentResolver.query(
            uri, null, null, null, null
        )?.use { it.count } ?: 0
    }

    private fun getUnreadCount(type: String): Int {
        val currentContext = context ?: return 0
        val uri = when (type.lowercase()) {
            "inbox" -> Telephony.Sms.Inbox.CONTENT_URI
            "sent"  -> Telephony.Sms.Sent.CONTENT_URI
            else    -> Telephony.Sms.Inbox.CONTENT_URI
        }
        return currentContext.contentResolver.query(
            uri, null, "read = 0", null, null
        )?.use { it.count } ?: 0
    }

    // ✅ SMS entrants — relit depuis content://sms après 500ms pour avoir la date exacte
    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        smsReceiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                val currentContext = ctx ?: return

                // ✅ Délai 500ms pour laisser Android écrire le SMS dans content://sms
                Handler(Looper.getMainLooper()).postDelayed({
                    try {
                        currentContext.contentResolver.query(
                            Telephony.Sms.Inbox.CONTENT_URI,
                            null,
                            null,
                            null,
                            "date DESC LIMIT 1"
                        )?.use { cursor ->
                            if (cursor.moveToFirst()) {
                                val idIdx      = cursor.getColumnIndex("_id")
                                val bodyIdx    = cursor.getColumnIndex("body")
                                val addressIdx = cursor.getColumnIndex("address")
                                val dateIdx    = cursor.getColumnIndex("date")
                                val readIdx    = cursor.getColumnIndex("read")
                                val seenIdx    = cursor.getColumnIndex("seen")
                                val threadIdx  = cursor.getColumnIndex("thread_id")

                                eventSink?.success(mapOf(
                                    "id"       to (if (idIdx >= 0) cursor.getString(idIdx) else ""),
                                    "address"  to (if (addressIdx >= 0) cursor.getString(addressIdx) else ""),
                                    "body"     to (if (bodyIdx >= 0) cursor.getString(bodyIdx) else ""),
                                    "date"     to (if (dateIdx >= 0) cursor.getLong(dateIdx) else 0L), // ✅ date exacte ms
                                    "type"     to "inbox",
                                    "read"     to (if (readIdx >= 0) cursor.getInt(readIdx) else 0),
                                    "seen"     to (if (seenIdx >= 0) cursor.getInt(seenIdx) else 0),
                                    "threadId" to (if (threadIdx >= 0) cursor.getString(threadIdx) else "")
                                ))
                            }
                        }
                    } catch (e: Exception) {
                        android.util.Log.e("SmsPlugin", "onReceive error: ${e.message}")
                    }
                }, 500)
            }
        }

        try {
            context?.registerReceiver(
                smsReceiver,
                IntentFilter("android.provider.Telephony.SMS_RECEIVED")
            )
        } catch (e: Exception) {
            eventSink?.error("RECEIVER_ERROR", "Failed to register SMS receiver", e.message)
        }
    }

    override fun onCancel(arguments: Any?) {
        try { context?.unregisterReceiver(smsReceiver) } catch (_: Exception) {}
        smsReceiver = null
        eventSink   = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) { activity = binding.activity }
    override fun onDetachedFromActivityForConfigChanges() {}
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {}
    override fun onDetachedFromActivity() { activity = null }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        unregisterSmsObserver()
        channel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        statusChannel.setStreamHandler(null)
        context = null
    }
}