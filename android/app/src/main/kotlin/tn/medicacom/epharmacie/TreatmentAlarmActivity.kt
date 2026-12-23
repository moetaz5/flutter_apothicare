package tn.medicacom.epharmacie

import android.app.Activity
import android.app.KeyguardManager
import android.app.NotificationManager
import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.view.animation.AlphaAnimation
import android.view.animation.Animation
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView

class TreatmentAlarmActivity : Activity() {
    private var mediaPlayer: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private val handler = Handler(Looper.getMainLooper())
    private var autoStopRunnable: Runnable? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        volumeControlStream = AudioManager.STREAM_ALARM

        // Afficher en plein écran par-dessus l'écran de verrouillage et allumer l'écran
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
        @Suppress("DEPRECATION")
        window.addFlags(
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
                WindowManager.LayoutParams.FLAG_ALLOW_LOCK_WHILE_SCREEN_ON
        )

        val alarmId = intent.getIntExtra("alarm_id", 999001)
        // Dès que l'écran plein écran s'affiche, retirer la bannière de notification en haut
        // pour n'afficher que le mode plein écran proprement.
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(alarmId)
        } catch (_: Exception) {}
        val produit = intent.getStringExtra("produit") ?: "Médicament"
        val posologie = intent.getStringExtra("posologie") ?: ""
        val timeStr = intent.getStringExtra("time_str") ?: ""
        val remainingDays = intent.getIntExtra("remaining_days", -1)
        val isArabic = intent.getBooleanExtra("is_arabic", false)
        val playAudio = intent.getBooleanExtra("play_audio", true)

        setContentView(
            buildFullScreenUi(
                alarmId = alarmId,
                produit = produit,
                posologie = posologie,
                timeStr = timeStr,
                remainingDays = remainingDays,
                isArabic = isArabic,
            )
        )

        if (playAudio) {
            playAlarmOnceFor8Seconds()
        }
    }

    private fun dp(value: Int): Int =
        TypedValue.applyDimension(
            TypedValue.COMPLEX_UNIT_DIP,
            value.toFloat(),
            resources.displayMetrics
        ).toInt()

    private fun buildFullScreenUi(
        alarmId: Int,
        produit: String,
        posologie: String,
        timeStr: String,
        remainingDays: Int,
        isArabic: Boolean,
    ): View {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(24), dp(48), dp(24), dp(56))
            layoutDirection = if (isArabic) View.LAYOUT_DIRECTION_RTL else View.LAYOUT_DIRECTION_LTR
            background = GradientDrawable(
                GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(
                    Color.parseColor("#0F2918"),
                    Color.parseColor("#1B4326"),
                    Color.parseColor("#112B1A"),
                )
            )
        }

        // Respecter exactement les marges système (barre de statut + barre de navigation en bas sur Android 14/15/16)
        root.setOnApplyWindowInsetsListener { v, insets ->
            val topInset: Int
            val bottomInset: Int
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val sysBars = insets.getInsets(WindowInsets.Type.systemBars())
                topInset = sysBars.top
                bottomInset = sysBars.bottom
            } else {
                @Suppress("DEPRECATION")
                topInset = insets.systemWindowInsetTop
                @Suppress("DEPRECATION")
                bottomInset = insets.systemWindowInsetBottom
            }
            v.setPadding(
                dp(24),
                topInset + dp(20),
                dp(24),
                bottomInset + dp(28)
            )
            insets
        }

        // Badge Apothicare en haut
        val badge = TextView(this).apply {
            text = if (isArabic) "⏰ منبه أبوتيكير" else "⏰ ALARME APOTHICARE"
            setTextColor(Color.parseColor("#DCFCE7"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
            typeface = Typeface.DEFAULT_BOLD
            letterSpacing = 0.08f
            setPadding(dp(18), dp(8), dp(18), dp(8))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#3371A246"))
                cornerRadius = dp(30).toFloat()
                setStroke(dp(1), Color.parseColor("#86EFAC"))
            }
        }
        root.addView(
            badge,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(20) }
        )

        // Logo Apothicare dans un halo lumineux animé
        val haloContainer = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(96), dp(96)).apply {
                bottomMargin = dp(16)
            }
        }
        val outerRing = View(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.parseColor("#2671A246"))
                setStroke(dp(1), Color.parseColor("#5586EFAC"))
            }
            startAnimation(
                AlphaAnimation(0.45f, 1.0f).apply {
                    duration = 900
                    repeatMode = Animation.REVERSE
                    repeatCount = Animation.INFINITE
                }
            )
        }
        haloContainer.addView(
            outerRing,
            FrameLayout.LayoutParams(dp(96), dp(96), Gravity.CENTER)
        )
        val innerCircle = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.WHITE)
            }
            elevation = dp(6).toFloat()
        }
        val logoView = ImageView(this).apply {
            setImageResource(R.mipmap.launcher_icon)
            scaleType = ImageView.ScaleType.CENTER_CROP
        }
        innerCircle.addView(
            logoView,
            FrameLayout.LayoutParams(dp(56), dp(56), Gravity.CENTER)
        )
        haloContainer.addView(
            innerCircle,
            FrameLayout.LayoutParams(dp(70), dp(70), Gravity.CENTER)
        )
        root.addView(haloContainer)

        // Heure en grand
        val timeView = TextView(this).apply {
            text = if (timeStr.isNotEmpty()) timeStr else "08:00"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 54f)
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            gravity = Gravity.CENTER
        }
        root.addView(
            timeView,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(4) }
        )

        // Sous-titre
        val subtitle = TextView(this).apply {
            text = if (isArabic) "حان موعد تناول دوائك" else "Il est l'heure de prendre votre traitement"
            setTextColor(Color.parseColor("#BBF7D0"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
        }
        root.addView(
            subtitle,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(24) }
        )

        // Carte élégante du médicament
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(20), dp(22), dp(20), dp(22))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#24FFFFFF"))
                cornerRadius = dp(24).toFloat()
                setStroke(dp(1), Color.parseColor("#4DFFFFFF"))
            }
        }

        val medLabel = TextView(this).apply {
            text = if (isArabic) "💊 العلاج" else "💊 TRAITEMENT"
            setTextColor(Color.parseColor("#86EFAC"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f)
            typeface = Typeface.DEFAULT_BOLD
            letterSpacing = 0.08f
            gravity = Gravity.CENTER
        }
        card.addView(medLabel)

        val medName = TextView(this).apply {
            text = produit
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 21f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(0, dp(8), 0, dp(14))
        }
        card.addView(medName)

        // Badges Posologie + Jours restants côte à côte
        val cleanPoso = posologie.trim()
        val hasPoso = cleanPoso.isNotEmpty() && cleanPoso != "-"
        val hasRem = remainingDays > 0
        if (hasPoso || hasRem) {
            val pillsRow = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER
            }
            fun makePill(label: String): TextView = TextView(this).apply {
                text = label
                setTextColor(Color.parseColor("#ECFDF5"))
                setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f)
                typeface = Typeface.DEFAULT_BOLD
                setPadding(dp(12), dp(6), dp(12), dp(6))
                background = GradientDrawable().apply {
                    setColor(Color.parseColor("#3371A246"))
                    cornerRadius = dp(20).toFloat()
                    setStroke(dp(1), Color.parseColor("#6686EFAC"))
                }
            }
            if (hasPoso) {
                val p = makePill(
                    if (isArabic) "الجرعة : $cleanPoso / يوم" else "Posologie : $cleanPoso / jour"
                )
                pillsRow.addView(
                    p,
                    LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    ).apply {
                        if (hasRem) marginEnd = dp(8)
                    }
                )
            }
            if (hasRem) {
                val r = makePill(
                    if (isArabic) "متبقي $remainingDays أيام" else "$remainingDays j restants"
                )
                pillsRow.addView(
                    r,
                    LinearLayout.LayoutParams(
                        LinearLayout.LayoutParams.WRAP_CONTENT,
                        LinearLayout.LayoutParams.WRAP_CONTENT
                    )
                )
            }
            card.addView(pillsRow)
        }

        root.addView(
            card,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )

        // Spacer flexible
        val spacer = View(this)
        root.addView(
            spacer,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        )

        // Bouton principal : Pris ✓
        val takenBtn = TextView(this).apply {
            text = if (isArabic) "✓   تم التناول" else "✓   Pris"
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(20), dp(16), dp(20), dp(16))
            elevation = dp(4).toFloat()
            background = GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(
                    Color.parseColor("#71A246"),
                    Color.parseColor("#558332"),
                )
            ).apply {
                cornerRadius = dp(18).toFloat()
            }
            setOnClickListener {
                dismissAlarm(alarmId)
            }
        }
        root.addView(
            takenBtn,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            ).apply { bottomMargin = dp(14) }
        )

        // Bouton secondaire : Rappeler dans 10 min
        val snoozeBtn = TextView(this).apply {
            text = if (isArabic) "⏱   تذكير بعد 10 دقائق" else "⏱   Rappeler dans 10 min"
            setTextColor(Color.parseColor("#FEF3C7"))
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 15.5f)
            typeface = Typeface.DEFAULT_BOLD
            gravity = Gravity.CENTER
            setPadding(dp(20), dp(15), dp(20), dp(15))
            background = GradientDrawable().apply {
                setColor(Color.parseColor("#38F59E0B"))
                cornerRadius = dp(18).toFloat()
                setStroke(dp(1), Color.parseColor("#FBBF24"))
            }
            setOnClickListener {
                val triggerAt = System.currentTimeMillis() + 10L * 60L * 1000L
                val cal = java.util.Calendar.getInstance().apply { timeInMillis = triggerAt }
                val snoozeTimeStr = String.format(
                    "%02d:%02d",
                    cal.get(java.util.Calendar.HOUR_OF_DAY),
                    cal.get(java.util.Calendar.MINUTE)
                )
                val snoozeId = 950000 + ((System.currentTimeMillis() % 40000).toInt())
                TreatmentAlarmReceiver.scheduleExactAlarm(
                    context = this@TreatmentAlarmActivity,
                    alarmId = snoozeId,
                    triggerAtMillis = triggerAt,
                    produit = produit,
                    posologie = posologie,
                    timeStr = snoozeTimeStr,
                    remainingDays = remainingDays,
                    isArabic = isArabic,
                    repeatDaily = false,
                    hour = cal.get(java.util.Calendar.HOUR_OF_DAY),
                    minute = cal.get(java.util.Calendar.MINUTE),
                )
                dismissAlarm(alarmId)
            }
        }
        root.addView(
            snoozeBtn,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.WRAP_CONTENT
            )
        )

        return root
    }

    private fun playAlarmOnceFor8Seconds() {
        stopAlarmMedia()
        try {
            val mp = MediaPlayer()
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            val afd = resources.openRawResourceFd(R.raw.apothicare_alarm)
            if (afd != null) {
                mp.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
                afd.close()
                mp.isLooping = true
                mp.prepare()
                mp.start()
                mediaPlayer = mp
            }
        } catch (_: Exception) {}

        // Vibration synchronisée pendant les 8 secondes
        try {
            val vib = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
            vibrator = vib
            val pattern = longArrayOf(0, 500, 400, 500, 400, 500, 400, 500, 400, 500, 400, 500, 400, 500, 400, 500)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vib?.vibrate(VibrationEffect.createWaveform(pattern, -1))
            } else {
                @Suppress("DEPRECATION")
                vib?.vibrate(pattern, -1)
            }
        } catch (_: Exception) {}

        // Arrêt strict à exactement 8 secondes (sonne une seule fois pendant 8 secondes)
        val stopTask = Runnable { stopAlarmMedia() }
        autoStopRunnable = stopTask
        handler.postDelayed(stopTask, 8000L)
    }

    private fun stopAlarmMedia() {
        autoStopRunnable?.let { handler.removeCallbacks(it) }
        autoStopRunnable = null
        try {
            mediaPlayer?.stop()
        } catch (_: Exception) {}
        try {
            mediaPlayer?.release()
        } catch (_: Exception) {}
        mediaPlayer = null
        try {
            vibrator?.cancel()
        } catch (_: Exception) {}
        vibrator = null
    }

    private fun dismissAlarm(alarmId: Int) {
        stopAlarmMedia()
        try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(alarmId)
        } catch (_: Exception) {}
        finish()
    }

    override fun onDestroy() {
        stopAlarmMedia()
        super.onDestroy()
    }
}
