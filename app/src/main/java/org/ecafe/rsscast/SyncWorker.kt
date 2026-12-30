package org.ecafe.rsscast

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequest
import androidx.work.PeriodicWorkRequest
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit

/** Runs a sync in the background. Files wait for Wi-Fi unless mobile data is allowed; the rest is tiny. */
class SyncWorker(c: Context, p: WorkerParameters) : Worker(c, p) {
    override fun doWork(): Result {
        val app = applicationContext.app
        return when (Sync(app, downloads = app.settings.mobileData || unmetered(), stopped = { isStopped }).run()) {
            Sync.Result.DONE -> Result.success()
            Sync.Result.TRY_LATER -> if (runAttemptCount < 5) Result.retry() else Result.failure()
            Sync.Result.NEEDS_YOU -> Result.failure()
        }
    }

    private fun unmetered(): Boolean {
        val m = applicationContext.getSystemService(ConnectivityManager::class.java)
        return m.getNetworkCapabilities(m.activeNetwork)?.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) == true
    }
}

interface Schedule {
    /** Through the day, so that the morning's queue is there without opening the app. */
    fun regularly()
    /** As soon as there's a connection: on opening the app, or with something to report. */
    fun now()
}

class WorkSchedule(private val c: Context) : Schedule {
    // Android decides exactly when, so a fixed time couldn't be relied on; every two hours can.
    override fun regularly() { WorkManager.getInstance(c).enqueueUniquePeriodicWork("regular", ExistingPeriodicWorkPolicy.UPDATE, periodic(c.app.settings.mobileData)) }
    // A sync cut short by a newer one loses nothing: downloads carry on from where they were.
    override fun now() { WorkManager.getInstance(c).enqueueUniqueWork("now", ExistingWorkPolicy.REPLACE, once()) }

    companion object {
        private fun on(n: NetworkType) = Constraints.Builder().setRequiredNetworkType(n).build()
        fun periodic(mobileData: Boolean): PeriodicWorkRequest = PeriodicWorkRequest.Builder(SyncWorker::class.java, 2, TimeUnit.HOURS)
            .setConstraints(on(if (mobileData) NetworkType.CONNECTED else NetworkType.UNMETERED)).setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 1, TimeUnit.MINUTES).build()
        fun once(): OneTimeWorkRequest = OneTimeWorkRequest.Builder(SyncWorker::class.java)
            .setConstraints(on(NetworkType.CONNECTED)).setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 1, TimeUnit.MINUTES).build()
    }
}
