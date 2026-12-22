package com.budget.tracker_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import org.json.JSONArray
import org.json.JSONObject

class SmsTransactionReceiver : BroadcastReceiver() {
    companion object {
        const val PREFS_NAME = "cashew_message_capture"
        const val KEY_ENABLED = "sms_capture_enabled"
        const val KEY_PENDING_SMS = "pending_sms"
        private const val MAX_BUFFERED_SMS = 200

        @Volatile
        var onSmsReceivedListener: ((Map<String, Any>) -> Unit)? = null

        fun isEnabled(context: Context): Boolean {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            return prefs.getBoolean(KEY_ENABLED, false)
        }

        fun setEnabled(context: Context, enabled: Boolean) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putBoolean(KEY_ENABLED, enabled).apply()
        }

        fun getBufferedSms(context: Context): List<Map<String, Any>> {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_PENDING_SMS, "[]") ?: "[]"
            val result = mutableListOf<Map<String, Any>>()
            try {
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    result.add(
                        mapOf(
                            "id" to obj.optString("id"),
                            "sender" to obj.optString("sender"),
                            "body" to obj.optString("body"),
                            "timestamp" to obj.optLong("timestamp")
                        )
                    )
                }
            } catch (_: Exception) {
            }
            return result
        }

        fun clearBufferedSms(context: Context, ids: List<String>?) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            if (ids == null) {
                prefs.edit().putString(KEY_PENDING_SMS, "[]").apply()
                return
            }
            val idSet = ids.toSet()
            val raw = prefs.getString(KEY_PENDING_SMS, "[]") ?: "[]"
            val kept = JSONArray()
            try {
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) {
                    val obj = arr.optJSONObject(i) ?: continue
                    if (!idSet.contains(obj.optString("id"))) {
                        kept.put(obj)
                    }
                }
            } catch (_: Exception) {
            }
            prefs.edit().putString(KEY_PENDING_SMS, kept.toString()).apply()
        }

        private fun appendBufferedSms(context: Context, entry: JSONObject) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val raw = prefs.getString(KEY_PENDING_SMS, "[]") ?: "[]"
            val updated = JSONArray()
            try {
                val arr = JSONArray(raw)
                val startIdx = if (arr.length() >= MAX_BUFFERED_SMS) {
                    arr.length() - MAX_BUFFERED_SMS + 1
                } else {
                    0
                }
                for (i in startIdx until arr.length()) {
                    val existing = arr.optJSONObject(i)
                    if (existing != null) updated.put(existing)
                }
            } catch (_: Exception) {
            }
            updated.put(entry)
            prefs.edit().putString(KEY_PENDING_SMS, updated.toString()).apply()
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!isEnabled(context)) return

        val messages = try {
            Telephony.Sms.Intents.getMessagesFromIntent(intent)
        } catch (_: Exception) {
            return
        }
        if (messages.isNullOrEmpty()) return

        // Concatenate multi-part SMS messages grouped by sender
        val groupedBodies = linkedMapOf<String, StringBuilder>()
        val groupedTimestamps = mutableMapOf<String, Long>()
        for (sms in messages) {
            val sender = sms.displayOriginatingAddress ?: sms.originatingAddress ?: "Unknown"
            val body = sms.displayMessageBody ?: sms.messageBody ?: ""
            val builder = groupedBodies.getOrPut(sender) { StringBuilder() }
            builder.append(body)
            val ts = sms.timestampMillis
            if (!groupedTimestamps.containsKey(sender) || ts > (groupedTimestamps[sender] ?: 0L)) {
                groupedTimestamps[sender] = if (ts > 0L) ts else System.currentTimeMillis()
            }
        }

        for ((sender, bodyBuilder) in groupedBodies) {
            val body = bodyBuilder.toString().trim()
            if (body.isEmpty()) continue
            val timestamp = groupedTimestamps[sender] ?: System.currentTimeMillis()
            val id = "rx_${timestamp}_${sender.hashCode()}_${body.hashCode()}"

            val jsonObj = JSONObject().apply {
                put("id", id)
                put("sender", sender)
                put("body", body)
                put("timestamp", timestamp)
            }
            appendBufferedSms(context, jsonObj)

            val listener = onSmsReceivedListener
            if (listener != null) {
                listener.invoke(
                    mapOf(
                        "id" to id,
                        "sender" to sender,
                        "body" to body,
                        "timestamp" to timestamp
                    )
                )
            }
        }
    }
}
