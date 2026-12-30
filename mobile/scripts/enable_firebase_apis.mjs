import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { getAccessToken, getGlobalDefaultAccount } = require("C:/nvm4w/nodejs/node_modules/firebase-tools/lib/auth.js");
const scopes = require("C:/nvm4w/nodejs/node_modules/firebase-tools/lib/scopes.js");

const projectId = process.argv[2] || "bfc-pk-app";
const services = [
  "firestore.googleapis.com",
  "firebase.googleapis.com",
  "fcm.googleapis.com",
  "firebaserules.googleapis.com",
  "cloudfunctions.googleapis.com",
  "cloudbuild.googleapis.com",
  "artifactregistry.googleapis.com",
  "run.googleapis.com",
  "eventarc.googleapis.com",
  "pubsub.googleapis.com",
  "storage.googleapis.com",
];

const account = getGlobalDefaultAccount();
const tokenResult = await getAccessToken(account?.tokens?.refresh_token, [
  scopes.CLOUD_PLATFORM,
]);
const accessToken = tokenResult?.access_token;
if (!accessToken) {
  throw new Error("Firebase CLI is not authenticated.");
}

for (const service of services) {
  const response = await fetch(
    `https://serviceusage.googleapis.com/v1/projects/${projectId}/services/${service}:enable`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: "{}",
    },
  );
  const body = await response.text();
  console.log(`${service}: ${response.status} ${body.slice(0, 180).replace(/\s+/g, " ")}`);
}
