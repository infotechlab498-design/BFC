import { readFileSync } from "node:fs";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { getAccessToken, getGlobalDefaultAccount } = require(
  "C:/nvm4w/nodejs/node_modules/firebase-tools/lib/auth.js",
);
const scopes = require("C:/nvm4w/nodejs/node_modules/firebase-tools/lib/scopes.js");

const projectId = process.argv[2] || "bfc-pk-app";
const catalog = JSON.parse(
  readFileSync(new URL("../firebase/seed/public_catalog.json", import.meta.url), "utf8"),
);

function toValue(value) {
  if (value === null || value === undefined) return { nullValue: null };
  if (typeof value === "string") return { stringValue: value };
  if (typeof value === "boolean") return { booleanValue: value };
  if (typeof value === "number") {
    return Number.isInteger(value) ? { integerValue: String(value) } : { doubleValue: value };
  }
  if (Array.isArray(value)) {
    return { arrayValue: { values: value.map(toValue) } };
  }
  if (typeof value === "object") {
    return {
      mapValue: {
        fields: Object.fromEntries(
          Object.entries(value).map(([key, nested]) => [key, toValue(nested)]),
        ),
      },
    };
  }
  return { stringValue: String(value) };
}

const account = getGlobalDefaultAccount();
const tokenResult = await getAccessToken(account?.tokens?.refresh_token, [
  scopes.CLOUD_PLATFORM,
]);
const accessToken = tokenResult?.access_token;
if (!accessToken) {
  throw new Error("Firebase CLI is not authenticated.");
}

async function writeDoc(path, data) {
  const fields = Object.fromEntries(
    Object.entries(data).map(([key, value]) => [key, toValue(value)]),
  );
  const response = await fetch(
    `https://firestore.googleapis.com/v1/projects/${projectId}/databases/(default)/documents/${path}`,
    {
      method: "PATCH",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ fields }),
    },
  );
  const body = await response.text();
  if (!response.ok) {
    throw new Error(`Failed to write ${path}: ${response.status} ${body}`);
  }
  console.log(`Wrote ${path}`);
}

await writeDoc("public_catalog/current", catalog);
await writeDoc("public_health/status", {
  ok: true,
  catalog_source: catalog.source || "seed",
  product_count: Array.isArray(catalog.products) ? catalog.products.length : 0,
  updated_at: catalog.updated_at || new Date().toISOString(),
});
