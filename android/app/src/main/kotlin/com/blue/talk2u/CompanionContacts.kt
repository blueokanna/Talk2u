package com.blue.talk2u

import android.app.*
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.*
import android.net.Uri
import android.os.PersistableBundle
import io.flutter.plugin.common.MethodCall
import org.json.JSONObject
import java.time.ZonedDateTime
import java.util.UUID

/** One persisted alarm per character and topic. The OS can release the app between contacts. */
internal class CompanionContacts(private val context: Context) {
    companion object {
        private const val CONTACT_JOB = 0x743275
        private const val ALARM_GRACE_MS = 60_000L
        val executor = java.util.concurrent.Executors.newSingleThreadExecutor()
        @Volatile var onDelivery: ((String) -> Unit)? = null
        internal fun allowed(time: ZonedDateTime, quiet: Boolean): ZonedDateTime {
            if (!quiet || time.hour in 8..21) return time
            return (if (time.hour >= 22) time.plusDays(1) else time).withHour(8).withMinute(0).withSecond(0).withNano(0)
        }
    }
    private val store = context.getSharedPreferences("companion-contacts", Context.MODE_PRIVATE)
    private val manager = context.getSystemService(AlarmManager::class.java)
    private val notifications = context.getSystemService(NotificationManager::class.java)
    private val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    private val topics = listOf("morning", "evening", "meeting", "break")
    fun launch(intent: Intent): Map<String, String>? {
        val data = intent.data ?: return null
        val conversation = data.lastPathSegment ?: return null
        val token = store.getString("open:$conversation", null) ?: return null
        if (data.scheme != "talk2u-contact" || token != intent.getStringExtra("token") || data.host !in listOf("chat", "call")) return null
        intent.data = null
        return mapOf("conversation" to conversation, "action" to data.host!!)
    }
    private fun card(id: String) = JSONObject(store.getString("card:$id", "{}")!!).apply {
        if (id == "default" && optString("name") in listOf("Mao", "毛毛")) {
            put("name", "大肥鱼")
            put("persona", optString("persona").replaceFirst("你是 Talk2U 的毛毛，", "你是 Talk2U 的大肥鱼，"))
        }
    }
    private fun eventKey(id: String, topic: String) = "event:$id:$topic"

    /** Schedule one wakeup for outstanding messages if the primary alarm is delayed. */
    fun scheduleRecovery(force: Boolean = false) {
        try { updateRecoveryJob(force) }
        catch (error: RuntimeException) { android.util.Log.w("Talk2UContacts", "Could not schedule contact recovery", error) }
    }

    private fun updateRecoveryJob(force: Boolean) {
        val jobs = context.getSystemService(JobScheduler::class.java)
        val current = jobs.getPendingJob(CONTACT_JOB)
        val due = store.all.asSequence().filter { (key, value) -> key.startsWith("event:") && value is String }
            .mapNotNull { (_, value) -> JSONObject(value as String).optLong("when").takeIf { it > 0 } }.minOrNull()
        if (due == null) {
            if (current != null) jobs.cancel(CONTACT_JOB)
            return
        }
        if (!force && current?.extras?.getLong("due") == due) return
        val delay = (due - System.currentTimeMillis() + ALARM_GRACE_MS).coerceAtLeast(0L)
        val job = JobInfo.Builder(CONTACT_JOB, ComponentName(context, CompanionContactJob::class.java))
            .setPersisted(true).setMinimumLatency(delay).setOverrideDeadline(delay + ALARM_GRACE_MS)
            .setExtras(PersistableBundle().apply { putLong("due", due) }).build()
        if (jobs.schedule(job) != JobScheduler.RESULT_SUCCESS) android.util.Log.w("Talk2UContacts", "Contact recovery job was deferred by the scheduler")
    }
    private fun alarm(id: String, topic: String): PendingIntent {
        val data = Uri.Builder().scheme("companion").authority("alarm").appendPath(id).appendPath(topic).build()
        val intent = Intent(context, CompanionReceiver::class.java).setData(data)
            .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
        return PendingIntent.getBroadcast(context, 0, intent, flags)
    }

    fun settings(id: String): Map<String, Any> = card(id).let { mapOf("enabled" to it.optBoolean("enabled"),
        "timing" to it.optString("timing", "both"), "quiet" to it.optBoolean("quiet", true), "calls" to it.optBoolean("calls")) }

