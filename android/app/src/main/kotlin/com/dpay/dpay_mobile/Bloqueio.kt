package com.dpay.dpay_mobile

import android.app.Activity
import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import java.security.MessageDigest

/** Bloqueio na abertura (lib/shared/bloqueio.dart): resumo do PIN e biometria do próprio Android, sem pacote. */
object Bloqueio {
    fun resumo(texto: String): String =
        MessageDigest.getInstance("SHA-256").digest(texto.toByteArray()).joinToString("") { "%02x".format(it) }

    /** Digital ou rosto cadastrados e usáveis. Android 10+ (BiometricManager); antes disso, só PIN. */
    fun biometriaDisponivel(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        val gerente = context.getSystemService(BiometricManager::class.java) ?: return false
        val estado = if (Build.VERSION.SDK_INT >= 30) {
            gerente.canAuthenticate(BiometricManager.Authenticators.BIOMETRIC_WEAK)
        } else {
            @Suppress("DEPRECATION") gerente.canAuthenticate()
        }
        return estado == BiometricManager.BIOMETRIC_SUCCESS
    }

    /** Mostra o BiometricPrompt; [fim] recebe true só quando a biometria confere. Cancelar = false. */
    fun autenticar(activity: Activity, titulo: String, fim: (Boolean) -> Unit) {
        if (!biometriaDisponivel(activity)) return fim(false)
        var respondeu = false
        fun responder(ok: Boolean) {
            if (!respondeu) {
                respondeu = true
                fim(ok)
            }
        }
        val prompt = BiometricPrompt.Builder(activity)
            .setTitle(titulo)
            .setNegativeButton("Usar PIN", activity.mainExecutor) { _, _ -> responder(false) }
            .build()
        prompt.authenticate(CancellationSignal(), activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
            override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult?) = responder(true)
            override fun onAuthenticationError(errorCode: Int, errString: CharSequence?) = responder(false)
            // onAuthenticationFailed (dedo não reconhecido) não encerra: o próprio prompt deixa tentar de novo.
        })
    }
}
