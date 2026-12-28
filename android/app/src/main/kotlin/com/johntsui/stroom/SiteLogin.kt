package com.johntsui.stroom

import android.content.Context
import android.graphics.Bitmap
import android.net.Uri
import android.view.View
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.webkit.CookieManagerCompat
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.util.UUID

private const val prefix = "stroom-login-"
private val activeProfiles = mutableSetOf<String>()
private val sites = mapOf(
    "claude.ai" to setOf("sessionKey", "lastActiveOrg"),
    "gemini.google.com" to setOf("__Secure-1PSID", "__Secure-1PSIDTS"),
    "grok.com" to setOf("sso", "sso-rw"),
    "www.poe.com" to setOf("p-b"),
    "arena.ai" to setOf("arena-auth-prod-v1"),
    "www.perplexity.ai" to setOf("__Secure-next-auth.session-token"),
    "zenmux.ai" to setOf("ctoken"),
    "conol.ai" to setOf("__Secure-better-auth.session_token"),
    "yuanbao.tencent.com" to setOf("hy_user", "hy_token"),
    "app.blackbox.ai" to setOf("__Secure-next-auth.session-token", "next-auth.session-token"),
    "notrack.ai" to setOf("uid", "si_usr_id", "si_ses_id"),
)

internal fun registerSiteLogin(engine: FlutterEngine) {
    val messenger = engine.dartExecutor.binaryMessenger
    MethodChannel(messenger, "stroom/site-login").setMethodCallHandler { call, result ->
        if (call.method != "supported") return@setMethodCallHandler result.notImplemented()
        result.success(runCatching {
            WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE) &&
                WebViewFeature.isFeatureSupported(WebViewFeature.GET_COOKIE_INFO)
        }.getOrDefault(false))
    }
    for (host in sites.keys) {
        engine.platformViewsController.registry.registerViewFactory(
            "stroom/site-login/$host", object : PlatformViewFactory(null) {
                override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
                    SiteLogin(context, messenger, host, viewId)
            }
        )
    }
}

private class SiteLogin(context: Context, messenger: BinaryMessenger, private val host: String, id: Int) : PlatformView {
    private val name = prefix + UUID.randomUUID()
    private val channel = MethodChannel(messenger, "stroom/site-login/$host/$id")
    private val web = WebView(context)
    private var finished: String? = null
    private var closed = false
    private var unavailable = false

    init {
        activeProfiles.add(name)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "observe" -> result.success(location())
                "import" -> result.success(runCatching { readSession() }.getOrNull())
                else -> result.notImplemented()
            }
        }
        runCatching {
            val store = ProfileStore.getInstance()
            for (old in store.allProfileNames) {
                if (old.startsWith(prefix) && old !in activeProfiles &&
                    runCatching { UUID.fromString(old.removePrefix(prefix)) }.isSuccess) {
                    runCatching { store.deleteProfile(old) }
                }
            }
            WebViewCompat.setProfile(web, name)
            check(WebViewCompat.getProfile(web).name == name)
            web.settings.apply {
                allowFileAccess = false
                allowContentAccess = false
                mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
                javaScriptEnabled = true
                domStorageEnabled = true
            }
            web.webViewClient = object : WebViewClient() {
                override fun onPageStarted(view: WebView, url: String, icon: Bitmap?) {
                    finished = null
                    if (!closed) channel.invokeMethod("location", location())
                }
                override fun onPageFinished(view: WebView, url: String) {
                    if (closed) return
                    finished = url
                    channel.invokeMethod("location", location())
                }
            }
            web.loadUrl(if (host == "claude.ai") "https://claude.ai/login" else "https://$host/")
        }.onFailure { unavailable = true }
    }

    private fun location(): Map<String, Any> {
        val page = web.url?.let(Uri::parse)
        val current = if (page?.scheme == "https") page.host else null
        return mapOf("unavailable" to unavailable, "host" to (current ?: ""), "ready" to
            (!closed && current == host && (page?.port == -1 || page?.port == 443) && finished == web.url))
    }

    private fun readSession(): Map<String, Any>? {
        if (location()["ready"] != true) return null
        val profile = WebViewCompat.getProfile(web)
        if (profile.name != name) return null
        val fields = mutableMapOf<String, String>()
        val deadlines = mutableMapOf<String, Long>()
        val dates = java.text.SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss 'GMT'", java.util.Locale.US).apply {
            timeZone = java.util.TimeZone.getTimeZone("GMT")
            isLenient = false
        }
        val allowed = sites.getValue(host)
        for (line in CookieManagerCompat.getCookieInfo(profile.cookieManager, "https://$host/")) {
            val parts = line.split(';').map { it.trim() }
            val key = parts.first().substringBefore('=')
            if (key !in allowed && !(host == "www.perplexity.ai" && key.startsWith(allowed.single() + "."))) continue
            val attrs = parts.drop(1).map { it.lowercase() }
            if (key in fields || "secure" !in attrs || "path=/" !in attrs || "partitioned" in attrs) return null
            if (host == "gemini.google.com" && attrs.any {
                    it.startsWith("domain=") && it.substringAfter('=').removePrefix(".") != host
                }) return null
            val expiry = parts.drop(1).firstOrNull { it.startsWith("Expires=", ignoreCase = true) }
            if (expiry != null) {
                val raw = expiry.substringAfter('=')
                val cursor = java.text.ParsePosition(0)
                val end = dates.parse(raw, cursor)?.time ?: return null
                if (cursor.index != raw.length || end <= System.currentTimeMillis()) return null
                deadlines[key] = end
            }
            fields[key] = parts.first().substringAfter('=', "")
        }
        return mapOf("fields" to fields, "deadlines" to deadlines)
    }

    override fun getView(): View = web
    override fun dispose() {
        if (closed) return
        closed = true
        channel.setMethodCallHandler(null)
        web.stopLoading()
        web.destroy()
        activeProfiles.remove(name)
        runCatching { ProfileStore.getInstance().deleteProfile(name) }
    }
}
