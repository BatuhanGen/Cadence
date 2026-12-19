package com.example.cadence

import android.appwidget.AppWidgetManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class WaterAppWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val count = if (widgetData.getString("water_date", "") == today) {
            widgetData.getInt("water_count", 0).coerceIn(0, MAX_GLASS_COUNT)
        } else {
            0
        }
        val goalLiters = widgetData.getInt("water_goal", DEFAULT_GOAL_LITERS).coerceIn(1, 5)
        val consumedLiters = count * GLASS_LITERS
        val remainingLiters = (goalLiters - consumedLiters).coerceAtLeast(0.0)
        val progress = ((consumedLiters / goalLiters) * 100).toInt().coerceIn(0, 100)
        val language = widgetData.getString("widget_language", "en") ?: "en"
        appWidgetIds.forEach { widgetId ->
            val views = RemoteViews(context.packageName, R.layout.water_app_widget).apply {
                setTextViewText(
                    R.id.water_title,
                    localized(language, "Water tracking", "Su Takibi", "Seguimiento del agua", "Wassertracking", "Отслеживание воды", "Suivi de l’hydratation"),
                )
                setTextViewText(R.id.water_amount, String.format(Locale.US, "%.2f", consumedLiters))
                setTextViewText(
                    R.id.water_remaining,
                    if (remainingLiters == 0.0) {
                        localized(language, "Goal reached", "Hedef tamam", "Objetivo alcanzado", "Ziel erreicht", "Цель достигнута", "Objectif atteint")
                    } else {
                        String.format(
                            Locale.US,
                            "%.2f %s",
                            remainingLiters,
                            localized(language, "L left", "L kaldı", "L restantes", "L übrig", "л осталось", "L restantes"),
                        )
                    },
                )
                setProgressBar(R.id.water_progress, 100, progress, false)
                setTextViewText(
                    R.id.water_add,
                    localized(language, "Add glass", "Bardak ekle", "Añadir vaso", "Glas hinzufügen", "Добавить стакан", "Ajouter un verre"),
                )
                setOnClickPendingIntent(R.id.water_add, action(context, "add"))
                setOnClickPendingIntent(R.id.water_remove, action(context, "remove"))
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun action(context: Context, operation: String): PendingIntent {
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        return PendingIntent.getBroadcast(
            context,
            if (operation == "add") 1 else 2,
            Intent(context, WaterWidgetActionReceiver::class.java).apply {
                action = "${context.packageName}.WATER_WIDGET_ACTION"
                data = Uri.parse("cadence://water/$operation")
            },
            flags,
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

    private companion object {
        const val DEFAULT_GOAL_LITERS = 2
        const val MAX_GLASS_COUNT = 32
        const val GLASS_LITERS = 0.25
    }
}