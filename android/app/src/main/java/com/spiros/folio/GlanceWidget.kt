package com.spiros.folio

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews

/** The home-screen widget: the total, today's change, and the largest holdings when there is room. */
class GlanceWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ids.forEach { render(context, manager, it) }
        RefreshWorker.schedule(context)
        RefreshWorker.now(context)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        render(context, manager, id)
    }

    override fun onEnabled(context: Context) = RefreshWorker.schedule(context)

    companion object {
        fun renderAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            manager.getAppWidgetIds(ComponentName(context, GlanceWidget::class.java)).forEach { render(context, manager, it) }
        }

        private fun render(context: Context, manager: AppWidgetManager, id: Int) {
            val store = Store(context)
            val g = store.glance
            val v = RemoteViews(context.packageName, R.layout.widget_glance)
            val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            v.setOnClickPendingIntent(R.id.w_root, open)
            val tall = manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT) >= 150
            when {
                !store.paired -> {
                    v.setTextViewText(R.id.w_total, "Folio")
                    v.setTextViewText(R.id.w_change, if (store.unpaired) "Pair again in the app" else "Open the app to pair")
                    v.setTextColor(R.id.w_change, context.getColor(R.color.text2))
                    v.setTextViewText(R.id.w_time, "")
                    v.setViewVisibility(R.id.w_list, View.GONE)
                    v.setViewVisibility(R.id.w_off, View.GONE)
                }
                g == null -> {
                    v.setTextViewText(R.id.w_total, "—")
                    v.setTextViewText(R.id.w_change, store.trouble.ifEmpty { "Loading…" })
                    v.setTextColor(R.id.w_change, context.getColor(R.color.text2))
                    v.setTextViewText(R.id.w_time, "")
                    v.setViewVisibility(R.id.w_list, View.GONE)
                    v.setViewVisibility(R.id.w_off, View.GONE)
                }
                else -> {
                    v.setTextViewText(R.id.w_total, Words.money(g.total))
                    v.setTextViewText(R.id.w_change, Words.today(g))
                    v.setTextColor(R.id.w_change, context.getColor(
                        if (Words.up(g.dayChange)) R.color.up else if (Words.down(g.dayChange)) R.color.down else R.color.text2))
                    val stale = store.trouble.isNotEmpty()
                    v.setTextViewText(R.id.w_time, (if (stale) "⚠ " else "") + Words.time(store.glanceAt.takeIf { it > 0 } ?: g.asOf))
                    v.setTextViewText(R.id.w_list, g.holdings.take(3).joinToString("\n") { "${it.symbol}  ${Words.pct(it.dayPct)}" })
                    v.setViewVisibility(R.id.w_list, if (tall && g.holdings.isNotEmpty()) View.VISIBLE else View.GONE)
                    // a holiday, the weekend or a short day, and when things open again; only while the figures are today's
                    val now = System.currentTimeMillis() / 1000
                    val off = g.off?.takeIf { Words.sameDay(store.glanceAt.takeIf { it > 0 } ?: g.asOf, now) }
                    v.setTextViewText(R.id.w_off, off?.let { Words.off(it, now) } ?: "")
                    v.setViewVisibility(R.id.w_off, if (off != null) View.VISIBLE else View.GONE)
                }
            }
            manager.updateAppWidget(id, v)
        }
    }
}
