package com.piyushjaiswal.moneytracker

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.TimeZone

/**
 * FlutterFragmentActivity is needed by local_auth (app lock).
 * The channel offers small native helpers; none of them use the network.
 */
class MainActivity : FlutterFragmentActivity() {
    private val aliases = mapOf(
        "blue" to ".IconBlue",
        "black" to ".IconBlack",
        "sand" to ".IconSand",
        "gold" to ".IconGold",
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "money_tracker/platform")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setAppIcon" -> {
                        val chosen = aliases[call.argument<String>("icon")] ?: ".IconBlue"
                        setIcon(chosen)
                        result.success(null)
                    }
                    "openUrl" -> {
                        val url = call.argument<String>("url") ?: ""
                        val scheme = Uri.parse(url).scheme
                        if (scheme != "https" && scheme != "mailto") {
                            result.success(false)
                        } else {
                            val intent = if (scheme == "mailto") Intent(Intent.ACTION_SENDTO, Uri.parse(url))
                            else Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            try {
                                startActivity(intent)
                                result.success(true)
                            } catch (e: ActivityNotFoundException) {
                                result.success(false)
                            }
                        }
                    }
                    "setSecure" -> {
                        if (call.argument<Boolean>("secure") == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    "timeZone" -> result.success(TimeZone.getDefault().id)
                    "renderPdf" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("pdf", "No file", null)
                        } else {
                            // Rendering is slow; keep it off the UI thread.
                            Thread {
                                try {
                                    val pages = renderPdf(File(path))
                                    runOnUiThread { result.success(pages) }
                                } catch (e: SecurityException) {
                                    runOnUiThread { result.error("locked", e.message, null) }
                                } catch (e: Exception) {
                                    runOnUiThread { result.error("pdf", e.message, null) }
                                }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Draws each page of a PDF (at most 10) as a white-background JPEG in the
     * app's cache, wide enough for on-device text recognition. Offline.
     */
    private fun renderPdf(file: File): List<String> {
        val out = mutableListOf<String>()
        val dir = File(cacheDir, "pdf_pages").apply { mkdirs() }
        dir.listFiles()?.forEach { it.delete() }
        ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            PdfRenderer(fd).use { pdf ->
                for (i in 0 until minOf(pdf.pageCount, 10)) {
                    pdf.openPage(i).use { page ->
                        val scale = 2400f / page.width
                        val w = (page.width * scale).toInt()
                        val h = (page.height * scale).toInt()
                        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                        bmp.eraseColor(Color.WHITE)
                        page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        val f = File(dir, "page_$i.jpg")
                        FileOutputStream(f).use { bmp.compress(Bitmap.CompressFormat.JPEG, 92, it) }
                        bmp.recycle()
                        out.add(f.absolutePath)
                    }
                }
            }
        }
        return out
    }

    private fun setIcon(chosen: String) {
        val pm = packageManager
        // Enable the new one first so there's always a launcher entry.
        for ((_, alias) in aliases) {
            if (alias != chosen) continue
            pm.setComponentEnabledSetting(
                ComponentName(this, packageName + alias),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
        for ((_, alias) in aliases) {
            if (alias == chosen) continue
            pm.setComponentEnabledSetting(
                ComponentName(this, packageName + alias),
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
    }
}
