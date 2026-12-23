package tn.medicacom.epharmacie

import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import org.json.JSONObject
import java.util.Calendar

class TreatmentAlarmReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_TRIGGER = "tn.medicacom.epharmacie.ACTION_TREATMENT_ALARM"
        const val ACTION_MARK_TAKEN = "tn.medicacom.epharmacie.ACTION_TREATMENT_TAKEN"
        const val ACTION_SNOOZE_10 = "tn.medicacom.epharmacie.ACTION_TREATMENT_SNOOZE_10"
        private const val PREFS_NAME = "apothicare_native_alarms"
        private const val CHANNEL_SOUND_ID = "apothicare_traitement_alarm_v2"
        private const val CHANNEL_FS_SILENT_ID = "apothicare_traitement_alarm_fs_v1"

        fun scheduleExactAlarm(
            context: Context,
            alarmId: Int,
            triggerAtMillis: Long,
            produit: String,
            posologie: String,
            timeStr: String,
            remainingDays: Int,
            isArabic: Boolean,
            repeatDaily: Boolean,
            hour: Int,
            minute: Int,
        ) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, TreatmentAlarmReceiver::class.java).apply {
                action = ACTION_TRIGGER
                putExtra("alarm_id", alarmId)
                putExtra("produit", produit)
                putExtra("posologie", posologie)
                putExtra("time_str", timeStr)
                putExtra("remaining_days", remainingDays)
                putExtra("is_arabic", isArabic)
                putExtra("repeat_daily", repeatDaily)
                putExtra("hour", hour)
                putExtra("minute", minute)
            }

            val pi = PendingIntent.getBroadcast(
                context,
                alarmId,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            // Sauvegarder pour restauration automatique après redémarrage du téléphone
            if (repeatDaily) {
                val obj = JSONObject().apply {
                    put("alarm_id", alarmId)
                    put("produit", produit)
                    put("posologie", posologie)
                    put("time_str", timeStr)
                    put("remaining_days", remainingDays)
                    put("is_arabic", isArabic)
                    put("hour", hour)
                    put("minute", minute)
                }
                context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .putString("alarm_$alarmId", obj.toString())
                    .apply()
            }

            try {
                // AlarmClock contourne Doze / économie de batterie et réveille l'appareil à la seconde exacte
                val showIntent = PendingIntent.getActivity(
                    context,
                    alarmId + 500000,
                    Intent(context, MainActivity::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                val info = AlarmManager.AlarmClockInfo(triggerAtMillis, showIntent)
                alarmManager.setAlarmClock(info, pi)
            } catch (_: SecurityException) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                }
            } catch (_: Exception) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    alarmManager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                } else {
                    alarmManager.set(AlarmManager.RTC_WAKEUP, triggerAtMillis, pi)
                }
            }
        }

        fun cancelAlarm(context: Context, alarmId: Int) {
            val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, TreatmentAlarmReceiver::class.java).apply {
                action = ACTION_TRIGGER
            }
            val pi = PendingIntent.getBroadcast(
                context,
                alarmId,
                intent,
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
            )
            if (pi != null) {
                alarmManager.cancel(pi)
                pi.cancel()
            }
            context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                .edit()
                .remove("alarm_$alarmId")
                .apply()
        }

        fun cancelAllAlarms(context: Context) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val allKeys = prefs.all.keys.toList()
            for (k in allKeys) {
                if (k.startsWith("alarm_")) {
                    val id = k.removePrefix("alarm_").toIntOrNull()
                    if (id != null) {
                        cancelAlarm(context, id)
                    }
                }
            }
            prefs.edit().clear().apply()
        }

        fun launchFullScreenAlarm(
            context: Context,
            alarmId: Int,
            produit: String,
            posologie: String,
            timeStr: String,
            remainingDays: Int,
            isArabic: Boolean,
            forceActivityNow: Boolean = false,
        ) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            val isScreenOff = pm?.isInteractive == false

            // Réveiller brièvement l'écran si éteint
            if (isScreenOff) {
                try {
                    @Suppress("DEPRECATION")
                    val wl = pm?.newWakeLock(
                        PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
                        "apothicare:TreatmentAlarmWakeLock"
                    )
                    wl?.acquire(10_000L)
                } catch (_: Exception) {}
            }

            val activityIntent = Intent(context, TreatmentAlarmActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP
                )
                putExtra("alarm_id", alarmId)
                putExtra("produit", produit)
                putExtra("posologie", posologie)
                putExtra("time_str", timeStr)
                putExtra("remaining_days", remainingDays)
                putExtra("is_arabic", isArabic)
                putExtra("play_audio", true)
            }

            val fullScreenPi = PendingIntent.getActivity(
                context,
                alarmId,
                activityIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            // Boutons d'action sur la notification normale (Pris ✓ et Rappeler +10 min)
            val takenIntent = Intent(context, TreatmentAlarmReceiver::class.java).apply {
                action = ACTION_MARK_TAKEN
                putExtra("alarm_id", alarmId)
            }
            val takenPi = PendingIntent.getBroadcast(
                context,
                alarmId + 100000,
                takenIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            val snoozeIntent = Intent(context, TreatmentAlarmReceiver::class.java).apply {
                action = ACTION_SNOOZE_10
                putExtra("alarm_id", alarmId)
                putExtra("produit", produit)
                putExtra("posologie", posologie)
                putExtra("remaining_days", remainingDays)
                putExtra("is_arabic", isArabic)
            }
            val snoozePi = PendingIntent.getBroadcast(
                context,
                alarmId + 200000,
                snoozeIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

            ensureChannels(context, isArabic)

            val title = if (isArabic) {
                "⏰ منبه أبوتيكير — موعد الدواء"
            } else {
                "⏰ Alarme Apothicare — Prise de médicament"
            }
            val body = if (isArabic) {
                "العلاج : $produit • الوقت : $timeStr"
            } else {
                "Traitement : $produit • Heure : $timeStr"
            }
            val cleanPoso = posologie.trim()
            val bigText = if (isArabic) {
                buildString {
                    append("الدواء : $produit")
                    if (cleanPoso.isNotEmpty() && cleanPoso != "-") append("\nالجرعة : $cleanPoso مرات / يوم")
                    append("\nالموعد : $timeStr")
                    if (remainingDays > 0) append("\nالمدة المتبقية : $remainingDays أيام")
                }
            } else {
                buildString {
                    append("Traitement : $produit")
                    if (cleanPoso.isNotEmpty() && cleanPoso != "-") append("\nPosologie : $cleanPoso fois / jour")
                    append("\nHeure prévue : $timeStr")
                    if (remainingDays > 0) append("\nJours restants : $remainingDays j")
                }
            }

            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            // Si l'écran plein écran peut s'ouvrir directement, afficher UNIQUEMENT le mode plein écran
            // (sans bannière de notification superposée en haut de l'écran).
            var startedDirectly = false
            if (forceActivityNow) {
                try {
                    context.startActivity(activityIntent)
                    startedDirectly = true
                } catch (_: Exception) {}
            }

            if (!startedDirectly) {
                val builder = NotificationCompat.Builder(context, CHANNEL_FS_SILENT_ID)
                    .setSmallIcon(R.mipmap.launcher_icon)
                    .setContentTitle(title)
                    .setContentText(body)
                    .setStyle(NotificationCompat.BigTextStyle().bigText(bigText))
                    .setPriority(NotificationCompat.PRIORITY_MAX)
                    .setCategory(NotificationCompat.CATEGORY_ALARM)
                    .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                    .setAutoCancel(true)
                    .setOnlyAlertOnce(true)
                    .setColor(Color.parseColor("#71A246"))
                    .setContentIntent(fullScreenPi)
                    .setFullScreenIntent(fullScreenPi, true)
                    .addAction(
                        0,
                        if (isArabic) "تم التناول ✓" else "Pris ✓",
                        takenPi
                    )
                    .addAction(
                        0,
                        if (isArabic) "تذكير (+10 د)" else "Rappeler (+10 min)",
                        snoozePi
                    )

                nm.notify(alarmId, builder.build())

                try {
                    context.startActivity(activityIntent)
                } catch (_: Exception) {
                    // Si Android bloque startActivity en arrière-plan, re-notifier sur le canal sonore (8s une fois)
                    val fallbackBuilder = NotificationCompat.Builder(context, CHANNEL_SOUND_ID)
                        .setSmallIcon(R.mipmap.launcher_icon)
                        .setContentTitle(title)
                        .setContentText(body)
                        .setStyle(NotificationCompat.BigTextStyle().bigText(bigText))
                        .setPriority(NotificationCompat.PRIORITY_MAX)
                        .setCategory(NotificationCompat.CATEGORY_ALARM)
                        .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
                        .setAutoCancel(true)
                        .setOnlyAlertOnce(true)
                        .setColor(Color.parseColor("#71A246"))
                        .setContentIntent(fullScreenPi)
                        .setFullScreenIntent(fullScreenPi, true)
                        .addAction(0, if (isArabic) "تم التناول ✓" else "Pris ✓", takenPi)
                        .addAction(0, if (isArabic) "تذكير (+10 د)" else "Rappeler (+10 min)", snoozePi)
                    nm.notify(alarmId, fallbackBuilder.build())
                }
            }
        }

        private fun ensureChannels(context: Context, isArabic: Boolean) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

            if (nm.getNotificationChannel(CHANNEL_SOUND_ID) == null) {
                val soundUri = Uri.parse("android.resource://${context.packageName}/${R.raw.apothicare_alarm}")
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                val ch = NotificationChannel(
                    CHANNEL_SOUND_ID,
                    if (isArabic) "منبهات الأدوية - أبوتيكير" else "Alarmes Traitement Apothicare",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    setSound(soundUri, attrs)
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 600, 300, 600, 300, 600, 400, 800)
                    lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
                }
                nm.createNotificationChannel(ch)
            }

            if (nm.getNotificationChannel(CHANNEL_FS_SILENT_ID) == null) {
                val chFs = NotificationChannel(
                    CHANNEL_FS_SILENT_ID,
                    if (isArabic) "شاشة المنبه - أبوتيكير" else "Écran d'alarme Apothicare",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    setSound(null, null)
                    enableVibration(false)
                    lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
                }
                nm.createNotificationChannel(chFs)
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return

        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == "android.intent.action.QUICKBOOT_POWERON"
        ) {
            restoreAlarmsAfterBoot(context)
            return
        }

        if (action == ACTION_MARK_TAKEN) {
            val alarmId = intent.getIntExtra("alarm_id", -1)
            if (alarmId >= 0) {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(alarmId)
            }
            return
        }

        if (action == ACTION_SNOOZE_10) {
            val alarmId = intent.getIntExtra("alarm_id", -1)
            if (alarmId >= 0) {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.cancel(alarmId)
            }
            val produit = intent.getStringExtra("produit") ?: "Médicament"
            val posologie = intent.getStringExtra("posologie") ?: ""
            val remainingDays = intent.getIntExtra("remaining_days", -1)
            val isArabic = intent.getBooleanExtra("is_arabic", false)
            val triggerAt = System.currentTimeMillis() + 10L * 60L * 1000L
            val cal = Calendar.getInstance().apply { timeInMillis = triggerAt }
            val snoozeTimeStr = String.format(
                "%02d:%02d",
                cal.get(Calendar.HOUR_OF_DAY),
                cal.get(Calendar.MINUTE)
            )
            val snoozeId = 950000 + ((System.currentTimeMillis() % 40000).toInt())
            scheduleExactAlarm(
                context = context,
                alarmId = snoozeId,
                triggerAtMillis = triggerAt,
                produit = produit,
                posologie = posologie,
                timeStr = snoozeTimeStr,
                remainingDays = remainingDays,
                isArabic = isArabic,
                repeatDaily = false,
                hour = cal.get(Calendar.HOUR_OF_DAY),
                minute = cal.get(Calendar.MINUTE),
            )
            return
        }

        if (action == ACTION_TRIGGER) {
            val alarmId = intent.getIntExtra("alarm_id", 100001)
            val produit = intent.getStringExtra("produit") ?: "Médicament"
            val posologie = intent.getStringExtra("posologie") ?: ""
            val timeStr = intent.getStringExtra("time_str") ?: ""
            val remainingDays = intent.getIntExtra("remaining_days", -1)
            val isArabic = intent.getBooleanExtra("is_arabic", false)
            val repeatDaily = intent.getBooleanExtra("repeat_daily", true)
            val hour = intent.getIntExtra("hour", 8)
            val minute = intent.getIntExtra("minute", 0)

            launchFullScreenAlarm(
                context = context,
                alarmId = alarmId,
                produit = produit,
                posologie = posologie,
                timeStr = timeStr,
                remainingDays = remainingDays,
                isArabic = isArabic,
                forceActivityNow = false,
            )

            // Reprogrammer automatiquement pour demain à la même heure
            if (repeatDaily) {
                val nextCal = Calendar.getInstance().apply {
                    add(Calendar.DAY_OF_YEAR, 1)
                    set(Calendar.HOUR_OF_DAY, hour)
                    set(Calendar.MINUTE, minute)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }
                scheduleExactAlarm(
                    context = context,
                    alarmId = alarmId,
                    triggerAtMillis = nextCal.timeInMillis,
                    produit = produit,
                    posologie = posologie,
                    timeStr = timeStr,
                    remainingDays = if (remainingDays > 0) remainingDays - 1 else remainingDays,
                    isArabic = isArabic,
                    repeatDaily = true,
                    hour = hour,
                    minute = minute,
                )
            }
        }
    }

    private fun restoreAlarmsAfterBoot(context: Context) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val now = Calendar.getInstance()
        for ((k, v) in prefs.all) {
            if (!k.startsWith("alarm_") || v !is String) continue
            try {
                val obj = JSONObject(v)
                val alarmId = obj.getInt("alarm_id")
                val hour = obj.optInt("hour", 8)
                val minute = obj.optInt("minute", 0)
                val cal = Calendar.getInstance().apply {
                    set(Calendar.HOUR_OF_DAY, hour)
                    set(Calendar.MINUTE, minute)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                    if (timeInMillis <= now.timeInMillis + 5000L) {
                        add(Calendar.DAY_OF_YEAR, 1)
                    }
                }
                scheduleExactAlarm(
                    context = context,
                    alarmId = alarmId,
                    triggerAtMillis = cal.timeInMillis,
                    produit = obj.optString("produit", "Médicament"),
                    posologie = obj.optString("posologie", ""),
                    timeStr = obj.optString("time_str", String.format("%02d:%02d", hour, minute)),
                    remainingDays = obj.optInt("remaining_days", -1),
                    isArabic = obj.optBoolean("is_arabic", false),
                    repeatDaily = true,
                    hour = hour,
                    minute = minute,
                )
            } catch (_: Exception) {}
        }
    }
}
