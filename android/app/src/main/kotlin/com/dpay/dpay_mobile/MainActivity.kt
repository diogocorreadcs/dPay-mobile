package com.dpay.dpay_mobile

import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

/** Mostra o manual com o PdfRenderer do próprio Android (API 21+), sem pacote de visualização de PDF. */
class MainActivity : FlutterActivity() {
    private var renderer: PdfRenderer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dpay/pdf").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "abrir" -> {
                        fechar()
                        val arquivo = File(cacheDir, "manual.pdf")
                        arquivo.writeBytes(call.arguments as ByteArray)
                        renderer = PdfRenderer(ParcelFileDescriptor.open(arquivo, ParcelFileDescriptor.MODE_READ_ONLY))
                        result.success(renderer!!.pageCount)
                    }
                    "pagina" -> {
                        val indice = call.argument<Int>("indice")!!
                        val largura = call.argument<Int>("largura")!!
                        val png = renderer!!.openPage(indice).use { pagina ->
                            val altura = largura * pagina.height / pagina.width
                            val imagem = Bitmap.createBitmap(largura, altura, Bitmap.Config.ARGB_8888)
                            imagem.eraseColor(Color.WHITE)
                            pagina.render(imagem, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            ByteArrayOutputStream().also { imagem.compress(Bitmap.CompressFormat.PNG, 100, it); imagem.recycle() }
                        }
                        result.success(png.toByteArray())
                    }
                    "fechar" -> { fechar(); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("pdf", e.message, null)
            }
        }
    }

    private fun fechar() {
        renderer?.close()
        renderer = null
    }

    override fun onDestroy() {
        fechar()
        super.onDestroy()
    }
}
