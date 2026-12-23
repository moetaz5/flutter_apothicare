package tn.medicacom.epharmacie

import android.Manifest
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.CalendarContract
import android.provider.Settings
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone

class MainActivity : FlutterActivity() {
    private val CHANNEL = "apothicare/calendar_sync"
    private val CALL_AUDIO_CHANNEL = "apothicare/call_audio"
    private val TREATMENT_ALARM_CHANNEL = "apothicare/treatment_alarm"
    private val REQ_CALENDAR_PERM = 4091
    private var pendingEvents: List<Map<String, Any?>>? = null
    private var pendingResult: MethodChannel.Result? = null
    private val calendarSyncLock = Any()

    private val toneHandler = Handler(Looper.getMainLooper())
    private var ringbackRunnable: Runnable? = null
    private var toneGenerator: ToneGenerator? = null
    private var fallbackRingtonePlayer: MediaPlayer? = null
    private var fallbackVibrator: Vibrator? = null
    private var isLockScreenCallActive = false

    private fun isCallLaunchIntent(intent: Intent?): Boolean {
        if (intent == null) return false
        val action = intent.action ?: ""
        return action.contains("ACTION_CALL_ACCEPT") ||
            action.contains("ACTION_CALL_INCOMING") ||
            intent.hasExtra("EXTRA_CALLKIT_CALL_DATA")
    }

