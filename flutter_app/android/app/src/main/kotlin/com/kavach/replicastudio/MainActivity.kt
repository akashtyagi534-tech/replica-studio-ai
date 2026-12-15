package com.kavach.replicastudio

import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.os.Build
import android.os.Bundle
import android.util.Base64
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.zip.ZipFile

class MainActivity : FlutterActivity() {
    companion object {
        private const val APP_PICKER_CHANNEL = "com.kavach.replicastudio/app_picker"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Ensure FLAG_SECURE is permanently disabled so screen recording and screenshots always work.
        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun onResume() {
        super.onResume()
        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_PICKER_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInstalledApps" -> {
                        Thread {
                            try {
                                val apps = loadInstalledUserApps()
                                runOnUiThread { result.success(apps) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("APP_LIST_ERR", e.message, null) }
                            }
                        }.start()
                    }
                    "extractApkMetadata" -> {
                        val pkgName = call.argument<String>("packageName") ?: ""
                        if (pkgName.isBlank()) {
                            result.error("INVALID_ARGS", "packageName is required", null)
                            return@setMethodCallHandler
                        }
                        Thread {
                            try {
                                val meta = extractMetadataForPackage(pkgName)
                                runOnUiThread { result.success(meta) }
                            } catch (e: Exception) {
                                runOnUiThread { result.error("EXTRACT_ERR", e.message, null) }
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun getPkgInfoCompat(pkgName: String, flags: Int): PackageInfo {
        val pm = packageManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageInfo(pkgName, PackageManager.PackageInfoFlags.of(flags.toLong()))
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageInfo(pkgName, flags)
        }
    }

    private fun loadInstalledUserApps(): List<Map<String, Any>> {
        val pm = packageManager
        val appInfos: List<ApplicationInfo> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getInstalledApplications(PackageManager.ApplicationInfoFlags.of(0L))
        } else {
            @Suppress("DEPRECATION")
            pm.getInstalledApplications(0)
        }

        val outList = mutableListOf<Map<String, Any>>()
        for (ai in appInfos) {
            if (ai.packageName == packageName) continue
            val isSystem = (ai.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            val isUpdatedSystem = (ai.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0
            if (isSystem && !isUpdatedSystem) continue

            val srcPath = ai.publicSourceDir ?: ai.sourceDir ?: ""
            if (srcPath.isBlank()) continue
            val apkFile = File(srcPath)
            if (!apkFile.exists()) continue

            val label = try {
                pm.getApplicationLabel(ai).toString()
            } catch (_: Exception) {
                ai.packageName
            }

            var versionName = "1.0"
            var versionCode = 1L
            try {
                val pInfo = getPkgInfoCompat(ai.packageName, 0)
                versionName = pInfo.versionName ?: "1.0"
                versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    pInfo.longVersionCode
                } else {
                    @Suppress("DEPRECATION")
                    pInfo.versionCode.toLong()
                }
            } catch (_: Exception) {
            }

            val iconBase64 = encodeAppIconBase64(pm, ai)
            val sizeMb = ((apkFile.length() / (1024.0 * 1024.0)) * 10.0).toInt() / 10.0

            outList.add(
                mapOf(
                    "appName" to label,
                    "packageName" to ai.packageName,
                    "versionName" to versionName,
                    "versionCode" to versionCode,
                    "sizeMb" to sizeMb,
                    "sourceDir" to srcPath,
                    "iconBase64" to iconBase64
                )
            )
        }
        return outList.sortedBy { (it["appName"] as? String ?: "").lowercase() }
    }

    private fun encodeAppIconBase64(pm: PackageManager, ai: ApplicationInfo): String {
        return try {
            val drawable = pm.getApplicationIcon(ai)
            val rawBitmap = if (drawable is BitmapDrawable && drawable.bitmap != null) {
                drawable.bitmap
            } else {
                val w = drawable.intrinsicWidth.coerceAtLeast(48).coerceAtMost(96)
                val h = drawable.intrinsicHeight.coerceAtLeast(48).coerceAtMost(96)
                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(bmp)
                drawable.setBounds(0, 0, canvas.width, canvas.height)
                drawable.draw(canvas)
                bmp
            }
            val scaled = Bitmap.createScaledBitmap(rawBitmap, 48, 48, true)
            val baos = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.PNG, 85, baos)
            Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP)
        } catch (_: Exception) {
            ""
        }
    }

    private fun extractMetadataForPackage(pkgName: String): Map<String, Any> {
        val pm = packageManager
        val flags = PackageManager.GET_ACTIVITIES or PackageManager.GET_PERMISSIONS
        val pInfo = getPkgInfoCompat(pkgName, flags)
        val appInfo = pInfo.applicationInfo
        val appName = if (appInfo != null) {
            try {
                pm.getApplicationLabel(appInfo).toString()
            } catch (_: Exception) {
                pkgName
            }
        } else {
            pkgName
        }

        val versionName = pInfo.versionName ?: "1.0"
        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            pInfo.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            pInfo.versionCode.toLong()
        }
        val targetSdk = appInfo?.targetSdkVersion ?: 34

        val activities = (pInfo.activities?.mapNotNull { it.name } ?: emptyList())
            .distinct()
            .take(40)
        val permissions = (pInfo.requestedPermissions?.toList() ?: emptyList())
            .distinct()
            .take(60)

        val srcPath = appInfo?.publicSourceDir ?: appInfo?.sourceDir ?: ""
        val endpoints = if (srcPath.isNotBlank()) extractApkEndpointStrings(File(srcPath)) else emptyList()

        val shortActivities = activities.take(10).map { it.substringAfterLast('.') }
        val shortPerms = permissions.take(10).map { it.substringAfterLast('.') }
        val reconSummary = buildString {
            append("Clean-room mobile app rebuild inspired by $appName ($pkgName v$versionName, targetSdk $targetSdk). ")
            if (shortActivities.isNotEmpty()) {
                append("Screens/Activities: ${shortActivities.joinToString(", ")}. ")
            }
            if (shortPerms.isNotEmpty()) {
                append("Capabilities: ${shortPerms.joinToString(", ")}. ")
            }
            if (endpoints.isNotEmpty()) {
                append("Discovered API/Domain references: ${endpoints.take(8).joinToString(", ")}.")
            }
        }.trim()

        return mapOf(
            "appName" to appName,
            "packageName" to pkgName,
            "versionName" to versionName,
            "versionCode" to versionCode,
            "targetSdk" to targetSdk,
            "activities" to activities,
            "permissions" to permissions,
            "endpoints" to endpoints,
            "reconSummary" to reconSummary
        )
    }

