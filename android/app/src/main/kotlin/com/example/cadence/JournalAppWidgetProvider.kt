package com.example.cadence

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider

class JournalAppWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val language = widgetData.getString("widget_language", "en") ?: "en"
        val savedEntry = widgetData.getString("journal_content", "").orEmpty().trim()
        val entryText = savedEntry.ifEmpty {
            localized(
                language,
                "Write what happened today...",
                "Bugün neler olduğunu yaz...",
                "Escribe qué pasó hoy...",
                "Schreibe auf, was heute passiert ist...",
                "Запишите, что произошло сегодня...",
                "Écrivez ce qui s’est passé aujourd’hui...",
            )
        }

        appWidgetIds.forEach { widgetId ->
            val editorIntent = appPendingIntent(context, widgetId)
            val views = RemoteViews(context.packageName, R.layout.journal_app_widget).apply {
                setTextViewText(
                    R.id.journal_title,
                    localized(language, "Daily journal", "Günlük", "Diario", "Tagebuch", "Дневник", "Journal quotidien"),
                )
                setTextViewText(R.id.journal_content, entryText)
                setTextViewText(
                    R.id.journal_action,
                    localized(language, "Write", "Yaz", "Escribir", "Schreiben", "Записать", "Écrire"),
                )
                setOnClickPendingIntent(R.id.journal_content, editorIntent)
                setOnClickPendingIntent(R.id.journal_action, editorIntent)
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun appPendingIntent(context: Context, widgetId: Int): PendingIntent {
        val intent = Intent(context, JournalQuickEntryActivity::class.java).apply {
            action = "${context.packageName}.widget.edit_journal.$widgetId"
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            widgetId * 10 + 2,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun localized(
        language: String,
        english: String,
        turkish: String,
        spanish: String,
        german: String,
        russian: String,
        french: String,
    ): String = when (language) {
        "tr" -> turkish
        "es" -> spanish
        "de" -> german
        "ru" -> russian
        "fr" -> french
        else -> english
    }
}