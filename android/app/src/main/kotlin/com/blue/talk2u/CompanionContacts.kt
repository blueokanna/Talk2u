package com.blue.talk2u

import android.app.*
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.*
import android.net.Uri
import android.os.Build
import android.os.PersistableBundle
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import org.json.JSONObject
import java.time.Instant
import java.time.ZonedDateTime
import java.util.UUID

/** One persisted alarm per character and topic. The OS can release the app between contacts. */
internal class CompanionContacts(private val context: Context) {
    companion object {
        private const val CONTACT_JOB = 0x743275
        private const val ALARM_GRACE_MS = 60_000L
        private const val CHANNEL = "companion.messages"
        private const val QUIET_REQUEST_MS = 4 * 60 * 60 * 1000L
        val executor = java.util.concurrent.Executors.newSingleThreadExecutor()
        @Volatile var onDelivery: ((String) -> Unit)? = null
        internal fun allowed(time: ZonedDateTime, quiet: Boolean): ZonedDateTime {
            if (!quiet || time.hour in 8..21) return time
            return (if (time.hour >= 22) time.plusDays(1) else time).withHour(8).withMinute(0).withSecond(0).withNano(0)
        }

        internal fun eligible(time: ZonedDateTime, quiet: Boolean, pauseUntil: Long): ZonedDateTime {
            val resumable = Instant.ofEpochMilli(pauseUntil).atZone(time.zone)
            return allowed(if (resumable.isAfter(time)) resumable else time, quiet)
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
        return PendingIntent.getBroadcast(context, 0, intent, flags)
    }

    private fun canScheduleExact() = Build.VERSION.SDK_INT < 31 || manager.canScheduleExactAlarms()

    fun exactAlarmSettings(): Intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)
        .setData(Uri.fromParts("package", context.packageName, null))

