package ru.docradar.docradar

import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * DocRadar Android entry point:
 *  - `ru.docradar/security`: FLAG_SECURE toggle from settings;
 *  - `ru.docradar/links`: forwards `docradar://` VIEW intents (cold start and
 *    warm `onNewIntent`) to Flutter.
 */
class MainActivity : FlutterActivity() {
    private val securityChannelName = "ru.docradar/security"
    private val linksChannelName = "ru.docradar/links"
    private var linksChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "setSecureScreen" -> {
                    val enabled = call.arguments as? Boolean ?: false
                    if (enabled) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        linksChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, linksChannelName).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialLink" -> result.success(initialDeepLink())
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = intent.dataString?.trim()
        if (!link.isNullOrEmpty() && link.startsWith("docradar://")) {
            linksChannel?.invokeMethod("onLink", link)
        }
    }

    private fun initialDeepLink(): String? {
        val data = intent?.dataString?.trim()
        return if (!data.isNullOrEmpty() && data.startsWith("docradar://")) data else null
    }
}
