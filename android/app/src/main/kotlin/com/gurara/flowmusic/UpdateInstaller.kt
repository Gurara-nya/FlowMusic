package com.gurara.flowmusic

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import java.io.File

/** Only a newer, matching app signed by the installed certificate is eligible.
 * The Android package installer always owns the final confirmation. */
internal class UpdateInstaller(private val activity: Activity) {
    private val manager = activity.packageManager

    @Suppress("DEPRECATION")
    private fun PackageInfo.code(): Long =
        if (Build.VERSION.SDK_INT >= 28) longVersionCode else versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun PackageInfo.signers() = if (Build.VERSION.SDK_INT >= 28) {
        signingInfo?.apkContentsSigners?.toSet().orEmpty()
    } else {
        signatures?.toSet().orEmpty()
    }

    @Suppress("DEPRECATION")
    fun verifiedPackage(path: String): File {
        val archive = File(path).canonicalFile
        val folder = File(activity.cacheDir, "flowmusic-updates").canonicalFile
        require(archive.isFile && archive.parentFile == folder &&
            archive.name.matches(Regex("""FlowMusic-\d+\.\d+\.\d+-\d+-Android\.apk""")))
        val flags = if (Build.VERSION.SDK_INT >= 28) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            PackageManager.GET_SIGNATURES
        }
        val installed = manager.getPackageInfo(activity.packageName, flags)
        val apk = requireNotNull(manager.getPackageArchiveInfo(archive.path, flags))
        require(apk.packageName == activity.packageName && apk.code() > installed.code())
        val signers = installed.signers()
        require(signers.isNotEmpty() && signers == apk.signers())
        return archive
    }

    fun open(archive: File): Boolean {
        if (Build.VERSION.SDK_INT >= 26 && !manager.canRequestPackageInstalls()) {
            activity.startActivity(Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${activity.packageName}")
            ))
            return false
        }
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.updates", archive)
        activity.startActivity(Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        })
        return true
    }
}
