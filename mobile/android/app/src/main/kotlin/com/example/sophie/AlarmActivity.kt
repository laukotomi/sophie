package com.example.sophie

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

class AlarmActivity : Activity() {
    private var alarmId: Int = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        configureWindow()
        renderAlarm(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        renderAlarm(intent)
    }

    private fun configureWindow() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    private fun renderAlarm(intent: Intent) {
        alarmId = intent.getIntExtra("alarmId", 0)

        val title = TextView(this).apply {
            text = intent.getStringExtra("alarmTitle") ?: getString(R.string.app_name)
            setTextColor(Color.WHITE)
            textSize = 28f
            gravity = Gravity.CENTER
        }
        val body = TextView(this).apply {
            text = intent.getStringExtra("alarmBody") ?: ""
            setTextColor(Color.WHITE)
            textSize = 20f
            gravity = Gravity.CENTER
        }
        val stopButton = Button(this).apply {
            text = intent.getStringExtra("alarmStopLabel") ?: "Stop alarm"
            setOnClickListener {
                stopAlarm()
                finishAndRemoveTask()
            }
        }

        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(32, 32, 32, 32)
            setBackgroundColor(Color.rgb(24, 24, 27))
            addView(title, centeredLayoutParams())
            addView(body, centeredLayoutParams())
            addView(stopButton, centeredLayoutParams())
        }

        setContentView(layout)
    }

    private fun centeredLayoutParams(): LinearLayout.LayoutParams {
        return LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT,
            LinearLayout.LayoutParams.WRAP_CONTENT,
        ).apply {
            gravity = Gravity.CENTER
            setMargins(0, 12, 0, 12)
        }
    }

    private fun stopAlarm() {
        if (alarmId == 0) return

        sendBroadcast(
            Intent("com.gdelataillade.alarm.ACTION_STOP").apply {
                setClassName(
                    packageName,
                    "com.gdelataillade.alarm.alarm.AlarmReceiver",
                )
                putExtra("id", alarmId)
            },
        )
    }
}
