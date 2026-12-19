package com.example.cadence

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Bundle
import android.view.Gravity
import android.view.Window
import android.view.WindowManager
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import es.antonborri.home_widget.HomeWidgetPlugin
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class JournalQuickEntryActivity : Activity() {
    private lateinit var entryInput: EditText
    private var language = "en"

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestWindowFeature(Window.FEATURE_NO_TITLE)

        val widgetPreferences = HomeWidgetPlugin.getData(this)
        language = widgetPreferences.getString("widget_language", "en") ?: "en"
        val currentEntry = widgetPreferences.getString("journal_content", "").orEmpty()

        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(18), dp(20), dp(20))
            background = roundedBackground(
                intArrayOf(Color.rgb(231, 248, 241), Color.rgb(231, 248, 247)),
                Color.rgb(189, 233, 216),
                22,
            )
        }

        card.addView(
            TextView(this).apply {
                text = localized("Daily journal", "Günlük")
                setTextColor(Color.rgb(22, 67, 59))
                textSize = 20f
                setTypeface(typeface, Typeface.BOLD)
            },
        )
        card.addView(
            TextView(this).apply {
                text = localized("Write your thoughts for today", "Bugün için düşüncelerini yaz")
                setTextColor(Color.rgb(83, 120, 111))
                textSize = 13f
                setPadding(0, dp(4), 0, dp(14))
            },
        )

        entryInput = EditText(this).apply {
            setText(currentEntry)
            hint = localized("Write what happened today...", "Bugün neler olduğunu yaz...")
            setTextColor(Color.rgb(36, 75, 67))
            setHintTextColor(Color.rgb(120, 148, 139))
            textSize = 15f
            gravity = Gravity.TOP or Gravity.START
            minLines = 3
            maxLines = 5
            setPadding(dp(12), dp(12), dp(12), dp(12))
            background = roundedBackground(
                intArrayOf(Color.WHITE, Color.WHITE),
                Color.rgb(189, 233, 216),
                14,
            )
        }
        card.addView(
            entryInput,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                dp(124),
            ),
        )

        val actions = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END or Gravity.CENTER_VERTICAL
            setPadding(0, dp(14), 0, 0)
        }
        val cancelButton = Button(this).apply {
            text = localized("Cancel", "İptal")
            isAllCaps = false
            setTextColor(Color.rgb(22, 67, 59))
            setOnClickListener { finish() }
        }
        actions.addView(cancelButton)
        val saveButton = Button(this).apply {
            text = localized("Save", "Kaydet")
            isAllCaps = false
            setTextColor(Color.WHITE)
            background = roundedBackground(
                intArrayOf(Color.rgb(16, 185, 129), Color.rgb(20, 184, 166)),
                Color.TRANSPARENT,
                16,
            )
            setPadding(dp(18), dp(2), dp(18), dp(2))
            setOnClickListener { saveEntry() }
        }
        actions.addView(
            saveButton,
            LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT,
                dp(48),
            ).apply { marginStart = dp(8) },
        )
        card.addView(actions)

        val scrollView = ScrollView(this).apply {
            isFillViewport = true
            setPadding(dp(12), dp(12), dp(12), dp(12))
            addView(card)
        }
        setContentView(scrollView)
        window?.apply {
            setBackgroundDrawableResource(android.R.color.transparent)
            addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
            setDimAmount(0.35f)
            setLayout(
                minOf(
                    (resources.displayMetrics.widthPixels * 0.92f).toInt(),
                    dp(440),
                ),
                WindowManager.LayoutParams.WRAP_CONTENT,
            )
            setSoftInputMode(
                WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE or
                    WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_VISIBLE,
            )
        }
        entryInput.requestFocus()
    }

    private fun saveEntry() {
        val content = entryInput.text.toString().trim()
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val appPreferences = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
        val stateJson = appPreferences.getString("flutter.cadence_state_v2", null)
        if (stateJson == null) {
            Toast.makeText(this, localized("App data is not ready yet", "Uygulama verisi henüz hazır değil"), Toast.LENGTH_LONG).show()
            return
        }
        val state = try {
            JSONObject(stateJson)
        } catch (_: Exception) {
            Toast.makeText(this, localized("Could not save this entry", "Not kaydedilemedi"), Toast.LENGTH_LONG).show()
            return
        }

        val existingEntries = state.opt("journalEntries")
        if (existingEntries != null && existingEntries !is JSONArray) {
            Toast.makeText(this, localized("Journal data is invalid", "Günlük verisi geçersiz"), Toast.LENGTH_LONG).show()
            return
        }
        val entries = existingEntries as? JSONArray ?: JSONArray()
        val updatedEntries = JSONArray()
        var todayEntry: JSONObject? = null
        for (index in 0 until entries.length()) {
            val entry = entries.optJSONObject(index) ?: continue
            if (entry.optString("dateKey") == today) {
                todayEntry = entry
            } else {
                updatedEntries.put(entry)
            }
        }

        if (content.isNotEmpty()) {
            val entry = todayEntry ?: JSONObject().apply {
                put("id", (System.currentTimeMillis() * 1000L).toString())
                put("dateKey", today)
                put("createdAt", SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS", Locale.US).format(Date()))
            }
            entry.put("content", content)
            entry.put("mood", "neutral")
            updatedEntries.put(entry)
        }

        state.put("journalEntries", updatedEntries)
        val persisted = appPreferences.edit()
            .putString("flutter.cadence_state_v2", state.toString())
            .commit()
        if (!persisted) {
            Toast.makeText(this, localized("Could not save this entry", "Not kaydedilemedi"), Toast.LENGTH_LONG).show()
            return
        }

        val widgetPreferencesSaved = HomeWidgetPlugin.getData(this).edit()
            .putString("journal_content", content)
            .commit()
        refreshJournalWidgets()
        val confirmation = if (widgetPreferencesSaved) {
            localized("Saved to today's journal", "Bugünün günlüğüne kaydedildi")
        } else {
            localized("Saved to journal; widget refresh may be delayed", "Günlüğe kaydedildi; widget yenilemesi gecikebilir")
        }
        Toast.makeText(this, confirmation, Toast.LENGTH_SHORT).show()
        finish()
    }

    private fun refreshJournalWidgets() {
        val manager = AppWidgetManager.getInstance(this)
        val component = ComponentName(this, JournalAppWidgetProvider::class.java)
        val widgetIds = manager.getAppWidgetIds(component)
        if (widgetIds.isNotEmpty()) {
            sendBroadcast(
                Intent(this, JournalAppWidgetProvider::class.java).apply {
                    action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, widgetIds)
                },
            )
        }
    }

    private fun localized(english: String, turkish: String): String =
        if (language == "tr") turkish else english

    private fun roundedBackground(colors: IntArray, strokeColor: Int, radiusDp: Int) =
        GradientDrawable(GradientDrawable.Orientation.TL_BR, colors).apply {
            cornerRadius = dp(radiusDp).toFloat()
            if (strokeColor != Color.TRANSPARENT) setStroke(dp(1), strokeColor)
        }

    private fun dp(value: Int): Int = (value * resources.displayMetrics.density).toInt()
}
