package com.ummuayman.app

import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Risiti: PDF inatumwa MOJA KWA MOJA kwenye WhatsApp ya mteja — faili halisi
/// (`application/pdf`), si maandishi. Njia: `ummu_ayman/share` · `whatsappPdf`.
class MainActivity : FlutterActivity() {
    private val channelName = "ummu_ayman/share"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "whatsappPdf" -> {
                        val path = call.argument<String>("path")
                        val phone = call.argument<String>("phone") ?: ""
                        val text = call.argument<String>("text") ?: ""
                        if (path == null) {
                            result.success(false)
                        } else {
                            result.success(sharePdfToWhatsApp(path, phone, text))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// Inarudisha `true` ikiwa WhatsApp imefunguliwa na PDF; `false` ikiwa
    /// WhatsApp haipo (au faili haipatikani) — Dart inaonyesha dirisha la
    /// kushiriki la simu wakati huo.
    private fun sharePdfToWhatsApp(path: String, phone: String, text: String): Boolean {
        return try {
            val src = File(path)
            if (!src.exists()) return false
            // Nakala kwenye cache: WhatsApp inasoma faili kupitia FileProvider.
            val dir = File(cacheDir, "share")
            if (!dir.exists()) dir.mkdirs()
            val copy = File(dir, src.name)
            src.copyTo(copy, overwrite = true)
            val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", copy)
            val send = Intent(Intent.ACTION_SEND).apply {
                type = "application/pdf"
                putExtra(Intent.EXTRA_STREAM, uri)
                if (text.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, text)
                // Namba ya mteja: WhatsApp inafungua chat yake moja kwa moja.
                if (phone.isNotEmpty()) putExtra("jid", "$phone@s.whatsapp.net")
                clipData = ClipData.newRawUri("risiti", uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                setPackage("com.whatsapp")
            }
            startActivity(send)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: Exception) {
            false
        }
    }
}
