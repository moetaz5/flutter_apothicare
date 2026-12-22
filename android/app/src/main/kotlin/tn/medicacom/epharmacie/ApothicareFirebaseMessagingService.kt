package tn.medicacom.epharmacie

import android.app.ActivityManager
import android.content.Context
import android.os.Bundle
import android.util.Log
import com.google.firebase.messaging.RemoteMessage
import com.hiennv.flutter_callkit_incoming.CallkitConstants
import com.hiennv.flutter_callkit_incoming.CallkitIncomingBroadcastReceiver
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService
import org.json.JSONObject

/**
 * Service FCM natif Android pour les appels entrants ApothiCare.
 *
 * Lorsque l'application est fermée ou en arrière-plan, ce service affiche/annule
 * l'appel CallKit directement en natif (<50ms) sans démarrer un isolate Flutter
 * headless (souvent bloqué ou ralenti sur Samsung One UI / Android 14-16).
 */
class ApothicareFirebaseMessagingService : FlutterFirebaseMessagingService() {

    companion object {
        private const val TAG = "ApothicareFcmCall"
        private const val DEFAULT_BASE_URL = "https://www.apothicare.tn/"
    }

    override fun onMessageReceived(remoteMessage: RemoteMessage) {
        val data = remoteMessage.data
        val type = data["type"]?.trim() ?: ""

        if (type == "call_invite" || type == "call_cancel") {
            if (!isAppInForeground()) {
                if (type == "call_cancel") {
                    handleBackgroundCallCancel(data)
                    return
                }
                if (handleBackgroundCallInvite(data)) {
                    return
                }
            }
        }

        // Premier plan ou autres notifications (messages, actualités, etc.) -> flux Flutter standard
        super.onMessageReceived(remoteMessage)
    }

