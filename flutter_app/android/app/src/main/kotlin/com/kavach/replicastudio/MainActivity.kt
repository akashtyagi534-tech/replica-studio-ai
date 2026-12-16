package com.kavach.replicastudio

import android.app.Activity
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.util.Base64
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.util.zip.ZipFile

class MainActivity : FlutterActivity() {
    companion object {
        private const val APP_PICKER_CHANNEL = "com.kavach.replicastudio/app_picker"
        private const val PICK_APK_REQUEST = 4091
    }

    private var pendingApkResult: MethodChannel.Result? = null
    private var methodChannel: MethodChannel? = null
    private var initialDeepLink: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Ensure FLAG_SECURE is permanently disabled so screen recording and screenshots always work.
        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val uriStr = intent?.data?.toString()
        if (!uriStr.isNullOrBlank() && uriStr.startsWith("forgepilot://")) {
            initialDeepLink = uriStr
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val uriStr = intent.data?.toString()
        if (!uriStr.isNullOrBlank() && uriStr.startsWith("forgepilot://")) {
            initialDeepLink = uriStr
            runOnUiThread {
                methodChannel?.invokeMethod("onDeepLink", uriStr)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_PICKER_CHANNEL)
        methodChannel = ch
        ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialDeepLink" -> {
                        val link = initialDeepLink
                        initialDeepLink = null
                        result.success(link)
                    }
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
                    "pickAndInspectApkFile" -> {
                        if (pendingApkResult != null) {
                            result.error("BUSY", "APK picker is already open", null)
                            return@setMethodCallHandler
                        }
                        pendingApkResult = result
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf(
                                        "application/vnd.android.package-archive",
                                        "application/octet-stream"
                                    )
                                )
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(intent, PICK_APK_REQUEST)
                        } catch (e: Exception) {
                            pendingApkResult = null
                            result.error("PICKER_ERR", e.message, null)
                        }
                    }
                    "installApk" -> {
                        val filePath = call.argument<String>("filePath") ?: ""
                        if (filePath.isBlank()) {
                            result.error("INVALID_ARGS", "filePath is required", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val apkFile = File(filePath)
                            if (!apkFile.exists()) {
                                result.error("NOT_FOUND", "APK file not found: $filePath", null)
                                return@setMethodCallHandler
                            }
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                !packageManager.canRequestPackageInstalls()
                            ) {
                                val permIntent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(permIntent)
                                result.success(mapOf("status" to "needs_permission"))
                                return@setMethodCallHandler
                            }
                            val contentUri = FileProvider.getUriForFile(
                                this,
                                "${applicationContext.packageName}.fileprovider",
                                apkFile
                            )
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(contentUri, "application/vnd.android.package-archive")
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_ACTIVITY_NEW_TASK
                                )
                            }
                            startActivity(installIntent)
                            result.success(mapOf("status" to "launched"))
                        } catch (e: Exception) {
                            result.error("INSTALL_ERR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_APK_REQUEST) return

        val callback = pendingApkResult
        pendingApkResult = null
        if (callback == null) return

        val uri: Uri? = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            callback.success(null)
            return
        }

        Thread {
            val tmpFile = File(cacheDir, "picked_target_${System.currentTimeMillis()}.apk")
            try {
                contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(tmpFile).use { output ->
                        input.copyTo(output)
                    }
                } ?: throw IllegalStateException("Could not open selected APK stream")

                val meta = extractMetadataFromApkFile(tmpFile)
                runOnUiThread { callback.success(meta) }
            } catch (e: Exception) {
                runOnUiThread { callback.error("APK_PARSE_ERR", e.message, null) }
            } finally {
                try {
                    if (tmpFile.exists()) tmpFile.delete()
                } catch (_: Exception) {
                }
            }
        }.start()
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

    private fun getPackageArchiveInfoCompat(apkPath: String, flags: Int): PackageInfo? {
        val pm = packageManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageArchiveInfo(apkPath, PackageManager.PackageInfoFlags.of(flags.toLong()))
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageArchiveInfo(apkPath, flags)
        }
    }

    private fun loadInstalledUserApps(): List<Map<String, Any>> {
        val pm = packageManager

        val launcherIntent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolveInfos = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.queryIntentActivities(
                launcherIntent,
                PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_ALL.toLong())
            )
        } else {
            @Suppress("DEPRECATION")
            pm.queryIntentActivities(launcherIntent, PackageManager.MATCH_ALL)
        }

        val appByPkg = LinkedHashMap<String, ApplicationInfo>()
        val launcherPkgs = HashSet<String>()
        for (ri in resolveInfos) {
            val ai = ri.activityInfo?.applicationInfo ?: continue
            launcherPkgs.add(ai.packageName)
            appByPkg[ai.packageName] = ai
        }

        val installedApps: List<ApplicationInfo> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getInstalledApplications(PackageManager.ApplicationInfoFlags.of(PackageManager.MATCH_ALL.toLong()))
        } else {
            @Suppress("DEPRECATION")
            pm.getInstalledApplications(PackageManager.GET_META_DATA)
        }
        for (ai in installedApps) {
            appByPkg.putIfAbsent(ai.packageName, ai)
        }

        val outList = mutableListOf<Map<String, Any>>()
        for ((pkg, ai) in appByPkg) {
            if (pkg == packageName) continue
            val isSystem = (ai.flags and ApplicationInfo.FLAG_SYSTEM) != 0
            val isUpdatedSystem = (ai.flags and ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0
            val hasLauncher = launcherPkgs.contains(pkg)

            // Keep all downloaded/sideloaded user APKs, updated system apps, and third-party launcher apps.
            val keep = (!isSystem) || isUpdatedSystem || (hasLauncher && !pkg.startsWith("com.android."))
            if (!keep) continue

            val srcPath = ai.publicSourceDir ?: ai.sourceDir ?: ""
            val apkFile = if (srcPath.isNotBlank()) File(srcPath) else null
            val sizeMb = if (apkFile != null && apkFile.exists()) {
                ((apkFile.length() / (1024.0 * 1024.0)) * 10.0).toInt() / 10.0
            } else {
                0.0
            }

            val label = try {
                pm.getApplicationLabel(ai).toString()
            } catch (_: Exception) {
                pkg
            }

            var versionName = "1.0"
            var versionCode = 1L
            try {
                val pInfo = getPkgInfoCompat(pkg, 0)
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
            outList.add(
                mapOf(
                    "appName" to label,
                    "packageName" to pkg,
                    "versionName" to versionName,
                    "versionCode" to versionCode,
                    "sizeMb" to sizeMb,
                    "sourceDir" to srcPath,
                    "isSideloaded" to (!isSystem),
                    "iconBase64" to iconBase64
                )
            )
        }

        // Prioritize user-installed / sideloaded apps first, then alphabetical
        return outList.sortedWith(
            compareByDescending<Map<String, Any>> { it["isSideloaded"] == true }
                .thenBy { (it["appName"] as? String ?: "").lowercase() }
        )
    }

    private fun encodeAppIconBase64(pm: PackageManager, ai: ApplicationInfo): String {
        return try {
            val drawable = pm.getApplicationIcon(ai)
            val rawBitmap = if (drawable is BitmapDrawable && drawable.bitmap != null) {
                drawable.bitmap
            } else {
                val w = drawable.intrinsicWidth.coerceAtLeast(32).coerceAtMost(64)
                val h = drawable.intrinsicHeight.coerceAtLeast(32).coerceAtMost(64)
                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                val canvas = Canvas(bmp)
                drawable.setBounds(0, 0, canvas.width, canvas.height)
                drawable.draw(canvas)
                bmp
            }
            // Keep compact 32x32 PNG to stay well under Android Binder 1MB limit across 150+ apps
            val scaled = Bitmap.createScaledBitmap(rawBitmap, 32, 32, true)
            val baos = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.PNG, 75, baos)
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

        return buildMetadataMap(
            appName = appName,
            pkgName = pkgName,
            versionName = versionName,
            versionCode = versionCode,
            targetSdk = targetSdk,
            activities = activities,
            permissions = permissions,
            endpoints = endpoints
        )
    }

    private fun extractMetadataFromApkFile(apkFile: File): Map<String, Any> {
        val pm = packageManager
        val flags = PackageManager.GET_ACTIVITIES or PackageManager.GET_PERMISSIONS
        val pInfo = getPackageArchiveInfoCompat(apkFile.absolutePath, flags)
        val appInfo = pInfo?.applicationInfo
        if (appInfo != null) {
            appInfo.sourceDir = apkFile.absolutePath
            appInfo.publicSourceDir = apkFile.absolutePath
        }
        val pkgName = pInfo?.packageName ?: apkFile.nameWithoutExtension
        val appName = if (appInfo != null) {
            try {
                appInfo.loadLabel(pm).toString()
            } catch (_: Exception) {
                pkgName
            }
        } else {
            apkFile.nameWithoutExtension
        }

        val versionName = pInfo?.versionName ?: "1.0"
        val versionCode = if (pInfo != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pInfo.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                pInfo.versionCode.toLong()
            }
        } else {
            1L
        }
        val targetSdk = appInfo?.targetSdkVersion ?: 34
        val activities = (pInfo?.activities?.mapNotNull { it.name } ?: emptyList())
            .distinct()
            .take(40)
        val permissions = (pInfo?.requestedPermissions?.toList() ?: emptyList())
            .distinct()
            .take(60)
        val endpoints = extractApkEndpointStrings(apkFile)

        return buildMetadataMap(
            appName = appName,
            pkgName = pkgName,
            versionName = versionName,
            versionCode = versionCode,
            targetSdk = targetSdk,
            activities = activities,
            permissions = permissions,
            endpoints = endpoints
        )
    }

    private fun buildMetadataMap(
        appName: String,
        pkgName: String,
        versionName: String,
        versionCode: Long,
        targetSdk: Int,
        activities: List<String>,
        permissions: List<String>,
        endpoints: List<String>
    ): Map<String, Any> {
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
