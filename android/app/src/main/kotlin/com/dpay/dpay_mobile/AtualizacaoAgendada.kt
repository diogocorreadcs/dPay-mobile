package com.dpay.dpay_mobile

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.Calendar
import kotlin.concurrent.thread

/**
 * Verificação automática de atualização às 10h, 15h e 19h, só no Wi-Fi. Com versão nova no GitHub,
 * uma notificação abre o app (que mostra "Atualização disponível"). Sem Wi-Fi, sem internet ou com
 * erro, não faz nada até o próximo horário. Alarme inexato: o Android pode atrasar alguns minutos.
 */
object AtualizacaoAgendada {
    private val HORAS = intArrayOf(10, 15, 19)
    private const val CANAL = "atualizacoes"
    private const val NOTIFICACAO = 1
    private const val RELEASE = "https://api.github.com/repos/diogocorreadcs/dPay-mobile/releases/latest"

    /** Agenda o próximo dos três horários (chamado ao abrir o app, após cada verificação e ao religar). */
    fun agendar(context: Context) {
        val alarmes = context.getSystemService(AlarmManager::class.java) ?: return
        val agora = Calendar.getInstance()
        val proximo = HORAS.map { hora ->
            Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, hora)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
                if (!after(agora)) add(Calendar.DAY_OF_YEAR, 1)
            }
        }.minBy { it.timeInMillis }
        val pedido = PendingIntent.getBroadcast(
            context, 0, Intent(context, VerificacaoReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        // Sem SCHEDULE_EXACT_ALARM (negada por padrão no Android 14): janela de 15 minutos a partir do
        // horário. Com o celular em repouso profundo (Doze), o Android adia até a próxima janela de manutenção.
        alarmes.setWindow(AlarmManager.RTC_WAKEUP, proximo.timeInMillis, 15 * 60 * 1000L, pedido)
    }

    fun noWifi(context: Context): Boolean {
        val conexoes = context.getSystemService(ConnectivityManager::class.java) ?: return false
        val rede = conexoes.getNetworkCapabilities(conexoes.activeNetwork) ?: return false
        return rede.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
            rede.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }

    /** Consulta a última release e notifica se ela for mais nova que a instalada. Roda fora da thread principal. */
    fun verificar(context: Context) {
        val instalada = context.packageManager.getPackageInfo(context.packageName, 0).versionName ?: return
        val conexao = URL(RELEASE).openConnection() as HttpURLConnection
        try {
            conexao.connectTimeout = 8000
            conexao.readTimeout = 8000
            conexao.setRequestProperty("Accept", "application/vnd.github+json")
            conexao.setRequestProperty("User-Agent", "dPay-mobile/$instalada")
            if (conexao.responseCode != 200) return
            val corpo = conexao.inputStream.bufferedReader().use { it.readText() }
            val versao = JSONObject(corpo).optString("tag_name").removePrefix("v")
            if (versao.isNotEmpty() && comparar(versao, instalada) > 0) notificar(context, versao)
        } finally {
            conexao.disconnect()
        }
    }

    /** "1.2.10" contra "1.2.9", número a número; ignora sufixos como "-beta" (igual ao compararVersoes do Dart). */
    fun comparar(a: String, b: String): Int {
        fun partes(v: String) = v.removePrefix("v").split('-', '+')[0].split('.').map { it.toIntOrNull() ?: 0 }
        val pa = partes(a)
        val pb = partes(b)
        for (i in 0 until 3) {
            val x = pa.getOrElse(i) { 0 }
            val y = pb.getOrElse(i) { 0 }
            if (x != y) return x.compareTo(y)
        }
        return 0
    }

    private fun notificar(context: Context, versao: String) {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val gerente = context.getSystemService(NotificationManager::class.java) ?: return
        if (Build.VERSION.SDK_INT >= 26) {
            gerente.createNotificationChannel(
                NotificationChannel(CANAL, "Atualizações", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = "Aviso de nova versão do dPay (10h, 15h e 19h, no Wi-Fi)"
                },
            )
        }
        val abrir = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
        val toque = PendingIntent.getActivity(context, 0, abrir, PendingIntent.FLAG_IMMUTABLE)
        val construtor = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(context, CANAL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val aviso = construtor
            .setSmallIcon(R.drawable.ic_notificacao)
            .setContentTitle("Atualização disponível")
            .setContentText("O dPay v$versao já pode ser instalado. Toque para abrir.")
            .setContentIntent(toque)
            .setAutoCancel(true)
            .build()
        gerente.notify(NOTIFICACAO, aviso) // mesmo id: o aviso novo substitui o anterior
    }
}

/** Dispara nos horários agendados e também ao religar o celular ou atualizar o app (só reagenda). */
class VerificacaoReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        AtualizacaoAgendada.agendar(context)
        if (intent.action != null) return // BOOT_COMPLETED ou MY_PACKAGE_REPLACED
        if (!AtualizacaoAgendada.noWifi(context)) return
        val pendente = goAsync()
        thread {
            try {
                AtualizacaoAgendada.verificar(context)
            } catch (_: Exception) {
                // sem rede, GitHub fora do ar ou resposta inválida: tenta no próximo horário
            } finally {
                pendente.finish()
            }
        }
    }
}
