// Supabase Edge Function: calculate-route-distance
// Server-side road-route distance provider interface.
// NEVER fabricates API keys, endpoints, or straight-line Haversine fallback distances.
//
// Required Supabase Edge Function Secrets (when enabling live routing):
//   ROUTE_DISTANCE_PROVIDER = "GOOGLE_ROUTES" | "ORS" | "MAPBOX_DIRECTIONS"
//   ROUTE_DISTANCE_API_KEY  = "<your provider secret key>"

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";

interface RouteDistanceRequest {
  origin_lat: number;
  origin_lng: number;
  destination_lat: number;
  destination_lng: number;
}

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Content-Type": "application/json",
};

function isValidCoord(lat: unknown, lng: unknown): boolean {
  return (
    typeof lat === "number" &&
    typeof lng === "number" &&
    Number.isFinite(lat) &&
    Number.isFinite(lng) &&
    lat >= -90 &&
    lat <= 90 &&
    lng >= -180 &&
    lng <= 180
  );
}

serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }

  if (req.method !== "POST") {
    return new Response(
      JSON.stringify({ status: "METHOD_NOT_ALLOWED", route_distance_km: null }),
      { status: 405, headers: CORS_HEADERS },
    );
  }

  const provider = (Deno.env.get("ROUTE_DISTANCE_PROVIDER") ?? "").trim().toUpperCase();
  const apiKey = (Deno.env.get("ROUTE_DISTANCE_API_KEY") ?? "").trim();

  if (!provider || !apiKey) {
    return new Response(
      JSON.stringify({
        status: "ROUTE_PROVIDER_NOT_CONFIGURED",
        provider: "UNCONFIGURED",
        route_distance_km: null,
        message:
          "Road-route distance provider is not configured. Set ROUTE_DISTANCE_PROVIDER and ROUTE_DISTANCE_API_KEY in Supabase Edge Function secrets.",
      }),
      { status: 503, headers: CORS_HEADERS },
    );
  }

  let body: RouteDistanceRequest;
  try {
    body = await req.json();
  } catch {
    return new Response(
      JSON.stringify({ status: "INVALID_JSON", route_distance_km: null }),
      { status: 400, headers: CORS_HEADERS },
    );
  }

  if (
    !isValidCoord(body.origin_lat, body.origin_lng) ||
    !isValidCoord(body.destination_lat, body.destination_lng)
  ) {
    return new Response(
      JSON.stringify({ status: "INVALID_COORDINATES", route_distance_km: null }),
      { status: 400, headers: CORS_HEADERS },
    );
  }

  // Provider-specific adapters return road-route distance in kilometers rounded to 2 decimals.
  try {
    if (provider === "GOOGLE_ROUTES") {
      const resp = await fetch("https://routes.googleapis.com/directions/v2:computeRoutes", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-Goog-Api-Key": apiKey,
          "X-Goog-FieldMask": "routes.distanceMeters,routes.duration",
        },
        body: JSON.stringify({
          origin: { location: { latLng: { latitude: body.origin_lat, longitude: body.origin_lng } } },
          destination: { location: { latLng: { latitude: body.destination_lat, longitude: body.destination_lng } } },
          travelMode: "TWO_WHEELER",
          routingPreference: "TRAFFIC_UNAWARE",
        }),
      });
      if (!resp.ok) {
        return new Response(
          JSON.stringify({ status: "PROVIDER_ERROR", provider, route_distance_km: null }),
          { status: 502, headers: CORS_HEADERS },
        );
      }
      const data = await resp.json();
      const meters = data?.routes?.[0]?.distanceMeters;
      if (typeof meters !== "number" || !Number.isFinite(meters) || meters < 0) {
        return new Response(
          JSON.stringify({ status: "NO_ROUTE_FOUND", provider, route_distance_km: null }),
          { status: 422, headers: CORS_HEADERS },
        );
      }
      const km = Math.round((meters / 1000) * 100) / 100;
      return new Response(
        JSON.stringify({ status: "OK", provider, route_distance_km: km }),
        { status: 200, headers: CORS_HEADERS },
      );
    }

    if (provider === "ORS") {
      const resp = await fetch("https://api.openrouteservice.org/v2/directions/driving-car", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Authorization": apiKey,
        },
        body: JSON.stringify({
          coordinates: [
            [body.origin_lng, body.origin_lat],
            [body.destination_lng, body.destination_lat],
          ],
        }),
      });
      if (!resp.ok) {
        return new Response(
          JSON.stringify({ status: "PROVIDER_ERROR", provider, route_distance_km: null }),
          { status: 502, headers: CORS_HEADERS },
        );
      }
      const data = await resp.json();
      const meters = data?.routes?.[0]?.summary?.distance;
      if (typeof meters !== "number" || !Number.isFinite(meters) || meters < 0) {
        return new Response(
          JSON.stringify({ status: "NO_ROUTE_FOUND", provider, route_distance_km: null }),
          { status: 422, headers: CORS_HEADERS },
        );
      }
      const km = Math.round((meters / 1000) * 100) / 100;
      return new Response(
        JSON.stringify({ status: "OK", provider, route_distance_km: km }),
        { status: 200, headers: CORS_HEADERS },
      );
    }

    return new Response(
      JSON.stringify({
        status: "UNSUPPORTED_PROVIDER",
        provider,
        route_distance_km: null,
        message: "Supported values: GOOGLE_ROUTES, ORS.",
      }),
      { status: 501, headers: CORS_HEADERS },
    );
  } catch (err) {
    return new Response(
      JSON.stringify({
        status: "ROUTING_EXCEPTION",
        provider,
        route_distance_km: null,
        message: err instanceof Error ? err.message : "Unknown routing error",
      }),
      { status: 502, headers: CORS_HEADERS },
    );
  }
});
