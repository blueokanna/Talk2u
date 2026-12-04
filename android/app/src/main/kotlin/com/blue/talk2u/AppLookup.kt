package com.blue.talk2u

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.content.res.Configuration
import android.content.res.Resources
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.util.Locale

internal fun registerAppLookup(messenger: BinaryMessenger, context: Context) {
    MethodChannel(messenger, "talk2u/app_lookup", StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue()).setMethodCallHandler { call, result ->
        if (call.method != "findLauncherApps") {
            result.notImplemented()
            return@setMethodCallHandler
        }
        val query = call.argument<String>("query")
        if (query == null || query.length > 120) {
            result.error("invalid_query", null, null)
            return@setMethodCallHandler
        }
        val manager = context.packageManager
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        try {
            val candidates = manager.queryIntentActivities(intent, 0)
                .distinctBy { it.activityInfo.packageName }
            val matches = candidates.map { it.loadLabel(manager).toString() to it.activityInfo.packageName }
                .filter { (label, id) -> label.contains(query, true) || id.contains(query, true) }
                .ifEmpty {
                    val locales = if (query.any { Character.UnicodeScript.of(it.code) == Character.UnicodeScript.HAN }) {
                        listOf(Locale.SIMPLIFIED_CHINESE, Locale.TRADITIONAL_CHINESE)
                    } else {
                        listOf(Locale.ENGLISH)
                    }
                    candidates.mapNotNull { app ->
                        val label = localizedMatch(context, app, query, locales) ?: return@mapNotNull null
                        label to app.activityInfo.packageName
                    }
                }
                .sortedBy { it.first }
            val apps = matches.take(12).mapNotNull { (label, id) ->
                try {
                    val version = manager.getPackageInfo(id, 0).versionName.orEmpty()
                    mapOf("name" to label.take(100), "package" to id, "version" to version.take(64))
                } catch (_: PackageManager.NameNotFoundException) { null }
            }
            result.success(mapOf("matched" to matches.size, "apps" to apps))
        } catch (_: SecurityException) {
            result.error("unavailable", null, null)
        }
    }
}

/** Looks up labels from the installed package's resources for a query in another language. */
private fun localizedMatch(context: Context, app: ResolveInfo, query: String, locales: List<Locale>): String? {
    val activity = app.activityInfo
    val packageContext = try {
        context.createPackageContext(activity.packageName, Context.CONTEXT_RESTRICTED)
    } catch (_: PackageManager.NameNotFoundException) {
        return null
    }
    val labelIds = listOf(app.labelRes, activity.labelRes, activity.applicationInfo.labelRes)
        .filter { it != 0 }
        .distinct()
    for (locale in locales) {
        val localized = packageContext.createConfigurationContext(Configuration().apply { setLocale(locale) })
        for (id in labelIds) {
            val label = try {
                localized.getText(id).toString()
            } catch (_: Resources.NotFoundException) {
                continue
            }
            if (label.contains(query, ignoreCase = true)) return label
        }
    }
    return null
}