    private fun arm(id: String, topic: String, due: Long) {
        val pending = alarm(id, topic)
        if (canScheduleExact()) {
            try {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due, pending)
                return
            } catch (_: SecurityException) {
                // Settings may revoke exact alarms between the check and the call.
            }
        }
        manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due, pending)
    }

    fun notificationsEnabled(): Boolean = notifications.areNotificationsEnabled() &&
        notifications.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE

    fun notificationSettings(): Intent {
        val channelExists = notifications.areNotificationsEnabled() &&
            notifications.getNotificationChannel(CHANNEL) != null
        return if (channelExists) {
            Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID, CHANNEL)
        } else {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        }
    }

    fun settings(id: String): Map<String, Any?> = card(id).let { config ->
        val now = ZonedDateTime.now()
        val pause = store.getLong("pause:$id", 0L)
        val next = topics.mapNotNull { topic ->
            store.getString(eventKey(id, topic), null)?.let {
                val time = Instant.ofEpochMilli(JSONObject(it).getLong("when")).atZone(now.zone)
                eligible(time, config.optBoolean("quiet", true), pause).toInstant().toEpochMilli()
            }
        }.minOrNull()
        mapOf(
            "enabled" to config.optBoolean("enabled"),
            "timing" to config.optString("timing", "both"),
            "quiet" to config.optBoolean("quiet", true),
            "calls" to config.optBoolean("calls"),
            "conversation" to config.optString("conversation"),
            "notifications" to notificationsEnabled(),
            "exactAlarms" to canScheduleExact(),
            "next" to next,
        )
    }

    fun updateCharacter(id: String, name: String, persona: String) {
        if (!store.contains("card:$id")) return
        val updated = card(id).put("name", name).put("persona", persona)
        check(store.edit().putString("card:$id", updated.toString()).commit())
    }

    fun configure(call: MethodCall) {
        val id = requireNotNull(call.argument<String>("id"))
        val config = JSONObject(call.arguments as Map<*, *>)
        require(config.getString("timing") in listOf("morning", "evening", "both"))
        val previous = card(id)
        val enabled = config.optBoolean("enabled")
        val sameConversation = config.optString("conversation") == previous.optString("conversation")
        val quiet = config.optBoolean("quiet", true)
        val edit = store.edit().putString("card:$id", config.toString())
        if (!enabled || !sameConversation) edit.remove("feeling:$id").remove("pause:$id")
        check(edit.commit())
        for (topic in topics) {
            if (!enabled || isDaily(topic) && !wantsDaily(topic, config)) {
                cancel(id, topic)
                notifications.cancel(id, topic.hashCode())
            } else if (isDaily(topic) && (!sameConversation || quiet != previous.optBoolean("quiet", true) ||
                    !store.contains(eventKey(id, topic)))) {
                scheduleDaily(id, topic, config)
            }
        }
    }

    fun observe(id: String, conversation: String, topic: String, resolved: Boolean) {
        require(topic in listOf("meeting", "break"))
        val config = card(id)
        if (!config.optBoolean("enabled")) return
        if (resolved) {
            val event = store.getString(eventKey(id, topic), null)?.let(::JSONObject)
            if (event?.optString("conversation") == conversation) cancel(id, topic)
        } else {
            val hours = if (topic == "meeting") 2L else 1L
            schedule(id, topic, conversation, ZonedDateTime.now().plusHours(hours), config)
        }
    }

    fun rememberFeeling(id: String, conversation: String, line: String?, quietRequested: Boolean) {
        val config = card(id)
        if (!config.optBoolean("enabled") || config.optString("conversation") != conversation) return
        val key = "feeling:$id"
        val now = System.currentTimeMillis()
        val edit = store.edit()
        if (quietRequested) edit.putLong("pause:$id", now + QUIET_REQUEST_MS)
        else edit.remove("pause:$id")
        if (line.isNullOrBlank() || quietRequested) edit.remove(key)
        else edit.putString(key, JSONObject().put("conversation", conversation).put("line", line).put("at", now).toString())
        check(edit.commit())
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
            if (remove) {
                forgetCharacter(id)
                continue
            }
            for (topic in topics) {
                val saved = store.getString(eventKey(id, topic), null) ?: continue
                if (JSONObject(saved).optString("conversation") == conversation) cancel(id, topic)
            }
        }
    }

    fun forgetCharacter(id: String) {
        for (topic in topics) {
            cancel(id, topic)
            notifications.cancel(id, topic.hashCode())
        }
        store.edit().remove("card:$id").remove("feeling:$id").remove("pause:$id").apply()
    }

    private fun isDaily(topic: String) = topic == "morning" || topic == "evening"

    private fun wantsDaily(topic: String, config: JSONObject) =
        config.optString("timing", "both") in listOf(topic, "both")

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
        arm(id, topic, event.getLong("when"))
    }

    fun restore(recalculateDaily: Boolean = false, deliverOverdue: Boolean = false) {
        for (key in store.all.keys) {
            if (!key.startsWith("card:")) continue
            val id = key.removePrefix("card:")
            val config = card(id)
            if (!config.optBoolean("enabled") || config.optString("conversation").isEmpty()) continue
            for (topic in listOf("morning", "evening")) {
                if (wantsDaily(topic, config) && (recalculateDaily || !store.contains(eventKey(id, topic)))) {
                    scheduleDaily(id, topic, config)
                }
            }
        }
        for ((key, value) in store.all) {
            if (!key.startsWith("event:") || value !is String) continue
            val id = key.removePrefix("event:").substringBeforeLast(':'); val topic = key.substringAfterLast(':')
            val config = card(id)
            if (!config.optBoolean("enabled") || isDaily(topic) && !wantsDaily(topic, config)) {
                cancel(id, topic)
                continue
            }
            val due = JSONObject(value).getLong("when")
            if (deliverOverdue && due <= System.currentTimeMillis()) deliver(id, topic)
            else arm(id, topic, due)
        }
    }

    fun deliver(id: String, topic: String) {
        val config = card(id)
        if (!config.optBoolean("enabled") || isDaily(topic) && !wantsDaily(topic, config)) return
        val event = store.getString(eventKey(id, topic), null)?.let(::JSONObject) ?: return
        val now = ZonedDateTime.now()
        if (event.getLong("when") > System.currentTimeMillis()+1000) return
        val permitted = eligible(now, config.optBoolean("quiet", true), store.getLong("pause:$id", 0L))
        if (permitted != now) {
            val due = permitted.toInstant().toEpochMilli()
            check(store.edit().putString(eventKey(id, topic), event.put("when", due).toString()).commit())
            arm(id, topic, due)
            return
        }
        val conversation = event.getString("conversation")
        val daily = isDaily(topic)
        val feeling = store.getString("feeling:$id", null)?.let(::JSONObject)?.takeIf {
            daily && it.optString("conversation") == conversation &&
                System.currentTimeMillis() - it.optLong("at") in 0L..86400000L
        }
        val alternatives = config.optJSONArray("${topic}Alternatives")
        val fallback = feeling?.getString("line") ?: if (alternatives != null && alternatives.length() > 0) {
            val index = Math.floorMod(event.getString("uuid").hashCode(), alternatives.length() + 1)
            if (index == 0) config.getString(topic) else alternatives.getString(index - 1)
        } else config.getString(topic)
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
            arm(id, topic, retry)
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
        if (!notificationsEnabled()) return
        notifications.createNotificationChannel(NotificationChannel(CHANNEL, "Talk2U", NotificationManager.IMPORTANCE_DEFAULT))
        fun open(action: String): PendingIntent {
            val data = Uri.Builder().scheme("talk2u-contact").authority(action).appendPath(conversation).build()
            val token = store.getString("open:$conversation", null) ?: UUID.randomUUID().toString().also {
                check(store.edit().putString("open:$conversation", it).commit())
            }
            val intent = Intent(context, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(data).putExtra("token", token)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            return PendingIntent.getActivity(context, 0, intent, flags)
        }
        val text = saved.getString("text")
        val builder = Notification.Builder(context, CHANNEL).setSmallIcon(android.R.drawable.sym_action_chat)
            .setContentTitle(config.getString("name")).setContentText(text).setStyle(Notification.BigTextStyle().bigText(text))
            .setCategory(Notification.CATEGORY_MESSAGE).setContentIntent(open("chat"))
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
                else if (intent.action in listOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
                        AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED)) contacts.restore()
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
                contacts.restore(deliverOverdue = true)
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
