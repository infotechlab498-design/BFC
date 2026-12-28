package com.example.data.supabase

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Android Keystore AES-256-GCM encrypted session store for Supabase Auth JWT tokens.
 * Tokens are encrypted at rest and never logged or exposed outside authenticated API headers.
 */
class SupabaseSessionStore(context: Context) {
  private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

  @Volatile
  private var cached: SupabaseSession? = loadFromPrefs()

  fun currentSession(): SupabaseSession? = cached

  fun save(session: SupabaseSession) {
    cached = session
    prefs.edit()
      .putString(KEY_ACCESS_TOKEN, encrypt(session.accessToken))
      .putString(KEY_REFRESH_TOKEN, encrypt(session.refreshToken))
      .putLong(KEY_EXPIRES_AT, session.expiresAtEpochSec)
      .putString(KEY_USER_ID, session.userId)
      .putString(KEY_EMAIL, session.email)
      .putString(KEY_FULL_NAME, session.fullName)
      .putString(KEY_PHONE, session.phone)
      .putString(KEY_ROLE, session.role)
      .putString(KEY_MERCHANT_ID, session.merchantId)
      .putString(KEY_RIDER_ID, session.riderId)
      .apply()
  }

  fun clear() {
    cached = null
    prefs.edit().clear().apply()
  }

  private fun loadFromPrefs(): SupabaseSession? {
    val rawAccess = prefs.getString(KEY_ACCESS_TOKEN, null) ?: return null
    val rawRefresh = prefs.getString(KEY_REFRESH_TOKEN, null) ?: return null
    val userId = prefs.getString(KEY_USER_ID, null) ?: return null
    val access = decrypt(rawAccess) ?: run {
      // Corrupt or invalidated Keystore key (e.g. backup restore) -> wipe session cleanly
      prefs.edit().clear().apply()
      return null
    }
    val refresh = decrypt(rawRefresh) ?: run {
      prefs.edit().clear().apply()
      return null
    }
    return SupabaseSession(
      accessToken = access,
      refreshToken = refresh,
      expiresAtEpochSec = prefs.getLong(KEY_EXPIRES_AT, 0L),
      userId = userId,
      email = prefs.getString(KEY_EMAIL, "") ?: "",
      fullName = prefs.getString(KEY_FULL_NAME, "BFC Customer") ?: "BFC Customer",
      phone = prefs.getString(KEY_PHONE, "") ?: "",
      role = prefs.getString(KEY_ROLE, "CUSTOMER") ?: "CUSTOMER",
      merchantId = prefs.getString(KEY_MERCHANT_ID, null),
      riderId = prefs.getString(KEY_RIDER_ID, null),
    )
  }

  private fun getOrCreateSecretKey(): SecretKey {
    val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
    val existing = keyStore.getKey(KEY_ALIAS, null) as? SecretKey
    if (existing != null) return existing

    val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
    val spec = KeyGenParameterSpec.Builder(
      KEY_ALIAS,
      KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
    )
      .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
      .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
      .setKeySize(256)
      .build()
    generator.init(spec)
    return generator.generateKey()
  }

  private fun encrypt(plaintext: String): String {
    if (plaintext.isEmpty()) return ""
    return try {
      val cipher = Cipher.getInstance(TRANSFORMATION)
      cipher.init(Cipher.ENCRYPT_MODE, getOrCreateSecretKey())
      val iv = cipher.iv
      val ciphertext = cipher.doFinal(plaintext.toByteArray(Charsets.UTF_8))
      val ivB64 = Base64.encodeToString(iv, Base64.NO_WRAP)
      val ctB64 = Base64.encodeToString(ciphertext, Base64.NO_WRAP)
      "$ENC_PREFIX$ivB64:$ctB64"
    } catch (_: Exception) {
      // Do not persist plaintext tokens if Keystore fails
      ""
    }
  }

  private fun decrypt(stored: String): String? {
    if (stored.isEmpty()) return null
    if (!stored.startsWith(ENC_PREFIX)) return null
    return try {
      val payload = stored.removePrefix(ENC_PREFIX)
      val parts = payload.split(":")
      if (parts.size != 2) return null
      val iv = Base64.decode(parts[0], Base64.NO_WRAP)
      val ct = Base64.decode(parts[1], Base64.NO_WRAP)
      val cipher = Cipher.getInstance(TRANSFORMATION)
      cipher.init(Cipher.DECRYPT_MODE, getOrCreateSecretKey(), GCMParameterSpec(128, iv))
      String(cipher.doFinal(ct), Charsets.UTF_8)
    } catch (_: Exception) {
      null
    }
  }

  private companion object {
    const val ANDROID_KEYSTORE = "AndroidKeyStore"
    const val KEY_ALIAS = "bfc_supabase_session_aes_key"
    const val TRANSFORMATION = "AES/GCM/NoPadding"
    const val ENC_PREFIX = "enc_v1:"
    const val PREFS_NAME = "bfc_supabase_session"
    const val KEY_ACCESS_TOKEN = "access_token"
    const val KEY_REFRESH_TOKEN = "refresh_token"
    const val KEY_EXPIRES_AT = "expires_at"
    const val KEY_USER_ID = "user_id"
    const val KEY_EMAIL = "email"
    const val KEY_FULL_NAME = "full_name"
    const val KEY_PHONE = "phone"
    const val KEY_ROLE = "role"
    const val KEY_MERCHANT_ID = "merchant_id"
    const val KEY_RIDER_ID = "rider_id"
  }
}
