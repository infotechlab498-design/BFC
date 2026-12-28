package com.example.data.supabase

import com.squareup.moshi.Moshi
import com.squareup.moshi.kotlin.reflect.KotlinJsonAdapterFactory
import okhttp3.Authenticator
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import okhttp3.Route
import okhttp3.logging.HttpLoggingInterceptor
import retrofit2.Retrofit
import retrofit2.converter.moshi.MoshiConverterFactory
import java.util.concurrent.TimeUnit

object SupabaseClientProvider {
  private const val RETRY_HEADER = "X-Bfc-Auth-Retry"
  private val JSON_MEDIA_TYPE = "application/json".toMediaType()
  private val refreshLock = Any()

  fun createApiService(sessionStore: SupabaseSessionStore): SupabaseApiService {
    val moshi = Moshi.Builder()
      .addLast(KotlinJsonAdapterFactory())
      .build()

    // Keep HTTP logging NONE so auth passwords & JWT tokens are never leaked to logcat
    val logging = HttpLoggingInterceptor().apply {
      level = HttpLoggingInterceptor.Level.NONE
    }

    // Separate bare client solely for token refresh so it never recurses into the Authenticator
    val refreshHttpClient = OkHttpClient.Builder()
      .connectTimeout(12, TimeUnit.SECONDS)
      .readTimeout(15, TimeUnit.SECONDS)
      .addInterceptor(logging)
      .build()
    val refreshReqAdapter = moshi.adapter(SupabaseRefreshRequest::class.java)
    val authRespAdapter = moshi.adapter(SupabaseAuthResponse::class.java)

    val tokenAuthenticator = Authenticator { _: Route?, response: Response ->
      // Only handle auth retries once and skip GoTrue auth endpoints themselves
      val path = response.request.url.encodedPath
      if (path.contains("/auth/v1/") || response.request.header(RETRY_HEADER) != null) {
        return@Authenticator null
      }

      val requestBearer = response.request.header("Authorization")?.removePrefix("Bearer ")?.trim()
      synchronized(refreshLock) {
        val current = sessionStore.currentSession() ?: return@Authenticator null
        // Another thread may already have refreshed the token while we waited on refreshLock
        if (current.accessToken.isNotBlank() && current.accessToken != requestBearer) {
          return@Authenticator response.request.newBuilder()
            .header("Authorization", "Bearer ${current.accessToken}")
            .header(RETRY_HEADER, "1")
            .build()
        }

        if (current.refreshToken.isBlank()) {
          sessionStore.clear()
          return@Authenticator null
        }

        val refreshed = try {
          val payload = refreshReqAdapter.toJson(SupabaseRefreshRequest(current.refreshToken))
          val refreshReq = Request.Builder()
            .url("${SupabaseConfig.projectUrl}/auth/v1/token?grant_type=refresh_token")
            .header("apikey", SupabaseConfig.anonKey)
            .header("Content-Type", "application/json")
            .post(payload.toRequestBody(JSON_MEDIA_TYPE))
            .build()
          refreshHttpClient.newCall(refreshReq).execute().use { resp ->
            if (!resp.isSuccessful) {
              null
            } else {
              val bodyStr = resp.body?.string().orEmpty()
              authRespAdapter.fromJson(bodyStr)
            }
          }
        } catch (_: Exception) {
          null
        }

        val newAccess = refreshed?.accessToken
        if (newAccess.isNullOrBlank()) {
          sessionStore.clear()
          return@Authenticator null
        }

        val updated = current.copy(
          accessToken = newAccess,
          refreshToken = refreshed.refreshToken ?: current.refreshToken,
          expiresAtEpochSec = (System.currentTimeMillis() / 1000L) + refreshed.expiresIn,
        )
        sessionStore.save(updated)

        response.request.newBuilder()
          .header("Authorization", "Bearer $newAccess")
          .header(RETRY_HEADER, "1")
          .build()
      }
    }

    val okHttp = OkHttpClient.Builder()
      .connectTimeout(15, TimeUnit.SECONDS)
      .readTimeout(20, TimeUnit.SECONDS)
      .writeTimeout(20, TimeUnit.SECONDS)
      .addInterceptor { chain ->
        val session = sessionStore.currentSession()
        val clientKey = SupabaseConfig.anonKey
        val accessToken = session?.accessToken?.takeIf { it.isNotBlank() }

        val requestContentType = chain.request().header("Content-Type")
          ?: chain.request().body?.contentType()?.toString()

        val builder = chain.request().newBuilder()
          .header("apikey", clientKey)
          .header("Accept", "application/json")
        if (requestContentType.isNullOrBlank()) {
          builder.header("Content-Type", "application/json")
        }

        // New Supabase publishable keys (sb_publishable_*) are opaque, not JWTs:
        // only attach Authorization: Bearer for a real user JWT or legacy eyJ anon JWT.
        val bearer = accessToken ?: clientKey.takeIf { it.startsWith("eyJ") }
        if (bearer != null) {
          builder.header("Authorization", "Bearer $bearer")
        }

        chain.proceed(builder.build())
      }
      .authenticator(tokenAuthenticator)
      .addInterceptor(logging)
      .build()

    return Retrofit.Builder()
      .baseUrl(SupabaseConfig.baseUrlWithSlash)
      .client(okHttp)
      .addConverterFactory(MoshiConverterFactory.create(moshi))
      .build()
      .create(SupabaseApiService::class.java)
  }
}
