package com.example.data.supabase

import java.math.BigDecimal
import java.math.RoundingMode
import retrofit2.HttpException

sealed interface RouteDistanceResult {
  data class Success(
    val provider: String,
    val routeDistanceKm: BigDecimal,
    val durationMinutes: Double?,
  ) : RouteDistanceResult

  data class Unconfigured(
    val status: String,
    val message: String,
  ) : RouteDistanceResult

  data class Error(
    val message: String,
  ) : RouteDistanceResult
}

/**
 * Abstraction for server-side road-route distance resolution.
 * Implementations MUST NEVER substitute straight-line Haversine distance as road-route distance.
 */
interface RouteDistanceProvider {
  suspend fun calculateRoadDistance(
    originLat: Double,
    originLng: Double,
    destinationLat: Double,
    destinationLng: Double,
  ): RouteDistanceResult
}

class EdgeRouteDistanceProvider(
  private val api: SupabaseApiService,
) : RouteDistanceProvider {
  override suspend fun calculateRoadDistance(
    originLat: Double,
    originLng: Double,
    destinationLat: Double,
    destinationLng: Double,
  ): RouteDistanceResult = try {
    val response = api.edgeCalculateRouteDistance(
      EdgeRouteDistanceRequest(
        originLat = originLat,
        originLng = originLng,
        destinationLat = destinationLat,
        destinationLng = destinationLng,
      ),
    )
    if (response.ok && response.routeDistanceKm != null && response.routeDistanceKm >= 0.0) {
      RouteDistanceResult.Success(
        provider = response.provider ?: "EXTERNAL_ROUTING",
        routeDistanceKm = BigDecimal.valueOf(response.routeDistanceKm).setScale(2, RoundingMode.HALF_UP),
        durationMinutes = response.durationMinutes,
      )
    } else {
      RouteDistanceResult.Unconfigured(
        status = response.status,
        message = response.message ?: "Road-route distance provider is not configured.",
      )
    }
  } catch (e: HttpException) {
    if (e.code() == 503) {
      RouteDistanceResult.Unconfigured(
        status = "ROUTE_PROVIDER_NOT_CONFIGURED",
        message = "Road-route distance provider is not configured on the backend yet.",
      )
    } else {
      RouteDistanceResult.Error("Route lookup failed (HTTP ${e.code()}).")
    }
  } catch (e: Exception) {
    RouteDistanceResult.Error(e.message ?: "Unable to reach route-distance service.")
  }
}
