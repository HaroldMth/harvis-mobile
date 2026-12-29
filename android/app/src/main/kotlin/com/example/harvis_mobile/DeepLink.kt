package com.example.harvis_mobile

import android.content.Intent
import android.net.Uri
import io.flutter.plugin.common.MethodChannel

/**
 * Forwards `harvis://pair?...` and `opencode://pair?...` intents into Flutter
 * through the `harvis/deeplink` MethodChannel:
 *   - cold start: Dart calls `initialLink` and gets the launch intent's URI
 *   - warm start: MainActivity.onNewIntent -> warm(...) pushes `onLink`
 */
object DeepLink {
    private const val CHANNEL = "harvis/deeplink"
    private var channel: MethodChannel? = null
    private var initial: String? = null
    private var dartReady: Boolean = false

    fun register(engine: io.flutter.embedding.engine.FlutterEngine, intent: Intent?) {
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel = ch
        dartReady = false
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "initialLink" -> {
                    dartReady = true
                    val link = initial
                    initial = null
                    result.success(link)
                }
                else -> result.notImplemented()
            }
        }
        val link = linkFrom(intent)
        if (link != null) initial = link
    }

    /** Called from MainActivity.onNewIntent. */
    fun warm(intent: Intent?) {
        val link = linkFrom(intent) ?: return
        if (!dartReady || channel == null) {
            initial = link
            return
        }
        channel?.invokeMethod("onLink", link)
    }

    private fun linkFrom(intent: Intent?): String? {
        val uri: Uri = intent?.data ?: return null
        val scheme = uri.scheme?.lowercase() ?: return null
        if (scheme != "harvis" && scheme != "opencode") return null
        val host = uri.host?.lowercase() ?: ""
        val path = uri.path?.lowercase() ?: ""
        val isPair = host == "pair" || path.contains("pair")
        return if (isPair) uri.toString() else null
    }
}
