package com.budget.tracker_app

import android.Manifest
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.provider.Telephony
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val CHANNEL = "com.budget.tracker_app/message_capture"
        private const val SMS_PERMISSION_REQUEST_CODE = 7412
    }

    private var messageChannel: MethodChannel? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        messageChannel = channel

        SmsTransactionReceiver.onSmsReceivedListener = { payload ->
            mainHandler.post {
                try {
                    messageChannel?.invokeMethod("onSmsReceived", payload)
                } catch (_: Exception) {
                }
            }
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasSmsPermission" -> {
                    result.success(hasSmsPermissions())
                }

                "requestSmsPermission" -> {
                    if (hasSmsPermissions()) {
                        result.success(true)
                    } else if (pendingPermissionResult != null) {
                        result.error("PERMISSION_IN_PROGRESS", "SMS permission request already active", null)
                    } else {
                        pendingPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(
                                Manifest.permission.READ_SMS,
                                Manifest.permission.RECEIVE_SMS
                            ),
                            SMS_PERMISSION_REQUEST_CODE
                        )
                    }
                }

                "setSmsCaptureEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    SmsTransactionReceiver.setEnabled(applicationContext, enabled)
                    result.success(true)
                }

                "getBufferedSms" -> {
                    result.success(SmsTransactionReceiver.getBufferedSms(applicationContext))
                }

                "clearBufferedSms" -> {
                    val ids = call.argument<List<String>>("ids")
                    SmsTransactionReceiver.clearBufferedSms(applicationContext, ids)
                    result.success(true)
                }

                "readRecentSms" -> {
                    if (!hasReadSmsPermission()) {
                        result.success(emptyList<Map<String, Any>>())
                    } else {
                        val sinceTimestamp = call.argument<Number>("sinceTimestamp")?.toLong() ?: 0L
                        val limit = (call.argument<Number>("limit")?.toInt() ?: 200).coerceIn(1, 500)
                        result.success(readRecentSmsInbox(sinceTimestamp, limit))
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        SmsTransactionReceiver.onSmsReceivedListener = null
        messageChannel = null
        super.onDestroy()
    }

    private fun hasReadSmsPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.READ_SMS
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun hasReceiveSmsPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.RECEIVE_SMS
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun hasSmsPermissions(): Boolean {
        return hasReadSmsPermission() && hasReceiveSmsPermission()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SMS_PERMISSION_REQUEST_CODE) {
            val callback = pendingPermissionResult
            pendingPermissionResult = null
            callback?.success(hasSmsPermissions())
        }
    }

    private fun readRecentSmsInbox(sinceTimestamp: Long, limit: Int): List<Map<String, Any>> {
        val messages = mutableListOf<Map<String, Any>>()
        val projection = arrayOf(
            Telephony.Sms.Inbox._ID,
            Telephony.Sms.Inbox.ADDRESS,
            Telephony.Sms.Inbox.BODY,
            Telephony.Sms.Inbox.DATE
        )
        val selection = if (sinceTimestamp > 0L) "${Telephony.Sms.Inbox.DATE} >= ?" else null
        val selectionArgs = if (sinceTimestamp > 0L) arrayOf(sinceTimestamp.toString()) else null
        val sortOrder = "${Telephony.Sms.Inbox.DATE} DESC"

        try {
            contentResolver.query(
                Telephony.Sms.Inbox.CONTENT_URI,
                projection,
                selection,
                selectionArgs,
                sortOrder
            )?.use { cursor ->
                val idCol = cursor.getColumnIndex(Telephony.Sms.Inbox._ID)
                val addressCol = cursor.getColumnIndex(Telephony.Sms.Inbox.ADDRESS)
                val bodyCol = cursor.getColumnIndex(Telephony.Sms.Inbox.BODY)
                val dateCol = cursor.getColumnIndex(Telephony.Sms.Inbox.DATE)

                while (cursor.moveToNext() && messages.size < limit) {
                    val body = if (bodyCol >= 0) cursor.getString(bodyCol) ?: "" else ""
                    if (body.isBlank()) continue
                    val id = if (idCol >= 0) cursor.getString(idCol) ?: "" else ""
                    val sender = if (addressCol >= 0) cursor.getString(addressCol) ?: "Unknown" else "Unknown"
                    val timestamp = if (dateCol >= 0) cursor.getLong(dateCol) else 0L
                    messages.add(
                        mapOf(
                            "id" to "inbox_$id",
                            "sender" to sender,
                            "body" to body,
                            "timestamp" to timestamp
                        )
                    )
                }
            }
        } catch (_: Exception) {
        }
        return messages
    }
}
