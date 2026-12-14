package com.dpay.dpay_mobile

import android.annotation.SuppressLint
import android.content.Context
import android.provider.Settings
import android.util.Base64
import java.math.BigInteger
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.X509EncodedKeySpec

/** Peças nativas da ativação por chave (veja docs/ATIVACAO.md e lib/shared/ativacao.dart). */
object Ativacao {
    /**
     * Identificador do aparelho: SHA-256 do ANDROID_ID com o pacote. O ANDROID_ID não muda ao reinstalar
     * o app (mesma chave de assinatura); muda com a restauração de fábrica. O valor cru não sai do celular.
     */
    @SuppressLint("HardwareIds")
    fun aparelho(context: Context): String {
        val id = Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID) ?: ""
        val resumo = MessageDigest.getInstance("SHA-256").digest("$id|${context.packageName}".toByteArray())
        return resumo.joinToString("") { "%02x".format(it) }
    }

    /** Confere a assinatura ECDSA P-256 do servidor (r||s em base64) com a chave pública SPKI em base64. */
    fun verificar(mensagem: String, assinatura: String, chavePublica: String): Boolean = try {
        val publica = KeyFactory.getInstance("EC")
            .generatePublic(X509EncodedKeySpec(Base64.decode(chavePublica, Base64.DEFAULT)))
        Signature.getInstance("SHA256withECDSA").run {
            initVerify(publica)
            update(mensagem.toByteArray())
            verify(paraDer(Base64.decode(assinatura, Base64.DEFAULT)))
        }
    } catch (_: Exception) {
        false
    }

    /** WebCrypto assina em r||s (64 bytes); o Java espera DER: SEQUENCE { INTEGER r, INTEGER s }. */
    private fun paraDer(rs: ByteArray): ByteArray {
        require(rs.size == 64)
        fun inteiro(parte: ByteArray): ByteArray {
            val bytes = BigInteger(1, parte).toByteArray() // com o 0x00 de sinal quando precisa
            return byteArrayOf(0x02, bytes.size.toByte()) + bytes
        }
        val corpo = inteiro(rs.copyOfRange(0, 32)) + inteiro(rs.copyOfRange(32, 64))
        return byteArrayOf(0x30, corpo.size.toByte()) + corpo
    }
}
