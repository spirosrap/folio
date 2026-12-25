package com.spiros.folio

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.os.bundleOf

/** Which of Folio's notes to show and when to take one back. Plain logic, tested on its own. */
object Inbox {
    val ID = Regex("[0-9a-f]{1,32}")

    /** The notes to show now: not shown before, and not read in Folio since. Oldest first. */
    fun fresh(g: Glance, shown: Collection<String>): List<Note> =
        g.notes.filter { it.id !in shown && it.t > g.seen }.sortedBy { it.t }

    /**
     * Where to ask from next time. A first look starts from Folio's clock; after that, from the newest note seen.
     * Folio sends the notes at that second again, and `shown` keeps them from showing twice.
     */
    fun nextSince(since: Long?, g: Glance): Long =
        maxOf(since ?: g.now, g.notes.maxOfOrNull { it.t } ?: 0L)

    /** A note shown here is taken back once Folio's inbox has been opened after it, on any device. */
    fun readElsewhere(noteTime: Long, seen: Long) = noteTime <= seen
}

/** Shows Folio's notes as notifications: price alerts on a channel of their own, the rest of the inbox on another. */
object Notes {
    private const val ALERTS = "alerts"
    private const val NOTES = "notes"
    private const val TAG = "note:"

    fun channels(context: Context) {
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(ALERTS, "Price alerts", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "The price alerts you set in Folio"
        })
        nm.createNotificationChannel(NotificationChannel(NOTES, "Noticed for you", NotificationManager.IMPORTANCE_DEFAULT).apply {
            description = "Everything else Folio notices: big moves, the day's close, a new lesson"
        })
    }

    fun allowed(context: Context): Boolean =
        context.getSystemService(NotificationManager::class.java).areNotificationsEnabled() &&
            (Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)

    /** Shows the new notes and takes back those read in Folio since. Notes that can't be shown now are not kept for later. */
    fun deliver(context: Context, g: Glance, store: Store) {
        val nm = context.getSystemService(NotificationManager::class.java)
        for (sb in nm.activeNotifications) {
            if (sb.tag?.startsWith(TAG) == true && Inbox.readElsewhere(sb.notification.extras.getLong("t"), g.seen)) nm.cancel(sb.tag, sb.id)
        }
        val fresh = Inbox.fresh(g, store.shown)
        if (fresh.isEmpty()) return
        store.shown = store.shown + fresh.map { it.id }
        if (!allowed(context)) return
        channels(context)
        for (n in fresh) {
            val open = Intent(context, MainActivity::class.java)
                .setAction(Intent.ACTION_VIEW)
                .putExtra(MainActivity.NOTE, n.link)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            val tap = PendingIntent.getActivity(context, n.id.hashCode(), open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val note = Notification.Builder(context, if (n.kind == "alert") ALERTS else NOTES)
                .setSmallIcon(R.drawable.ic_stat_folio)
                .setContentTitle(n.title)
                .setContentText(n.body)
                .setStyle(Notification.BigTextStyle().bigText(n.body))
                .setWhen(n.t * 1000)
                .setShowWhen(true)
                .setColor(context.getColor(R.color.accent))
                .setContentIntent(tap)
                .setAutoCancel(true)
                .setCategory(if (n.kind == "alert") Notification.CATEGORY_REMINDER else Notification.CATEGORY_RECOMMENDATION)
                .addExtras(bundleOf("t" to n.t))
                .build()
            try {
                nm.notify(TAG + n.id, 1, note)
            } catch (e: SecurityException) {
                return  // notifications were turned off in between
            }
        }
    }
}
