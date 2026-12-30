package dev.sambung.sambung

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_STRONG
import android.hardware.biometrics.BiometricManager.Authenticators.DEVICE_CREDENTIAL
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Menyimpan satu rahasia yang dienkripsi dengan kunci di Android Keystore.
 * Kunci itu hanya bisa dipakai setelah sidik jari atau kunci layar, setiap kali.
 *
 * Kode galat: "batal", "tidak_tersedia" (HP tanpa kunci layar), dan "rusak"
 * (kuncinya hilang, misalnya setelah kunci layar dihapus).
 *
 * Tulisan di jendela sistem dikirim dari Dart supaya mengikuti bahasa aplikasi.
 */
class DeviceKeyHandler(private val activity: Activity) : MethodChannel.MethodCallHandler {
    private val prefs = activity.getSharedPreferences("kunci_perangkat", Context.MODE_PRIVATE)
    private val keyStore = KeyStore.getInstance(STORE).apply { load(null) }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "exists" -> result.success(prefs.contains(DATA))
            "clear" -> {
                clear()
                result.success(null)
            }
            "read", "write" -> {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || !isSecure()) {
                    result.error(if (call.method == "read") BROKEN else UNAVAILABLE, null, null)
                } else if (call.method == "read") {
                    read(call, result)
                } else {
                    write(call, result)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun isSecure() =
        activity.getSystemService(KeyguardManager::class.java).isDeviceSecure

    private fun clear() {
        prefs.edit().clear().commit()
        keyStore.deleteEntry(ALIAS)
    }

    private fun read(call: MethodCall, result: MethodChannel.Result) {
        val cipher = Cipher.getInstance(ALGORITHM)
        val data: ByteArray
        try {
            data = decode(DATA)
            cipher.init(
                Cipher.DECRYPT_MODE,
                keyStore.getKey(ALIAS, null) as SecretKey,
                GCMParameterSpec(128, decode(IV)),
            )
        } catch (e: Exception) {
            return result.error(BROKEN, e.toString(), null)
        }
        authenticate(cipher, call, result) {
            try {
                result.success(String(it.doFinal(data), Charsets.UTF_8))
            } catch (e: Exception) {
                result.error(BROKEN, e.toString(), null)
            }
        }
    }

    private fun write(call: MethodCall, result: MethodChannel.Result) {
        val cipher = Cipher.getInstance(ALGORITHM)
        try {
            clear()
            cipher.init(Cipher.ENCRYPT_MODE, newKey())
        } catch (e: Exception) {
            // Android 9 dan 10 menolak bila belum ada sidik jari terdaftar.
            return result.error(UNAVAILABLE, e.toString(), null)
        }
        authenticate(cipher, call, result) {
            try {
                val data = it.doFinal(call.argument<String>("value")!!.toByteArray(Charsets.UTF_8))
                prefs.edit()
                    .putString(DATA, Base64.encodeToString(data, Base64.NO_WRAP))
                    .putString(IV, Base64.encodeToString(it.iv, Base64.NO_WRAP))
                    .commit()
                result.success(null)
            } catch (e: Exception) {
                result.error(BROKEN, e.toString(), null)
            }
        }
    }

    private fun decode(name: String) = Base64.decode(prefs.getString(name, null)!!, Base64.NO_WRAP)

    private fun newKey(): SecretKey {
        val spec = KeyGenParameterSpec.Builder(
            ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setUserAuthenticationRequired(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            spec.setUserAuthenticationParameters(
                0,
                KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL,
            )
        }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE).run {
            init(spec.build())
            generateKey()
        }
    }

    private fun authenticate(
        cipher: Cipher,
        call: MethodCall,
        result: MethodChannel.Result,
        onSuccess: (Cipher) -> Unit,
    ) {
        val executor = activity.mainExecutor
        val prompt = BiometricPrompt.Builder(activity)
            .setTitle(call.argument<String>("title")!!)
            .setSubtitle(call.argument<String>("subtitle")!!)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            prompt.setAllowedAuthenticators(BIOMETRIC_STRONG or DEVICE_CREDENTIAL)
        } else {
            prompt.setNegativeButton(call.argument<String>("cancel")!!, executor) { _, _ ->
                result.error(CANCELLED, null, null)
            }
        }
        prompt.build().authenticate(
            BiometricPrompt.CryptoObject(cipher),
            CancellationSignal(),
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) =
                    onSuccess(cipher)

                override fun onAuthenticationError(code: Int, message: CharSequence?) =
                    result.error(CANCELLED, "$code $message", null)
            },
        )
    }

    private companion object {
        const val STORE = "AndroidKeyStore"
        const val ALIAS = "sambung-kunci-brankas"
        const val ALGORITHM = "AES/GCM/NoPadding"
        const val DATA = "data"
        const val IV = "iv"
        const val CANCELLED = "batal"
        const val UNAVAILABLE = "tidak_tersedia"
        const val BROKEN = "rusak"
    }
}
