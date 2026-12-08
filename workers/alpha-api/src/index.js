const PROJECT_ID = "alpha-86532";
const ISSUER = `https://securetoken.google.com/${PROJECT_ID}`;
const JWKS_URL = "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";

function json(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", ...extraHeaders },
  });
}

function corsHeaders(origin, env) {
  const allowed = (env.ALLOWED_ORIGINS || "").split(",").map((v) => v.trim()).filter(Boolean);
  const permitted = allowed.includes(origin) ? origin : "";
  return permitted ? {
    "access-control-allow-origin": permitted,
    "access-control-allow-methods": "GET,POST,OPTIONS",
    "access-control-allow-headers": "authorization,content-type",
    "vary": "Origin",
  } : {};
}

async function verifyFirebaseIdToken(token) {
  const parts = token.split(".");
  if (parts.length !== 3) throw new Error("invalid_token");
  const decode = (value) => JSON.parse(atob(value.replace(/-/g, "+").replace(/_/g, "/")));
  const header = decode(parts[0]);
  const claims = decode(parts[1]);
  if (header.alg !== "RS256" || typeof header.kid !== "string") throw new Error("invalid_token");
  const response = await fetch(JWKS_URL);
  if (!response.ok) throw new Error("key_service_unavailable");
  const keys = await response.json();
  const jwk = keys.keys.find((key) => key.kid === header.kid && key.alg === "RS256");
  if (!jwk) throw new Error("invalid_token");
  const publicKey = await crypto.subtle.importKey(
    "jwk", jwk, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"],
  );
  const signature = Uint8Array.from(
    atob(parts[2].replace(/-/g, "+").replace(/_/g, "/")),
    (char) => char.charCodeAt(0),
  );
  const data = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
  const valid = await crypto.subtle.verify("RSASSA-PKCS1-v1_5", publicKey, signature, data);
  const now = Math.floor(Date.now() / 1000);
  if (!valid || claims.iss !== ISSUER || claims.aud !== PROJECT_ID ||
      typeof claims.sub !== "string" || !claims.sub ||
      !Number.isFinite(claims.exp) || claims.exp <= now ||
      !Number.isFinite(claims.iat) || claims.iat > now + 60 ||
      !Number.isFinite(claims.auth_time) || claims.auth_time > now + 60) {
    throw new Error("invalid_token");
  }
  return { uid: claims.sub, email: claims.email || null, emailVerified: claims.email_verified === true };
}

export default {
  async fetch(request, env) {
    const origin = request.headers.get("origin") || "";
    const headers = corsHeaders(origin, env);
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
    const url = new URL(request.url);
    if (request.method === "GET" && url.pathname === "/health") {
      return json({ service: "alpha-api", status: "ok", migration: "foundation-only" }, 200, headers);
    }
    if (request.method === "POST" && url.pathname === "/v1/session") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      try {
        const user = await verifyFirebaseIdToken(match[1]);
        return json({ authenticated: true, user }, 200, headers);
      } catch (_) {
        return json({ error: "unauthenticated" }, 401, headers);
      }
    }
    return json({ error: "not_found" }, 404, headers);
  },
};

export { verifyFirebaseIdToken };
