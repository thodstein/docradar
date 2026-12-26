package ru.docradar.docradar

import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * DocRadar Android entry point:
 *  - Extends FlutterFragmentActivity so local_auth/BiometricPrompt and
 *    flutter_secure_storage biometric Keystore keys work natively;
 *  - `ru.docradar/security`: FLAG_SECURE toggle from settings;
 *  - `ru.docradar/links`: forwards `docradar://` VIEW intents (cold start and
 *    warm `onNewIntent`) to Flutter;
 *  - `ru.docradar/updater`: opens the system package installer for a verified
 *    offline update APK stored in `cache/docradar_updates/`.
 */
class MainActivity : FlutterFragmentActivity() {
    private val securityChannelName = "ru.docradar/security"
    private val linksChannelName = "ru.docradar/links"
    private val updaterChannelName = "ru.docradar/updater"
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
        linksChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, linksChannelName).also { channel ->
                channel.setMethodCallHandler { call, result ->
                    when (call.method) {
                        "getInitialLink" -> result.success(initialDeepLink())
                        "openUrl" -> {
                            val raw = (call.arguments as? String)?.trim() ?: ""
                            val uri = runCatching { Uri.parse(raw) }.getOrNull()
                            if (uri == null || uri.scheme != "https" || uri.host.isNullOrEmpty() || raw.any { it.isWhitespace() }) {
                                result.success(false)
                            } else {
                                try {
                                    val intent =
                                        Intent(Intent.ACTION_VIEW, uri).apply {
                                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                        }
                                    startActivity(intent)
                                    result.success(true)
                                } catch (e: Exception) {
                                    result.success(false)
                                }
                            }
                        }
                        else -> result.notImplemented()
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "installApk" -> {
                    val path = call.arguments as? String ?: ""
                    result.success(installApk(path))
                }
                "inspectApk" -> {
                    val path = call.arguments as? String ?: ""
                    result.success(inspectApk(path))
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun installApk(path: String): String {
        if (path.isBlank()) return "error: путь к APK не указан"
        return try {
            val cacheRoot = File(cacheDir, "docradar_updates").canonicalFile
            val target = File(path).canonicalFile
            if (!target.exists() || !target.isFile) return "error: файл обновления не найден"
            if (!target.path.startsWith(cacheRoot.path + File.separator)) {
                return "error: файл обновления должен находиться в кэше приложения"
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                val settings = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                settings.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(settings)
                return "permission_required"
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", target)
            val intent =
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            startActivity(intent)
            "started"
        } catch (e: Exception) {
            "error: ${e.message ?: e.javaClass.simpleName}"
        }
    }

    private fun inspectApk(path: String): Map<String, Any>? {
        if (path.isBlank()) return null
        return try {
            val file = File(path)
            if (!file.exists() || !file.isFile) return null
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageArchiveInfo(
                    file.absolutePath,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                @Suppress("DEPRECATION")
                packageManager.getPackageArchiveInfo(file.absolutePath, 0)
            } ?: return null
            val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                info.versionCode.toLong()
            }
            mapOf(
                "packageName" to (info.packageName ?: ""),
                "appPackageName" to packageName,
                "versionName" to (info.versionName ?: ""),
                "versionCode" to versionCode,
            )
        } catch (_: Exception) {
            null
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
