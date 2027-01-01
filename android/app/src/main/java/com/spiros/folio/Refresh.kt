package com.spiros.folio

import android.content.Context
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit

/** Fetches Folio's figures for the widget and the offline screen, and the notes Folio has for this phone. */
class RefreshWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        refresh(applicationContext)
        return Result.success()
    }

    companion object {
        private val online = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()

        /** Every 15 minutes (Android's shortest), while the phone has a network. */
        fun schedule(context: Context) {
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                "glance", ExistingPeriodicWorkPolicy.KEEP,
                PeriodicWorkRequestBuilder<RefreshWorker>(15, TimeUnit.MINUTES).setConstraints(online).build(),
            )
        }

        fun now(context: Context) {
            WorkManager.getInstance(context).enqueueUniqueWork(
                "glance-now", ExistingWorkPolicy.REPLACE,
                OneTimeWorkRequestBuilder<RefreshWorker>().setConstraints(online).build(),
            )
        }

        /** One fetch, on the calling thread. Returns the figures, or null when they could not be had. */
        fun refresh(context: Context): Glance? {
            val store = Store(context)
            val base = store.base
            val token = store.token
            val got = if (base == null || token == null) null else try {
                Api.glance(base, token, store.since).also {
                    store.glance = it; store.trouble = ""
                    Notes.deliver(context, it, store)
                    store.since = Inbox.nextSince(store.since, it)
                }
            } catch (e: Api.Unpaired) {
                store.forget(); null
            } catch (e: Exception) {
                store.trouble = "Can't reach ${Links.host(base)}"; null
            }
            GlanceWidget.renderAll(context)
            return got
        }
    }
}
