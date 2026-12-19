package com.vyse.vyse_tv

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Puts a downloaded, checked update in place through Android's PackageInstaller (the updater in
 * lib/data/updates/updater.dart). Android still asks the person before anything is installed.
 *
 * Why not an ACTION_VIEW intent on the APK: on Android TV and Google TV that intent can be
 * accepted and then do nothing at all, with no error to show. A PackageInstaller session reports
 * back: it either asks for confirmation ([PackageInstaller.STATUS_PENDING_USER_ACTION]) or says
 * why it failed, and that reason reaches the update dialog through [channel] ("installFailed").
 */
class UpdateInstaller(private val activity: Activity, private val channel: MethodChannel) {
  private val main = Handler(Looper.getMainLooper())
  private var receiver: BroadcastReceiver? = null
  private val action = "${activity.packageName}.UPDATE_INSTALL_STATUS"

  /**
   * Answers "started" once Android has the update, or "needsPermission" when the person must first
   * allow installs from this app (Android's setting for that has just been opened).
   */
  fun install(path: String, result: MethodChannel.Result) {
    val file = File(path)
    if (!file.isFile) {
      result.error("NO_FILE", "The update file is missing.", null)
      return
    }
    if (!canInstall()) {
      openInstallSetting()
      result.success("needsPermission")
      return
    }
    listen()
    // a 75 MB copy: off the main thread
    Thread {
      try {
        commit(file)
        main.post { result.success("started") }
      } catch (e: Exception) {
        Log.w(TAG, "Couldn't hand the update to Android", e)
        main.post { result.error("INSTALL_FAILED", "Android couldn't start the install.", e.message) }
      }
    }.start()
  }

  fun dispose() {
    receiver?.let { runCatching { activity.unregisterReceiver(it) } }
    receiver = null
  }

  private fun canInstall(): Boolean =
    Build.VERSION.SDK_INT < Build.VERSION_CODES.O || activity.packageManager.canRequestPackageInstalls()

  /** This app's "install unknown apps" switch; some TVs only have the general security page. */
  private fun openInstallSetting() {
    val own = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))
    val tries = listOf(own, Intent(Settings.ACTION_SECURITY_SETTINGS), Intent(Settings.ACTION_SETTINGS))
    for (intent in tries) {
      try {
        activity.startActivity(intent)
        return
      } catch (e: Exception) {
        Log.w(TAG, "No settings page for ${intent.action}", e)
      }
    }
  }

  private fun commit(file: File) {
    val installer = activity.packageManager.packageInstaller
    val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
      setAppPackageName(activity.packageName)
      setSize(file.length())
    }
    val id = installer.createSession(params)
    installer.openSession(id).use { session ->
      file.inputStream().use { input ->
        session.openWrite("update.apk", 0, file.length()).use { out ->
          input.copyTo(out, 1 shl 16)
          session.fsync(out)
        }
      }
      val flags = PendingIntent.FLAG_UPDATE_CURRENT or
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
      val status = PendingIntent.getBroadcast(activity, id, Intent(action).setPackage(activity.packageName), flags)
      session.commit(status.intentSender)
    }
  }

  private fun listen() {
    if (receiver != null) return
    val r = object : BroadcastReceiver() {
      override fun onReceive(context: Context, intent: Intent) = onStatus(intent)
    }
    val filter = IntentFilter(action)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      activity.registerReceiver(r, filter, Context.RECEIVER_NOT_EXPORTED)
    } else {
      @Suppress("UnspecifiedRegisterReceiverFlag")
      activity.registerReceiver(r, filter)
    }
    receiver = r
  }

  private fun onStatus(intent: Intent) {
    val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
    when (status) {
      PackageInstaller.STATUS_PENDING_USER_ACTION -> {
        @Suppress("DEPRECATION")
        val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
        if (confirm == null) {
          failed("Android didn't ask to confirm the install.")
          return
        }
        try {
          activity.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
          Log.w(TAG, "Couldn't open the install confirmation", e)
          failed("Android couldn't show the install confirmation.")
        }
      }
      PackageInstaller.STATUS_SUCCESS -> Unit // this process is replaced; nothing to tell
      else -> {
        val detail = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)
        Log.w(TAG, "Update install failed: $status $detail")
        failed(reason(status, detail))
      }
    }
  }

  private fun reason(status: Int, detail: String?): String = when (status) {
    PackageInstaller.STATUS_FAILURE_ABORTED -> "The install was cancelled."
    PackageInstaller.STATUS_FAILURE_CONFLICT ->
      "Android refused the update because it is signed differently from the installed app. Uninstall this copy, then install the new one."
    PackageInstaller.STATUS_FAILURE_STORAGE -> "There isn't enough room on this device to install the update."
    PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "This update doesn't fit this device."
    PackageInstaller.STATUS_FAILURE_BLOCKED -> "This device blocked the install."
    PackageInstaller.STATUS_FAILURE_INVALID -> "Android says the update file is broken. Try again."
    else -> "Android couldn't install the update" + (detail?.let { " ($it)." } ?: ".")
  }

  private fun failed(message: String) {
    main.post { channel.invokeMethod("installFailed", message) }
  }

  private companion object {
    const val TAG = "UpdateInstaller"
  }
}
