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
private var refreshId = -1
private val activeProfiles = mutableSetOf<String>()
private val sites = mapOf(
    "claude.ai" to setOf("sessionKey", "lastActiveOrg"),
    "gemini.google.com" to setOf("__Secure-1PSID", "__Secure-1PSIDTS"),
    "grok.com" to setOf("sso", "sso-rw"),
    "www.poe.com" to setOf("p-b"),
    "arena.ai" to setOf("arena-auth-prod-v1"),
    "www.perplexity.ai" to setOf("__Secure-next-auth.session-token"),
    "zenmux.ai" to setOf("ctoken"),
    "v0.dev" to setOf("__vercel_session"),
    "conol.ai" to setOf("__Secure-better-auth.session_token"),
    "yuanbao.tencent.com" to setOf("hy_user", "hy_token"),
    "app.blackbox.ai" to setOf("__Secure-next-auth.session-token", "next-auth.session-token"),
    "notrack.ai" to setOf("uid", "si_usr_id", "si_ses_id"),
)

internal fun registerSiteLogin(engine: FlutterEngine, context: Context) {
    val messenger = engine.dartExecutor.binaryMessenger
    MethodChannel(messenger, "stroom/site-login").setMethodCallHandler { call, result ->
        if (call.method != "supported") return@setMethodCallHandler result.notImplemented()
        result.success(runCatching {
            WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE) &&
                WebViewFeature.isFeatureSupported(WebViewFeature.GET_COOKIE_INFO)
        }.getOrDefault(false))
    }
    MethodChannel(messenger, "stroom/site-window").setMethodCallHandler { call, result ->
        if (call.method != "refresh") return@setMethodCallHandler result.notImplemented()
        val site = call.argument<String>("host")
        val fields = call.argument<Map<String, String>>("fields")
        if (site == null || site !in sites || fields.isNullOrEmpty() ||
            !sites.getValue(site).containsAll(fields.keys)) return@setMethodCallHandler result.success(null)
        runCatching {
            check(WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE) &&
                WebViewFeature.isFeatureSupported(WebViewFeature.GET_COOKIE_INFO))
            SiteLogin(context, messenger, site, --refreshId, fields, result)
        }.onFailure { result.success(null) }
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

private class SiteLogin(context: Context, messenger: BinaryMessenger, private val host: String, id: Int,
    private val seeds: Map<String, String>? = null,
    private var pending: MethodChannel.Result? = null) : PlatformView {
    private val target = "https://$host/" + if (host == "gemini.google.com") "app" else ""
    private val timer = android.os.Handler(android.os.Looper.getMainLooper())
    private fun complete(value: Any?) {
        val reply = pending ?: return
        pending = null
        timer.removeCallbacksAndMessages(null)
        dispose()
        reply.success(value)
    }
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
                override fun shouldOverrideUrlLoading(view: WebView, request: android.webkit.WebResourceRequest): Boolean =
                    seeds != null && (!request.isForMainFrame || request.url.toString() != target || request.method != "GET")
                override fun onReceivedHttpError(view: WebView, request: android.webkit.WebResourceRequest,
                    response: android.webkit.WebResourceResponse) {
                    if (seeds != null && request.isForMainFrame) timer.post { complete(null) }
                }
                override fun onReceivedError(view: WebView, request: android.webkit.WebResourceRequest,
                    error: android.webkit.WebResourceError) {
                    if (seeds != null && request.isForMainFrame) timer.post { complete(null) }
                }
                override fun onPageStarted(view: WebView, url: String, icon: Bitmap?) {
                    finished = null
                    if (seeds != null) {
                        if (url != target) timer.post { complete(null) }
                        return
                    }
                    if (!closed) channel.invokeMethod("location", location())
                }
                override fun onPageFinished(view: WebView, url: String) {
                    if (closed) return
                    finished = url
                    if (seeds != null) {
                        timer.postDelayed({
                            complete(if (!closed && url == target && web.url == target)
                                runCatching { readSession() }.getOrNull() else null)
                        }, 3000)
                        return
                    }
                    channel.invokeMethod("location", location())
                }
            }
            if (seeds == null) {
                web.loadUrl(if (host == "claude.ai") "https://claude.ai/login" else "https://$host/")
            } else {
                timer.postDelayed({ complete(null) }, 14000)
                val manager = WebViewCompat.getProfile(web).cookieManager
                var remaining = seeds.size
                for ((key, value) in seeds) {
                    manager.setCookie(target, "$key=$value; Secure; HttpOnly; Path=/") { ok ->
                        if (!closed) {
                            if (!ok) complete(null) else if (--remaining == 0) web.loadUrl(target)
                        }
                    }
                }
            }
        }.onFailure { unavailable = true; complete(null) }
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
            if ((seeds != null || host == "gemini.google.com") && attrs.any {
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
