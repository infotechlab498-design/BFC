package com.example.data.supabase

import com.example.BuildConfig

/**
 * Reads Supabase client configuration from BuildConfig (populated by the Secrets Gradle Plugin
 * from .env / AI Studio Secrets panel).
 *
 * SECURITY: Only the public/anon key belongs in the Android client.
 * NEVER add the Supabase service_role key to Android code or .env.
 */
object SupabaseConfig {
  private const val DEFAULT_SUPABASE_URL = "https://cweyhahqcggeeujvxbwd.supabase.co"
  private const val PLACEHOLDER_ANON_KEY = "MY_SUPABASE_ANON_KEY"

  val projectUrl: String
    get() {
      val raw = BuildConfig.SUPABASE_URL.trim().trimEnd('/')
      return if (raw.startsWith("https://")) raw else DEFAULT_SUPABASE_URL
    }

  val anonKey: String
    get() = BuildConfig.SUPABASE_ANON_KEY.trim()

  val isConfigured: Boolean
    get() = projectUrl.startsWith("https://") &&
      anonKey.isNotBlank() &&
      anonKey != PLACEHOLDER_ANON_KEY &&
      anonKey.length > 20

  val baseUrlWithSlash: String
    get() = "$projectUrl/"
}