    private fun didAppJustUpdate(): Boolean {
        return try {
            val pInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageInfo(packageName, 0)
            }
            val currentVersionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pInfo.versionCode.toLong()
            }
            val prefs = getSharedPreferences("apothicare_boot_prefs", Context.MODE_PRIVATE)
            val lastVersionCode = prefs.getLong("last_version_code", -1L)
            if (lastVersionCode != currentVersionCode) {
                prefs.edit().putLong("last_version_code", currentVersionCode).apply()
                lastVersionCode != -1L
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // Après une mise à jour (Play Store / APK), ne pas restaurer un savedInstanceState
        // obsolète de l'ancienne version qui peut figer FlutterActivity sur un écran blanc.
        val justUpdated = didAppJustUpdate()
        val effectiveSavedState = if (justUpdated) null else savedInstanceState
        super.onCreate(effectiveSavedState)

        // Évite l'empilement d'une seconde activité blanche lors du clic "Ouvrir" sur Play Store
        if (!isTaskRoot &&
            !isCallLaunchIntent(intent) &&
            intent?.action == Intent.ACTION_MAIN &&
            intent?.hasCategory(Intent.CATEGORY_LAUNCHER) == true
        ) {
            finish()
            return
        }

        if (isCallLaunchIntent(intent)) {
            applyLockScreenCallMode(true)
        } else {
            applyLockScreenCallMode(false)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (isCallLaunchIntent(intent)) {
            applyLockScreenCallMode(true)
        }
    }

    private fun applyLockScreenCallMode(enabled: Boolean) {
        val wasActive = isLockScreenCallActive
        isLockScreenCallActive = enabled
        runOnUiThread {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                setShowWhenLocked(enabled)
                setTurnScreenOn(enabled)
            }
            if (enabled) {
                window.addFlags(
                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                        WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                )
            } else {
                window.clearFlags(
                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                        WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                )
                if (wasActive) {
                    val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                    if (km?.isKeyguardLocked == true) {
                        moveTaskToBack(true)
                    }
                }
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "syncGardes" -> {
                        @Suppress("UNCHECKED_CAST")
                        val events = call.argument<List<Map<String, Any?>>>("events") ?: emptyList()
                        if (hasCalendarPermission()) {
                            Thread {
                                val res = performCalendarSync(events)
                                runOnUiThread { result.success(res) }
                            }.start()
                        } else {
                            pendingEvents = events
                            pendingResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(
                                    Manifest.permission.READ_CALENDAR,
                                    Manifest.permission.WRITE_CALENDAR
                                ),
                                REQ_CALENDAR_PERM
                            )
                        }
                    }
                    "openNativeCalendar" -> {
                        val timeMs = (call.argument<Number>("timeMs"))?.toLong() ?: System.currentTimeMillis()
                        try {
                            val builder: Uri.Builder = CalendarContract.CONTENT_URI.buildUpon()
                            builder.appendPath("time")
                            ContentUris.appendId(builder, timeMs)
                            val intent = Intent(Intent.ACTION_VIEW).setData(builder.build())
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CALL_AUDIO_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startOutgoingRingback" -> {
                        val speaker = call.argument<Boolean>("speaker") ?: false
                        startOutgoingRingback(speaker)
                        result.success(true)
                    }
                    "startIncomingRingtone" -> {
                        startIncomingRingtoneFallback()
                        result.success(true)
                    }
                    "stopCallTones" -> {
                        stopCallTones()
                        result.success(true)
                    }
                    "setLockScreenCallMode" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        applyLockScreenCallMode(enabled)
                        result.success(true)
                    }
                    "canUseFullScreenIntent" -> {
                        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            nm.canUseFullScreenIntent()
                        } else {
                            true
                        }
                        result.success(granted)
                    }
                    "requestFullScreenIntent" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            try {
                                val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(intent)
                            } catch (_: Exception) {}
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TREATMENT_ALARM_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scheduleAlarm" -> {
                        val alarmId = (call.argument<Number>("alarmId"))?.toInt() ?: 100001
                        val triggerAtMillis = (call.argument<Number>("triggerAtMillis"))?.toLong()
                            ?: System.currentTimeMillis()
                        val produit = call.argument<String>("produit") ?: "Médicament"
                        val posologie = call.argument<String>("posologie") ?: ""
                        val timeStr = call.argument<String>("timeStr") ?: ""
                        val remainingDays = (call.argument<Number>("remainingDays"))?.toInt() ?: -1
                        val isArabic = call.argument<Boolean>("isArabic") ?: false
                        val repeatDaily = call.argument<Boolean>("repeatDaily") ?: true
                        val hour = (call.argument<Number>("hour"))?.toInt() ?: 8
                        val minute = (call.argument<Number>("minute"))?.toInt() ?: 0
                        TreatmentAlarmReceiver.scheduleExactAlarm(
                            context = this,
                            alarmId = alarmId,
                            triggerAtMillis = triggerAtMillis,
                            produit = produit,
                            posologie = posologie,
                            timeStr = timeStr,
                            remainingDays = remainingDays,
                            isArabic = isArabic,
                            repeatDaily = repeatDaily,
                            hour = hour,
                            minute = minute,
                        )
                        result.success(true)
                    }
                    "cancelAlarm" -> {
                        val alarmId = (call.argument<Number>("alarmId"))?.toInt() ?: -1
                        if (alarmId >= 0) {
                            TreatmentAlarmReceiver.cancelAlarm(this, alarmId)
                        }
                        result.success(true)
                    }
                    "cancelAllAlarms" -> {
                        TreatmentAlarmReceiver.cancelAllAlarms(this)
                        result.success(true)
                    }
                    "showTestFullScreenAlarm" -> {
                        val produit = call.argument<String>("produit") ?: "Médicament"
                        val posologie = call.argument<String>("posologie") ?: ""
                        val timeStr = call.argument<String>("timeStr") ?: ""
                        val remainingDays = (call.argument<Number>("remainingDays"))?.toInt() ?: -1
                        val isArabic = call.argument<Boolean>("isArabic") ?: false
                        TreatmentAlarmReceiver.launchFullScreenAlarm(
                            context = this,
                            alarmId = 999001,
                            produit = produit,
                            posologie = posologie,
                            timeStr = timeStr,
                            remainingDays = remainingDays,
                            isArabic = isArabic,
                            forceActivityNow = true,
                        )
                        result.success(true)
                    }
                    "canUseFullScreenIntent" -> {
                        val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            nm.canUseFullScreenIntent()
                        } else {
                            true
                        }
                        result.success(granted)
                    }
                    "requestFullScreenIntent" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                            try {
                                val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                                    data = Uri.parse("package:$packageName")
                                }
                                startActivity(intent)
                            } catch (_: Exception) {}
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun startOutgoingRingback(speaker: Boolean) {
        stopCallTones()
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            val useVoiceCall = !speaker && am != null && am.getStreamVolume(AudioManager.STREAM_VOICE_CALL) > 0
            val stream = if (useVoiceCall) AudioManager.STREAM_VOICE_CALL else AudioManager.STREAM_MUSIC
            toneGenerator = ToneGenerator(stream, 72)
            val runnable = object : Runnable {
                override fun run() {
                    try {
                        toneGenerator?.startTone(ToneGenerator.TONE_SUP_RINGTONE, 1000)
                    } catch (_: Exception) {}
                    if (ringbackRunnable === this) {
                        toneHandler.postDelayed(this, 3200L)
                    }
                }
            }
            ringbackRunnable = runnable
            toneHandler.post(runnable)
        } catch (_: Exception) {}
    }

    private fun startIncomingRingtoneFallback() {
        stopCallTones()
        try {
            val am = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            val ringerMode = am?.ringerMode ?: AudioManager.RINGER_MODE_NORMAL
            if (ringerMode == AudioManager.RINGER_MODE_SILENT) return

            if (ringerMode == AudioManager.RINGER_MODE_NORMAL) {
                val resId = resources.getIdentifier("ringtone_default", "raw", packageName)
                if (resId != 0) {
                    val uri = Uri.parse("android.resource://$packageName/$resId")
                    val mp = MediaPlayer().apply {
                        setAudioAttributes(
                            AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                .build()
                        )
                        setDataSource(this@MainActivity, uri)
                        isLooping = true
                        prepare()
                        start()
                    }
                    fallbackRingtonePlayer = mp
                }
            }

            val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
            fallbackVibrator = vib
            val pattern = longArrayOf(0L, 900L, 900L)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vib?.vibrate(VibrationEffect.createWaveform(pattern, 0))
            } else {
                @Suppress("DEPRECATION")
                vib?.vibrate(pattern, 0)
            }
        } catch (_: Exception) {}
    }

    private fun stopCallTones() {
        ringbackRunnable?.let { toneHandler.removeCallbacks(it) }
        ringbackRunnable = null
        try {
            toneGenerator?.stopTone()
            toneGenerator?.release()
        } catch (_: Exception) {}
        toneGenerator = null
        try {
            fallbackRingtonePlayer?.stop()
            fallbackRingtonePlayer?.release()
        } catch (_: Exception) {}
        fallbackRingtonePlayer = null
        try {
            fallbackVibrator?.cancel()
        } catch (_: Exception) {}
        fallbackVibrator = null
    }

    override fun onDestroy() {
        stopCallTones()
        super.onDestroy()
    }

    private fun hasCalendarPermission(): Boolean {
        val read = ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CALENDAR)
        val write = ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_CALENDAR)
        return read == PackageManager.PERMISSION_GRANTED && write == PackageManager.PERMISSION_GRANTED
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_CALENDAR_PERM) {
            val resCallback = pendingResult
            val events = pendingEvents
            pendingResult = null
            pendingEvents = null

            if (resCallback != null) {
                if (hasCalendarPermission() && events != null) {
                    Thread {
                        val res = performCalendarSync(events)
                        runOnUiThread { resCallback.success(res) }
                    }.start()
                } else {
                    resCallback.success(
                        mapOf(
                            "success" to false,
                            "reason" to "permission_denied",
                            "synced" to 0
                        )
                    )
                }
            }
        }
    }

    private data class TargetCalendar(
        val id: Long,
        val accountName: String,
        val ownerAccount: String,
        val displayName: String,
        val isGoogle: Boolean
    )

    private fun isSystemReadOnlyGroupCalendar(ownerAccount: String, displayName: String): Boolean {
        val ownerLower = ownerAccount.lowercase()
        val nameLower = displayName.lowercase()
        return ownerLower.contains("#holiday") ||
                ownerLower.contains("#contacts") ||
                ownerLower.contains("group.v.calendar.google.com") ||
                ownerLower.contains("#weather") ||
                ownerLower.contains("# lunar") ||
                nameLower.contains("holidays") ||
                nameLower.contains("jours fériés") ||
                nameLower.contains("birthdays") ||
                nameLower.contains("anniversaires")
    }

    private fun findTargetCalendars(): List<TargetCalendar> {
        val projection = arrayOf(
            CalendarContract.Calendars._ID,
            CalendarContract.Calendars.ACCOUNT_NAME,
            CalendarContract.Calendars.ACCOUNT_TYPE,
            CalendarContract.Calendars.OWNER_ACCOUNT,
            CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
            CalendarContract.Calendars.IS_PRIMARY,
            CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL,
            CalendarContract.Calendars.VISIBLE
        )

        val googleOwnerMatch = mutableListOf<TargetCalendar>()
        val googleOtherWritable = mutableListOf<TargetCalendar>()
        val fallbackWritable = mutableListOf<TargetCalendar>()

        try {
            contentResolver.query(
                CalendarContract.Calendars.CONTENT_URI,
                projection,
                null,
                null,
                null
            )?.use { cursor ->
                val idIdx = cursor.getColumnIndex(CalendarContract.Calendars._ID)
                val accNameIdx = cursor.getColumnIndex(CalendarContract.Calendars.ACCOUNT_NAME)
                val accTypeIdx = cursor.getColumnIndex(CalendarContract.Calendars.ACCOUNT_TYPE)
                val ownerIdx = cursor.getColumnIndex(CalendarContract.Calendars.OWNER_ACCOUNT)
                val dispIdx = cursor.getColumnIndex(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME)
                val primaryIdx = cursor.getColumnIndex(CalendarContract.Calendars.IS_PRIMARY)
                val accessIdx = cursor.getColumnIndex(CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL)

                while (cursor.moveToNext()) {
                    val calId = if (idIdx >= 0) cursor.getLong(idIdx) else continue
                    val accName = if (accNameIdx >= 0) (cursor.getString(accNameIdx) ?: "") else ""
                    val accType = if (accTypeIdx >= 0) (cursor.getString(accTypeIdx) ?: "") else ""
                    val ownerAcc = if (ownerIdx >= 0) (cursor.getString(ownerIdx) ?: "") else ""
                    val dispName = if (dispIdx >= 0) (cursor.getString(dispIdx) ?: "") else ""
                    val isPrimary = if (primaryIdx >= 0) cursor.getInt(primaryIdx) == 1 else false
                    val access = if (accessIdx >= 0) cursor.getInt(accessIdx) else 0

                    if (isSystemReadOnlyGroupCalendar(ownerAcc, dispName)) {
                        // Nettoyer d'éventuels événements insérés par erreur dans Holidays/Birthdays
                        cleanupWrongCalendarEvents(calId)
                        continue
                    }

                    if (access >= CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR) {
                        val isGoogle = accType.contains("com.google", ignoreCase = true)
                        val candidate = TargetCalendar(calId, accName, ownerAcc, dispName, isGoogle)

                        // S'assurer que le calendrier utilisateur est visible dans Google Calendar
                        try {
                            val visValues = ContentValues().apply {
                                put(CalendarContract.Calendars.VISIBLE, 1)
                                put(CalendarContract.Calendars.SYNC_EVENTS, 1)
                            }
                            val calUri = ContentUris.withAppendedId(CalendarContract.Calendars.CONTENT_URI, calId)
                            contentResolver.update(calUri, visValues, null, null)
                        } catch (_: Exception) {}

                        if (isGoogle && (isPrimary || (accName.isNotEmpty() && accName.equals(ownerAcc, ignoreCase = true)))) {
                            googleOwnerMatch.add(candidate)
                        } else if (isGoogle) {
                            googleOtherWritable.add(candidate)
                        } else {
                            fallbackWritable.add(candidate)
                        }
                    }
                }
            }
        } catch (_: Exception) {}

        if (googleOwnerMatch.isNotEmpty()) return googleOwnerMatch
        if (googleOtherWritable.isNotEmpty()) return googleOtherWritable
        if (fallbackWritable.isNotEmpty()) return fallbackWritable

        val createdLocal = ensureLocalApothicareCalendar()
        return if (createdLocal != null) listOf(createdLocal) else emptyList()
    }

    private fun ensureLocalApothicareCalendar(): TargetCalendar? {
        try {
            val accName = "Apothicare"
            val accType = CalendarContract.ACCOUNT_TYPE_LOCAL
            val ownerAcc = "gardes@apothicare.tn"
            val dispName = "Gardes Apothicare"

            val syncUri = CalendarContract.Calendars.CONTENT_URI.buildUpon()
                .appendQueryParameter(CalendarContract.CALLER_IS_SYNCADAPTER, "true")
                .appendQueryParameter(CalendarContract.Calendars.ACCOUNT_NAME, accName)
                .appendQueryParameter(CalendarContract.Calendars.ACCOUNT_TYPE, accType)
                .build()

            val values = ContentValues().apply {
                put(CalendarContract.Calendars.ACCOUNT_NAME, accName)
                put(CalendarContract.Calendars.ACCOUNT_TYPE, accType)
                put(CalendarContract.Calendars.NAME, dispName)
                put(CalendarContract.Calendars.CALENDAR_DISPLAY_NAME, dispName)
                put(CalendarContract.Calendars.CALENDAR_COLOR, 0xFF71A246.toInt())
                put(CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL, CalendarContract.Calendars.CAL_ACCESS_OWNER)
                put(CalendarContract.Calendars.OWNER_ACCOUNT, ownerAcc)
                put(CalendarContract.Calendars.VISIBLE, 1)
                put(CalendarContract.Calendars.SYNC_EVENTS, 1)
                put(CalendarContract.Calendars.CALENDAR_TIME_ZONE, TimeZone.getDefault().id)
            }

            val inserted = contentResolver.insert(syncUri, values)
            val newId = inserted?.lastPathSegment?.toLongOrNull()
            if (newId != null) {
                return TargetCalendar(newId, accName, ownerAcc, dispName, false)
            }
        } catch (_: Exception) {}
        return null
    }

    private fun cleanupWrongCalendarEvents(calendarId: Long) {
        try {
            val where = "${CalendarContract.Events.CALENDAR_ID} = ? AND ${CalendarContract.Events.DESCRIPTION} LIKE ?"
            val args = arrayOf(calendarId.toString(), "%[APOTHICARE-UID:%")
            contentResolver.delete(CalendarContract.Events.CONTENT_URI, where, args)
        } catch (_: Exception) {}
    }

    private fun deleteAllApothicareEvents() {
        val projection = arrayOf(CalendarContract.Events._ID)
        val selection = "(" +
            "${CalendarContract.Events.DESCRIPTION} LIKE ? OR " +
            "${CalendarContract.Events.TITLE} = ? OR " +
            "(${CalendarContract.Events.TITLE} LIKE ? AND ${CalendarContract.Events.TITLE} LIKE ?)" +
            ")"
        val selectionArgs = arrayOf(
            "%[APOTHICARE-UID:%",
            "Semaine de Garde - Apothicare",
            "Garde Jour Férié%",
            "%- Apothicare%"
        )

        val idsToDelete = mutableListOf<Long>()
        try {
            contentResolver.query(
                CalendarContract.Events.CONTENT_URI,
                projection,
                selection,
                selectionArgs,
                null
            )?.use { cursor ->
                while (cursor.moveToNext()) {
                    idsToDelete.add(cursor.getLong(0))
                }
            }
        } catch (_: Exception) {}

        for (eventId in idsToDelete) {
            try {
                val deleteUri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, eventId)
                contentResolver.delete(deleteUri, null, null)
            } catch (_: Exception) {}
        }
    }

    private fun performCalendarSync(events: List<Map<String, Any?>>): Map<String, Any?> {
        synchronized(calendarSyncLock) {
            val targetCalendars = findTargetCalendars()
            if (targetCalendars.isEmpty()) {
                return mapOf(
                    "success" to false,
                    "reason" to "no_calendar_found",
                    "synced" to 0
                )
            }

            // Toujours supprimer tous les événements Apothicare existants avant d'insérer les nouveaux
            deleteAllApothicareEvents()

            // Insérer uniquement dans le calendrier principal pour éviter les doublons multi-comptes
            val primaryCal = targetCalendars.first()
            var syncedCount = 0

            for (ev in events) {
                try {
                    val uid = (ev["uid"] as? String) ?: continue
                    val title = (ev["title"] as? String) ?: "Garde Pharmacie"
                    val description = (ev["description"] as? String) ?: ""
                    val location = (ev["location"] as? String) ?: ""
                    val startMs = (ev["startMs"] as? Number)?.toLong() ?: continue
                    val endMs = (ev["endMs"] as? Number)?.toLong() ?: continue
                    val isFerie = (ev["isFerie"] as? Boolean) ?: false

                    val uidMarker = "[APOTHICARE-UID:$uid]"
                    val fullDescription = if (description.contains(uidMarker)) {
                        description
                    } else {
                        "$description\n$uidMarker".trim()
                    }

                    val eventColor = if (isFerie) 0xFFD3783B.toInt() else 0xFF71A246.toInt()

                    val values = ContentValues().apply {
                        put(CalendarContract.Events.CALENDAR_ID, primaryCal.id)
                        put(CalendarContract.Events.TITLE, title)
                        put(CalendarContract.Events.DESCRIPTION, fullDescription)
                        put(CalendarContract.Events.EVENT_LOCATION, location)
                        put(CalendarContract.Events.DTSTART, startMs)
                        put(CalendarContract.Events.DTEND, endMs)
                        put(CalendarContract.Events.ALL_DAY, 1)
                        put(CalendarContract.Events.EVENT_TIMEZONE, TimeZone.getTimeZone("UTC").id)
                        put(CalendarContract.Events.STATUS, CalendarContract.Events.STATUS_CONFIRMED)
                        put(CalendarContract.Events.AVAILABILITY, CalendarContract.Events.AVAILABILITY_BUSY)
                        put(CalendarContract.Events.EVENT_COLOR, eventColor)
                        put(CalendarContract.Events.HAS_ALARM, 1)
                    }

                    val insertedUri = contentResolver.insert(CalendarContract.Events.CONTENT_URI, values)
                    val eventId = insertedUri?.lastPathSegment?.toLongOrNull()
                    if (eventId != null) {
                        syncedCount++
                        try {
                            val reminderValues = ContentValues().apply {
                                put(CalendarContract.Reminders.EVENT_ID, eventId)
                                put(CalendarContract.Reminders.MINUTES, 9 * 60)
                                put(CalendarContract.Reminders.METHOD, CalendarContract.Reminders.METHOD_ALERT)
                            }
                            contentResolver.insert(CalendarContract.Reminders.CONTENT_URI, reminderValues)
                        } catch (_: Exception) {}
                    }
                } catch (_: Exception) {}
            }

            try {
                contentResolver.notifyChange(CalendarContract.Events.CONTENT_URI, null)
            } catch (_: Exception) {}

            return mapOf(
                "success" to true,
                "synced" to syncedCount,
                "accountName" to (if (primaryCal.ownerAccount.isNotEmpty()) primaryCal.ownerAccount else primaryCal.accountName),
                "isGoogle" to primaryCal.isGoogle
            )
        }
    }
}