    fun configure(call: MethodCall) {
        val id = requireNotNull(call.argument<String>("id"))
        val config = JSONObject(call.arguments as Map<*, *>)
        require(config.getString("timing") in listOf("morning", "evening", "both"))
        if (!config.optBoolean("enabled") || config.optString("conversation") != card(id).optString("conversation")) {
            store.edit().remove("feeling:$id").apply()
        }
        check(store.edit().putString("card:$id", config.toString()).commit())
        for (topic in topics) {
            if (!config.optBoolean("enabled") || topic in listOf("morning", "evening")) cancel(id, topic)
        }
        if (config.optBoolean("enabled")) {
            for (topic in listOf("morning", "evening")) {
                if (config.getString("timing") in listOf(topic, "both")) scheduleDaily(id, topic, config)
            }
        }
    }

    fun observe(id: String, conversation: String, topic: String, resolved: Boolean) {
        require(topic in listOf("meeting", "break"))
        val config = card(id)
        if (!config.optBoolean("enabled")) return
        if (resolved) cancel(id, topic) else {
            val hours = if (topic == "meeting") 2L else 1L
            schedule(id, topic, conversation, ZonedDateTime.now().plusHours(hours), config)
        }
    }

    fun rememberFeeling(id: String, conversation: String, line: String?) {
        val config = card(id)
        if (!config.optBoolean("enabled") || config.optString("conversation") != conversation) return
        val key = "feeling:$id"
        if (line.isNullOrBlank()) store.edit().remove(key).apply()
        else store.edit().putString(key, JSONObject().put("conversation", conversation).put("line", line)
            .put("at", System.currentTimeMillis()).toString()).apply()
    }

    private fun cancel(id: String, topic: String) {
        manager.cancel(alarm(id, topic))
        store.edit().remove(eventKey(id, topic)).apply()
    }

    fun forget(conversation: String) {
        store.edit().remove("open:$conversation").apply()
        for ((key, value) in store.all) {
            if (!key.startsWith("card:") || value !is String) continue
            val id = key.removePrefix("card:")
            val remove = JSONObject(value).optString("conversation") == conversation
            for (topic in topics) {
                val saved = store.getString(eventKey(id, topic), null) ?: continue
                if (remove || JSONObject(saved).optString("conversation") == conversation) cancel(id, topic)
            }
            if (remove) store.edit().remove(key).remove("feeling:$id").apply()
        }
    }

    fun forgetCharacter(id: String) {
        for (topic in topics) {
            cancel(id, topic)
            notifications.cancel(id, topic.hashCode())
        }
        store.edit().remove("card:$id").remove("feeling:$id").apply()
    }

    private fun scheduleDaily(id: String, topic: String, config: JSONObject) {
        val now = ZonedDateTime.now()
        var next = now.withHour(if (topic == "morning") 8 else 21).withMinute(30).withSecond(0).withNano(0)
        if (!next.isAfter(now)) next = next.plusDays(1)
        schedule(id, topic, config.getString("conversation"), next, config)
    }

