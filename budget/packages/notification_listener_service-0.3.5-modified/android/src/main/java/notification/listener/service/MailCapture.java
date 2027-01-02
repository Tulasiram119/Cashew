package notification.listener.service;

import android.app.Notification;
import android.content.Context;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.service.notification.StatusBarNotification;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;

/**
 * Keeps mail notifications that mention an amount until the app has read them,
 * since the app only hears about notifications while it is running.
 */
public final class MailCapture {
    private static final String PREFS_NAME = "cashew_mail_capture";
    private static final String KEY_ENABLED = "enabled";
    private static final String KEY_PENDING = "pending";
    private static final int MAX_PENDING = 200;
    private static final String GMAIL = "com.google.android.gm";
    private static final Pattern AMOUNT = Pattern.compile(
            "(₹|\\brs\\b|\\brs\\.|\\binr\\b|\\$|€|£|\\b(usd|eur|gbp|aed|sgd|cad|aud)\\b)[\\s*]*[0-9]"
                    + "|[0-9]\\s*(inr|rs|usd|eur|gbp|aed|sgd|cad|aud)\\b",
            Pattern.CASE_INSENSITIVE);

    private MailCapture() {
    }

    public static boolean isMail(String packageName) {
        return GMAIL.equals(packageName);
    }

    private static SharedPreferences prefs(Context context) {
        return context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
    }

    public static void setEnabled(Context context, boolean enabled) {
        SharedPreferences.Editor editor = prefs(context).edit().putBoolean(KEY_ENABLED, enabled);
        if (!enabled) editor.remove(KEY_PENDING);
        editor.apply();
    }

    /** The expanded text. For a mail that is the subject and the start of the body. */
    public static String fullText(Bundle extras) {
        CharSequence text = extras.getCharSequence(Notification.EXTRA_TEXT);
        CharSequence bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT);
        if (bigText == null || bigText.length() == 0) return text == null ? null : text.toString();
        if (text == null || bigText.toString().contains(text)) return bigText.toString();
        return text + "\n" + bigText;
    }

    public static long time(StatusBarNotification sbn) {
        long when = sbn.getNotification().when;
        return when > 0 ? when : sbn.getPostTime();
    }

    /** The same mail can be posted again, which has to give the same id. */
    public static String id(StatusBarNotification sbn, String fullText) {
        return "mail_" + sbn.getKey().hashCode() + "_" + time(sbn) + "_"
                + (fullText == null ? 0 : fullText.hashCode());
    }

    public static synchronized void save(Context context, StatusBarNotification sbn, String title,
                                         String fullText) {
        if (!prefs(context).getBoolean(KEY_ENABLED, false)) return;
        if (fullText == null || !AMOUNT.matcher(fullText).find()) return;
        String id = id(sbn, fullText);
        JSONArray kept = new JSONArray();
        JSONArray pending = read(context);
        for (int i = Math.max(0, pending.length() - MAX_PENDING + 1); i < pending.length(); i++) {
            JSONObject item = pending.optJSONObject(i);
            if (item != null && !id.equals(item.optString("id"))) kept.put(item);
        }
        try {
            kept.put(new JSONObject()
                    .put("id", id)
                    .put("packageName", sbn.getPackageName())
                    .put("title", title == null ? "" : title)
                    .put("fullContent", fullText)
                    .put("timestamp", time(sbn)));
        } catch (JSONException e) {
            return;
        }
        prefs(context).edit().putString(KEY_PENDING, kept.toString()).apply();
    }

    public static synchronized List<Map<String, Object>> getPending(Context context) {
        List<Map<String, Object>> result = new ArrayList<>();
        JSONArray pending = read(context);
        for (int i = 0; i < pending.length(); i++) {
            JSONObject item = pending.optJSONObject(i);
            if (item == null) continue;
            Map<String, Object> entry = new HashMap<>();
            entry.put("captureId", item.optString("id"));
            entry.put("packageName", item.optString("packageName"));
            entry.put("title", item.optString("title"));
            entry.put("fullContent", item.optString("fullContent"));
            entry.put("timestamp", item.optLong("timestamp"));
            result.add(entry);
        }
        return result;
    }

    public static synchronized void clear(Context context, List<String> ids) {
        if (ids == null) return;
        JSONArray kept = new JSONArray();
        JSONArray pending = read(context);
        for (int i = 0; i < pending.length(); i++) {
            JSONObject item = pending.optJSONObject(i);
            if (item != null && !ids.contains(item.optString("id"))) kept.put(item);
        }
        prefs(context).edit().putString(KEY_PENDING, kept.toString()).apply();
    }

    private static JSONArray read(Context context) {
        try {
            return new JSONArray(prefs(context).getString(KEY_PENDING, "[]"));
        } catch (JSONException e) {
            return new JSONArray();
        }
    }
}
