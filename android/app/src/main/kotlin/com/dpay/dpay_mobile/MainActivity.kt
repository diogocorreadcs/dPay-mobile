package com.dpay.dpay_mobile

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.graphics.pdf.PdfRenderer
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File

/**
 * Mostra o manual com o PdfRenderer do próprio Android (API 21+), sem pacote de visualização de PDF,
 * agenda a verificação de atualização (AtualizacaoAgendada.kt) e cuida da permissão de notificação.
 */
class MainActivity : FlutterActivity() {
    private var renderer: PdfRenderer? = null
    private var pedidoNotificacao: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val preferencias = getSharedPreferences("dpay", MODE_PRIVATE)
        // Tema escuro escolhido no app: fundo escuro até o primeiro quadro do Flutter (sem piscar claro).
        if (preferencias.getBoolean("temaEscuro", false)) {
            window.setBackgroundDrawable(ColorDrawable(getColor(R.color.dpay_fundo_escuro)))
        }
        AtualizacaoAgendada.agendar(this)
        // Android 13+: pede a permissão uma vez; depois, só pelo botão em Configurações.
        if (Build.VERSION.SDK_INT >= 33 && !notificacoesPermitidas() && !preferencias.getBoolean("pediuNotificacao", false)) {
            preferencias.edit().putBoolean("pediuNotificacao", true).apply()
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PEDIDO_NOTIFICACAO)
        }
    }

    private fun notificacoesPermitidas(): Boolean {
        val ativas = getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() ?: false
        return ativas && (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == PEDIDO_NOTIFICACAO) {
            pedidoNotificacao?.success(notificacoesPermitidas())
            pedidoNotificacao = null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dpay/avisos").setMethodCallHandler { call, result ->
            when (call.method) {
                "permitidas" -> result.success(notificacoesPermitidas())
                "pedir" -> when {
                    notificacoesPermitidas() -> result.success(true)
                    // Ainda dá para perguntar: o pedido do sistema responde em onRequestPermissionsResult.
                    Build.VERSION.SDK_INT >= 33 &&
                        (shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS) ||
                            !getSharedPreferences("dpay", MODE_PRIVATE).getBoolean("pediuNotificacao", false)) -> {
                        getSharedPreferences("dpay", MODE_PRIVATE).edit().putBoolean("pediuNotificacao", true).apply()
                        pedidoNotificacao?.success(false)
                        pedidoNotificacao = result
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), PEDIDO_NOTIFICACAO)
                    }
                    // Recusada de vez (ou desligada): só pelas configurações do app no Android.
                    else -> {
                        startActivity(
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
                        )
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dpay/tema").setMethodCallHandler { call, result ->
            if (call.method != "definir") return@setMethodCallHandler result.notImplemented()
            val escuro = call.argument<Boolean>("escuro") == true
            getSharedPreferences("dpay", MODE_PRIVATE).edit().putBoolean("temaEscuro", escuro).apply()
            // Android 13+: a splash das próximas aberturas já sai na cor do tema do app.
            if (Build.VERSION.SDK_INT >= 33) {
                splashScreen.setSplashScreenTheme(if (escuro) R.style.LaunchThemeEscuro else R.style.LaunchTheme)
            }
            result.success(null)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dpay/bloqueio").setMethodCallHandler { call, result ->
            when (call.method) {
                "resumo" -> result.success(Bloqueio.resumo(call.argument<String>("texto")!!))
                "biometriaDisponivel" -> result.success(Bloqueio.biometriaDisponivel(this))
                "autenticar" -> Bloqueio.autenticar(this, call.argument<String>("titulo") ?: "dPay") { result.success(it) }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dpay/ativacao").setMethodCallHandler { call, result ->
            when (call.method) {
                "aparelho" -> result.success(Ativacao.aparelho(this))
                "noWifi" -> result.success(AtualizacaoAgendada.noWifi(this))
                "verificar" -> result.success(
                    Ativacao.verificar(
                        call.argument<String>("mensagem")!!,
                        call.argument<String>("assinatura")!!,
                        call.argument<String>("chavePublica")!!,
                    ),
                )
                else -> result.notImplemented()
            }
        }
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

    companion object {
        private const val PEDIDO_NOTIFICACAO = 7
    }

    override fun onDestroy() {
        fechar()
        super.onDestroy()
    }
}