    private fun schedule(id: String, topic: String, conversation: String, due: ZonedDateTime, config: JSONObject) {
        val event = JSONObject().put("conversation", conversation).put("uuid", UUID.randomUUID().toString())
            .put("when", allowed(due, config.optBoolean("quiet", true)).toInstant().toEpochMilli())
        check(store.edit().putString(eventKey(id, topic), event.toString()).commit())
        manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, event.getLong("when"), alarm(id, topic))
    }

    fun restore(recalculateDaily: Boolean = false) {
        for ((key, value) in store.all) {
            if (!key.startsWith("event:") || value !is String) continue
            val id = key.removePrefix("event:").substringBeforeLast(':'); val topic = key.substringAfterLast(':')
            if (recalculateDaily && topic in listOf("morning", "evening")) scheduleDaily(id, topic, card(id))
            else {
                val due = JSONObject(value).getLong("when")
                if (due <= System.currentTimeMillis()) deliver(id, topic)
                else manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due, alarm(id, topic))
            }
        }
    }

    fun deliver(id: String, topic: String) {
        val config = card(id)
        if (!config.optBoolean("enabled")) return
        val event = store.getString(eventKey(id, topic), null)?.let(::JSONObject) ?: return
        val now = ZonedDateTime.now()
        if (event.getLong("when") > System.currentTimeMillis()+1000) return
        val permitted = allowed(now, config.optBoolean("quiet", true))
        if (permitted != now) {
            val due = permitted.toInstant().toEpochMilli()
            check(store.edit().putString(eventKey(id, topic), event.put("when", due).toString()).commit())
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due, alarm(id, topic))
            return
        }
        val conversation = event.getString("conversation")
        val daily = topic == "morning" || topic == "evening"
        val feeling = store.getString("feeling:$id", null)?.let(::JSONObject)?.takeIf {
            daily && it.optString("conversation") == conversation &&
                System.currentTimeMillis() - it.optLong("at") in 0L..86400000L
        }
        val fallback = feeling?.getString("line") ?: config.getString(topic)
        val saved = OnDeviceAiNative.deliverContact(config.getString("directory"), conversation,
            event.getString("uuid"), fallback, topic, config.optString("persona"),
            config.optString("language", java.util.Locale.getDefault().language))?.let(::JSONObject)
        if (saved == null || !saved.optBoolean("ok")) {
            val attempts = event.optInt("attempts") + 1
            if (attempts > 3) {
                if (daily) scheduleDaily(id, topic, config) else cancel(id, topic)
                return
            }
            val retry = System.currentTimeMillis() + attempts * 900000L
            check(store.edit().putString(eventKey(id, topic), event.put("attempts", attempts).put("when", retry).toString()).commit())
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, retry, alarm(id, topic))
            return
        }
        if (saved.optBoolean("delivered")) {
            postNotification(id, topic, conversation, config, saved)
        }
        if (feeling != null) store.edit().remove("feeling:$id").apply()
        if (daily) scheduleDaily(id, topic, config) else cancel(id, topic)
        if (saved.optBoolean("delivered")) onDelivery?.invoke(conversation)
    }

    private fun postNotification(id: String, topic: String, conversation: String, config: JSONObject, saved: JSONObject) {
        if (!notifications.areNotificationsEnabled()) return
        val channel = "companion.messages"
        notifications.createNotificationChannel(NotificationChannel(channel, "Talk2U", NotificationManager.IMPORTANCE_DEFAULT))
        fun open(action: String): PendingIntent {
            val data = Uri.Builder().scheme("talk2u-contact").authority(action).appendPath(conversation).build()
            val token = store.getString("open:$conversation", null) ?: UUID.randomUUID().toString().also {
                check(store.edit().putString("open:$conversation", it).commit())
            }
            val intent = Intent(context, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(data).putExtra("token", token)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            return PendingIntent.getActivity(context, 0, intent, flags)
        }
        val builder = Notification.Builder(context, channel).setSmallIcon(android.R.drawable.sym_action_chat)
            .setContentTitle(config.getString("name")).setContentText(saved.getString("text")).setContentIntent(open("chat"))
            .setOnlyAlertOnce(saved.optBoolean("recovered"))
            .setVisibility(Notification.VISIBILITY_PRIVATE).setAutoCancel(true)
        if (config.optBoolean("calls")) builder.addAction(Notification.Action.Builder(null, config.getString("callLabel"), open("call")).build())
        notifications.notify(id, topic.hashCode(), builder.build())
    }
}

class CompanionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val contacts = CompanionContacts(context)
        val pending = goAsync()
        CompanionContacts.executor.execute {
            try {
                if (intent.action in listOf(Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED)) contacts.restore(recalculateDaily = true)
                else if (intent.action in listOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED)) contacts.restore()
                else intent.data?.pathSegments?.takeIf { it.size == 2 }?.let { contacts.deliver(it[0], it[1]) }
            } catch (error: Exception) {
                android.util.Log.w("Talk2UContacts", "Could not deliver or restore a scheduled contact", error)
            } finally {
                contacts.scheduleRecovery(force = intent.action == Intent.ACTION_TIME_CHANGED)
                pending.finish()
            }
        }
    }
}

class CompanionContactJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        CompanionContacts.executor.execute {
            val contacts = CompanionContacts(applicationContext)
            try {
                contacts.restore()
                jobFinished(params, false)
                contacts.scheduleRecovery(force = true)
            } catch (error: Exception) {
                android.util.Log.w("Talk2UContacts", "Could not restore a scheduled contact", error)
                jobFinished(params, true)
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean = true
}
