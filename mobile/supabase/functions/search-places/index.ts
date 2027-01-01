// Supabase Edge Function: search-places
// Deploy with: supabase functions deploy search-places
//
// SECURITY: GOOGLE_MAPS_API_KEY stays in Edge secrets. Never put a Maps key
// in Flutter, browser assets, or client config.

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

type PlaceSuggestion = {
  label: string;
  name: string;
  city: string;
  latitude: number;
  longitude: number;
  source: string;
};

const searchHeaders = {
  Accept: "application/json",
  "Accept-Language": "en",
  "User-Agent": "BFC-Food/1.0 (location-search; infotechlab498@gmail.com)",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const authHeader = req.headers.get("Authorization") ?? "";
    if (!authHeader.startsWith("Bearer ")) {
      return jsonResponse({ error: "Missing bearer token" }, 401);
    }

    const body = req.method === "GET"
      ? Object.fromEntries(new URL(req.url).searchParams)
      : await req.json().catch(() => ({}));
    const query = String(body.query ?? body.q ?? "").trim();
    const limit = Math.min(8, Math.max(1, Number(body.limit ?? 8) || 8));
    const lat = Number(body.lat ?? 33.5651);
    const lng = Number(body.lng ?? 73.0169);
    if (query.length < 3) {
      return jsonResponse({ suggestions: [] });
    }

    const googleKey = (Deno.env.get("GOOGLE_MAPS_API_KEY") ?? "").trim();
    const collected: PlaceSuggestion[] = [];
    const tasks: Promise<PlaceSuggestion[]>[] = [
      searchNominatim(query, lat, lng, limit),
      searchPhoton(query, lat, lng, limit),
    ];
    if (googleKey) {
      tasks.push(searchGooglePlaces(query, googleKey, limit));
      tasks.push(searchGoogleGeocode(query, googleKey, limit));
    }
    const results = await Promise.allSettled(tasks);
    for (const result of results) {
      if (result.status === "fulfilled") collected.push(...result.value);
    }

    return jsonResponse({
      suggestions: uniquePlaces(collected).slice(0, limit),
      google_enabled: googleKey.length > 0,
    });
  } catch (error) {
    return jsonResponse(
      { error: error instanceof Error ? error.message : "Search failed" },
      500,
    );
  }
});

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function searchNominatim(
  query: string,
  lat: number,
  lng: number,
  limit: number,
): Promise<PlaceSuggestion[]> {
  const uri = new URL("https://nominatim.openstreetmap.org/search");
  uri.searchParams.set("q", query);
  uri.searchParams.set("format", "jsonv2");
  uri.searchParams.set("addressdetails", "1");
  uri.searchParams.set("limit", String(limit));
  uri.searchParams.set("countrycodes", "pk");
  uri.searchParams.set("accept-language", "en");
  uri.searchParams.set(
    "viewbox",
    `${lng - 0.45},${lat + 0.35},${lng + 0.45},${lat - 0.35}`,
  );
  let response: Response;
  try {
    response = await fetch(uri, { headers: searchHeaders });
  } catch (error) {
    console.error("nominatim fetch failed", error);
    return [];
  }
  if (!response.ok) {
    console.error("nominatim status", response.status);
    return [];
  }
  let rows: unknown;
  try {
    rows = await response.json();
  } catch (error) {
    console.error("nominatim json failed", error);
    return [];
  }
  if (!Array.isArray(rows)) return [];
  const suggestions: PlaceSuggestion[] = [];
  for (const item of rows) {
    const row = item as Record<string, unknown> & { address?: Record<string, unknown> };
    const latitude = Number(row?.lat);
    const longitude = Number(row?.lon);
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) continue;
    const address = row?.address ?? {};
    const name = firstText([
      row?.name,
      address.suburb,
      address.neighbourhood,
      address.road,
      address.city,
    ]);
    if (!name) continue;
    suggestions.push({
      label: firstText([row?.display_name, name]),
      name,
      city: cleanCity(firstText([
        address.city,
        address.town,
        address.municipality,
        address.county,
        address.state,
      ])),
      latitude,
      longitude,
      source: "openstreetmap",
    });
  }
  return suggestions;
}

