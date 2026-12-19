package com.example.cadence

import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.util.Log
import es.antonborri.home_widget.HomeWidgetPlugin
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import org.json.JSONObject

class WaterWidgetActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val operation = intent.data?.lastPathSegment
        if (operation != "add" && operation != "remove") return

        val result = goAsync()
        Thread {
            try {
                synchronized(LOCK) {
                    updateWaterCount(context, operation)
                }
            } catch (error: Exception) {
                Log.e(TAG, "Could not apply water widget action", error)
            } finally {
                result.finish()
            }
        }.start()
    }

    private fun updateWaterCount(context: Context, operation: String) {
        val appPreferences = context.getSharedPreferences(APP_PREFERENCES, Context.MODE_PRIVATE)
        val stateJson = appPreferences.getString(STATE_KEY, null) ?: return
        val state = JSONObject(stateJson)
        val waterByDay = state.optJSONObject(WATER_BY_DAY_KEY) ?: JSONObject()
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val current = waterByDay.optInt(today, 0).coerceIn(0, MAX_GLASS_COUNT)
        val next = if (operation == "remove") {
            (current - 1).coerceAtLeast(0)
        } else {
            (current + 1).coerceAtMost(MAX_GLASS_COUNT)
        }

        waterByDay.put(today, next)
        state.put(WATER_BY_DAY_KEY, waterByDay)
        if (!appPreferences.edit().putString(STATE_KEY, state.toString()).commit()) return

        val widgetPreferences = HomeWidgetPlugin.getData(context)
        if (!widgetPreferences.edit()
                .putString("water_date", today)
                .putInt("water_count", next)
                .commit()
        ) {
            return
        }

        val manager = AppWidgetManager.getInstance(context)
        val component = ComponentName(context, WaterAppWidgetProvider::class.java)
        val widgetIds = manager.getAppWidgetIds(component)
        if (widgetIds.isNotEmpty()) {
            WaterAppWidgetProvider().onUpdate(context, manager, widgetIds, widgetPreferences)
        }
    }

    private companion object {
        const val APP_PREFERENCES = "FlutterSharedPreferences"
        const val STATE_KEY = "flutter.cadence_state_v2"
        const val WATER_BY_DAY_KEY = "waterByDay"
        const val MAX_GLASS_COUNT = 32
        const val TAG = "WaterWidgetAction"
        val LOCK = Any()
    }
}