    private fun isAppInForeground(): Boolean {
        return try {
            val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return false
            val procs = am.runningAppProcesses ?: return false
            val pkg = packageName
            procs.any {
                it.processName == pkg &&
                    it.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun getLoggedInUserId(): Int? {
        return try {
            val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val rawUser = prefs.getString("flutter.connectedUser", null)?.trim() ?: return null
            if (rawUser.isEmpty()) return null
            val json = JSONObject(rawUser)
            val id = json.optInt("id", 0)
            if (id > 0) id else null
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveAvatarUrl(raw: String?): String {
        val trimmed = raw?.trim() ?: ""
        if (trimmed.isEmpty() || trimmed.equals("null", ignoreCase = true) || trimmed.startsWith("data:")) {
            return ""
        }
        if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) {
            return trimmed
        }
        val clean = if (trimmed.startsWith("/")) trimmed.substring(1) else trimmed
        return if (clean.startsWith("uploads/")) {
            "$DEFAULT_BASE_URL$clean"
        } else {
            "${DEFAULT_BASE_URL}uploads/$clean"
        }
    }

    private fun isFreshCallInvite(data: Map<String, String>): Boolean {
        val tsMs = data["timestamp"]?.toLongOrNull() ?: return true
        if (tsMs <= 0L) return true
        val ageMs = System.currentTimeMillis() - tsMs
        // Tolérance aux décalages d'horloge appareil/serveur (> 10 min)
        if (ageMs < -5000L || ageMs > 600000L) return true
        return ageMs <= 90000L
    }

    private fun handleBackgroundCallInvite(data: Map<String, String>): Boolean {
        return try {
            val callId = (data["callId"] ?: data["id"] ?: "").trim()
            if (callId.isEmpty()) return false
            if (!isFreshCallInvite(data)) {
                Log.d(TAG, "Ignoring stale call_invite callId=$callId")
                return true
            }

            val loggedUserId = getLoggedInUserId()
            if (loggedUserId == null) {
                Log.d(TAG, "No logged-in user in FlutterSharedPreferences -> ignoring call_invite")
                return true
            }

            val receiverId = (data["id_receiver"] ?: data["idReceiver"] ?: data["receiverId"])
                ?.toIntOrNull()
            if (receiverId != null && receiverId != loggedUserId) {
                Log.d(TAG, "call_invite receiverId=$receiverId != loggedUserId=$loggedUserId -> ignoring")
                return true
            }

            val callerName = (data["callerName"] ?: data["nameCaller"] ?: "ApothiCare").trim()
                .ifEmpty { "ApothiCare" }
            val isVideo = data["callType"] == "video" || data["isVideo"] == "true"
            val avatarUrl = resolveAvatarUrl(data["callerAvatar"])

            val extraMap = HashMap<String, Any?>()
            for ((k, v) in data) {
                extraMap[k] = v
            }
            extraMap["callId"] = callId
            extraMap["apiBaseUrl"] = DEFAULT_BASE_URL

            val bundle = Bundle().apply {
                putString(CallkitConstants.EXTRA_CALLKIT_ID, callId)
                putString(CallkitConstants.EXTRA_CALLKIT_NAME_CALLER, callerName)
                putString(CallkitConstants.EXTRA_CALLKIT_APP_NAME, "ApothiCare")
                putString(
                    CallkitConstants.EXTRA_CALLKIT_HANDLE,
                    if (isVideo) "Appel vidéo Apothicare" else "Appel audio Apothicare"
                )
                putString(CallkitConstants.EXTRA_CALLKIT_AVATAR, avatarUrl)
                putInt(CallkitConstants.EXTRA_CALLKIT_TYPE, if (isVideo) 1 else 0)
                putLong(CallkitConstants.EXTRA_CALLKIT_DURATION, 45000L)
                putString(CallkitConstants.EXTRA_CALLKIT_TEXT_ACCEPT, "Répondre")
                putString(CallkitConstants.EXTRA_CALLKIT_TEXT_DECLINE, "Refuser")
                putBoolean(CallkitConstants.EXTRA_CALLKIT_IS_CUSTOM_NOTIFICATION, true)
                putBoolean(CallkitConstants.EXTRA_CALLKIT_IS_SHOW_LOGO, true)
                putString(CallkitConstants.EXTRA_CALLKIT_LOGO_URL, "assets/images/logo1.png")
                putString(CallkitConstants.EXTRA_CALLKIT_RINGTONE_PATH, "ringtone_default")
                putString(CallkitConstants.EXTRA_CALLKIT_BACKGROUND_COLOR, "#0E2417")
                putString(CallkitConstants.EXTRA_CALLKIT_ACTION_COLOR, "#16A34A")
                putString(CallkitConstants.EXTRA_CALLKIT_TEXT_COLOR, "#FFFFFF")
                putString(
                    CallkitConstants.EXTRA_CALLKIT_INCOMING_CALL_NOTIFICATION_CHANNEL_NAME,
                    "Appels Apothicare"
                )
                putString(
                    CallkitConstants.EXTRA_CALLKIT_MISSED_CALL_NOTIFICATION_CHANNEL_NAME,
                    "Appels manqués"
                )
                putBoolean(CallkitConstants.EXTRA_CALLKIT_IS_SHOW_FULL_LOCKED_SCREEN, true)
                putBoolean(CallkitConstants.EXTRA_CALLKIT_IS_FULL_SCREEN, false)
                putSerializable(CallkitConstants.EXTRA_CALLKIT_HEADERS, HashMap<String, Any?>())
                putSerializable(CallkitConstants.EXTRA_CALLKIT_EXTRA, extraMap)
            }

            val incomingIntent = CallkitIncomingBroadcastReceiver.getIntentIncoming(
                applicationContext,
                bundle
            )
            sendBroadcast(incomingIntent)
            Log.d(TAG, "Native background CallKit incoming dispatched callId=$callId caller=$callerName")
            true
        } catch (e: Exception) {
            Log.e(TAG, "handleBackgroundCallInvite failed", e)
            false
        }
    }

    private fun handleBackgroundCallCancel(data: Map<String, String>) {
        try {
            val callId = (data["callId"] ?: data["id"] ?: "").trim()
            if (callId.isEmpty()) return
            val extraMap = HashMap<String, Any?>()
            for ((k, v) in data) {
                extraMap[k] = v
            }
            extraMap["callId"] = callId
            val bundle = Bundle().apply {
                putString(CallkitConstants.EXTRA_CALLKIT_ID, callId)
                putSerializable(CallkitConstants.EXTRA_CALLKIT_EXTRA, extraMap)
            }
            val endIntent = CallkitIncomingBroadcastReceiver.getIntentEnded(
                applicationContext,
                bundle
            )
            sendBroadcast(endIntent)
            Log.d(TAG, "Native background CallKit cancel dispatched callId=$callId")
        } catch (e: Exception) {
            Log.e(TAG, "handleBackgroundCallCancel failed", e)
        }
    }
}