async function searchPhoton(
  query: string,
  lat: number,
  lng: number,
  limit: number,
): Promise<PlaceSuggestion[]> {
  const uri = new URL("https://photon.komoot.io/api/");
  uri.searchParams.set("q", query);
  uri.searchParams.set("limit", String(limit));
  uri.searchParams.set("lang", "en");
  uri.searchParams.set("lat", String(lat));
  uri.searchParams.set("lon", String(lng));
  let response: Response;
  try {
    response = await fetch(uri, { headers: searchHeaders });
  } catch (error) {
    console.error("photon fetch failed", error);
    return [];
  }
  if (!response.ok) {
    console.error("photon status", response.status);
    return [];
  }
  let payload: { features?: unknown };
  try {
    payload = await response.json();
  } catch (error) {
    console.error("photon json failed", error);
    return [];
  }
  const features = Array.isArray(payload?.features) ? payload.features : [];
  const suggestions: PlaceSuggestion[] = [];
  for (const feature of features) {
    const coordinates = feature?.geometry?.coordinates;
    if (!Array.isArray(coordinates) || coordinates.length < 2) continue;
    const longitude = Number(coordinates[0]);
    const latitude = Number(coordinates[1]);
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) continue;
    const properties = feature?.properties ?? {};
    const name = firstText([
      properties.name,
      properties.street,
      properties.district,
      properties.city,
    ]);
    if (!name) continue;
    const city = cleanCity(firstText([
      properties.city,
      properties.county,
      properties.state,
    ]));
    suggestions.push({
      label: [name, city, properties.state].filter(Boolean).join(", "),
      name,
      city,
      latitude,
      longitude,
      source: "openstreetmap",
    });
  }
  return suggestions;
}

async function searchGooglePlaces(
  query: string,
  key: string,
  limit: number,
): Promise<PlaceSuggestion[]> {
  const uri = new URL("https://maps.googleapis.com/maps/api/place/textsearch/json");
  uri.searchParams.set("query", query);
  uri.searchParams.set("key", key);
  uri.searchParams.set("region", "pk");
  uri.searchParams.set("language", "en");
  const response = await fetch(uri);
  if (!response.ok) return [];
  const payload = await response.json();
  if (payload?.status !== "OK" || !Array.isArray(payload.results)) return [];
  return payload.results.slice(0, limit).flatMap((row: Record<string, unknown>) => {
    const location = (row.geometry as { location?: { lat?: number; lng?: number } } | undefined)
      ?.location;
    const latitude = Number(location?.lat);
    const longitude = Number(location?.lng);
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return [];
    const name = firstText([row.name, row.formatted_address]);
    const label = firstText([row.formatted_address, name]);
    if (!name || !label) return [];
    return [{
      label,
      name,
      city: cityFromGoogle(row),
      latitude,
      longitude,
      source: "google",
    }];
  });
}

async function searchGoogleGeocode(
  query: string,
  key: string,
  limit: number,
): Promise<PlaceSuggestion[]> {
  const uri = new URL("https://maps.googleapis.com/maps/api/geocode/json");
  uri.searchParams.set("address", query);
  uri.searchParams.set("key", key);
  uri.searchParams.set("region", "pk");
  uri.searchParams.set("language", "en");
  const response = await fetch(uri);
  if (!response.ok) return [];
  const payload = await response.json();
  if (payload?.status !== "OK" || !Array.isArray(payload.results)) return [];
  return payload.results.slice(0, limit).flatMap((row: Record<string, unknown>) => {
    const location = (row.geometry as { location?: { lat?: number; lng?: number } } | undefined)
      ?.location;
    const latitude = Number(location?.lat);
    const longitude = Number(location?.lng);
    if (!Number.isFinite(latitude) || !Number.isFinite(longitude)) return [];
    const label = firstText([row.formatted_address]);
    if (!label) return [];
    return [{
      label,
      name: label.split(",")[0].trim(),
      city: cityFromGoogle(row),
      latitude,
      longitude,
      source: "google",
    }];
  });
}

function cityFromGoogle(row: Record<string, unknown>) {
  const components = Array.isArray(row.address_components)
    ? row.address_components
    : [];
  for (const component of components) {
    const types = Array.isArray((component as { types?: unknown }).types)
      ? (component as { types: unknown[] }).types
      : [];
    if (types.includes("locality")) {
      return cleanCity(String((component as { long_name?: unknown }).long_name ?? ""));
    }
  }
  return "";
}

function uniquePlaces(items: PlaceSuggestion[]) {
  const seen = new Set<string>();
  const unique: PlaceSuggestion[] = [];
  for (const item of items) {
    const key = `${item.latitude.toFixed(5)},${item.longitude.toFixed(5)}`;
    if (seen.has(key)) continue;
    seen.add(key);
    unique.push(item);
  }
  return unique;
}

function cleanCity(raw: string) {
  return raw
    .replace(/^Metropolitan Corporation\s+/i, "")
    .replace(/\s+District$/i, "")
    .replace(/\s+Tehsil$/i, "")
    .trim();
}

function firstText(values: unknown[]) {
  for (const value of values) {
    const text = String(value ?? "").trim();
    if (text) return text;
  }
  return "";
}