    private fun extractApkEndpointStrings(apkFile: File): List<String> {
        if (!apkFile.exists()) return emptyList()
        val found = LinkedHashSet<String>()
        val urlRegex = Regex("""https?://[a-zA-Z0-9._-]+(?:/[a-zA-Z0-9._~:/?#\[\]@!$&'()*+,;=%-]*)?""")
        val apiPathRegex = Regex("""/(?:api|v[123]|graphql|auth|users|payments)/[a-zA-Z0-9._/-]{2,60}""")
        val ignoreDomains = listOf(
            "schemas.android.com",
            "www.w3.org",
            "purl.org",
            "ns.adobe.com",
            "xmlpull.org",
            "apache.org",
            "github.com/google",
            "opensource.org",
            "play.google.com/store"
        )

        var totalBytesRead = 0L
        val maxTotalBytes = 6L * 1024L * 1024L

        try {
            ZipFile(apkFile).use { zip ->
                val entries = zip.entries()
                while (entries.hasMoreElements() && totalBytesRead < maxTotalBytes && found.size < 45) {
                    val entry = entries.nextElement()
                    val name = entry.name.lowercase()
                    val relevant = (name.startsWith("classes") && name.endsWith(".dex")) ||
                        name.startsWith("assets/") ||
                        name.startsWith("res/raw/") ||
                        name == "androidmanifest.xml"
                    if (!relevant || entry.isDirectory) continue

                    val toRead = entry.size.coerceAtMost(1500_000L).coerceAtLeast(0L)
                    if (toRead == 0L) continue
                    val buf = zip.getInputStream(entry).use { input ->
                        val maxChunk = 1500_000
                        val raw = ByteArray(maxChunk)
                        var offset = 0
                        while (offset < maxChunk) {
                            val r = input.read(raw, offset, maxChunk - offset)
                            if (r <= 0) break
                            offset += r
                        }
                        totalBytesRead += offset
                        String(raw, 0, offset, Charsets.ISO_8859_1)
                    }

                    for (m in urlRegex.findAll(buf)) {
                        val u = m.value.trimEnd('.', ',', ';', ')', '"', '\'')
                        if (u.length in 10..120 && ignoreDomains.none { u.contains(it, ignoreCase = true) }) {
                            found.add(u)
                            if (found.size >= 45) break
                        }
                    }
                    if (found.size < 45) {
                        for (m in apiPathRegex.findAll(buf)) {
                            found.add(m.value)
                            if (found.size >= 45) break
                        }
                    }
                }
            }
        } catch (_: Exception) {
        }
        return found.toList()
    }
}
