const PROJECT_ID = "alpha-86532";
const ISSUER = `https://securetoken.google.com/${PROJECT_ID}`;
const JWKS_URL = "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";

export function getAllowedPublishSources(roomFields = {}, memberFields = {}) {
  const sources = [];
  if (memberFields.isSpeaker?.booleanValue === true) sources.push("microphone");
  if (roomFields.videoChat?.booleanValue === true && memberFields.cameraAllowed?.booleanValue === true && memberFields.isSpeaker?.booleanValue === true) {
    sources.push("camera");
  }
  return sources;
}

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
      return json({ service: "alpha-api", status: "ok", migration: "livekit-token-stage" }, 200, headers);
    }

    if (request.method === "POST" && url.pathname === "/v1/livekit/token") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let user;
      try { user = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      if (!env.LIVEKIT_URL || !env.LIVEKIT_API_KEY || !env.LIVEKIT_API_SECRET) {
        return json({ error: "livekit_not_configured" }, 503, headers);
      }
      let body;
      try { body = await request.json(); }
      catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const roomId = body && body.roomId;
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId)) {
        return json({ error: "invalid_room_id" }, 400, headers);
      }
      const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
      const encodedRoom = encodeURIComponent(roomId);
      const encodedUid = encodeURIComponent(user.uid);
      const authHeader = { authorization: "Bearer " + match[1] };
      const roomUrl = base + "/rooms/" + encodedRoom;
      const memberUrl = roomUrl + "/participants/" + encodedUid;
      const pair = await Promise.all([
        fetch(roomUrl, { headers: authHeader }),
        fetch(memberUrl, { headers: authHeader }),
      ]);
      if (pair[0].status === 404 || pair[1].status === 404) {
        return json({ error: "room_membership_required" }, 403, headers);
      }
      if (!pair[0].ok || !pair[1].ok) return json({ error: "firestore_unavailable" }, 502, headers);
      const [roomDocument, memberDocument] = await Promise.all([pair[0].json(), pair[1].json()]);
      if (roomDocument.fields?.status?.stringValue !== "live") {
        return json({ error: "room_unavailable" }, 404, headers);
      }
      const publishSources = getAllowedPublishSources(roomDocument.fields || {}, memberDocument.fields || {});
      const now = Math.floor(Date.now() / 1000);
      const toBase64Url = (bytes) => {
        let binary = "";
        for (const byte of bytes) binary += String.fromCharCode(byte);
        return btoa(binary).replace(/=/g, "").replaceAll("+", "-").replaceAll("/", "_");
      };
      const encodeJson = (value) => toBase64Url(new TextEncoder().encode(JSON.stringify(value)));
      const jwtHeader = encodeJson({ alg: "HS256", typ: "JWT" });
      const jwtPayload = encodeJson({
        iss: env.LIVEKIT_API_KEY,
        sub: user.uid,
        nbf: now - 5,
        exp: now + 7200,
        video: { roomJoin: true, room: roomId, canPublish: publishSources.length > 0, canPublishSources: publishSources, canSubscribe: true, canPublishData: true },
      });
      const signingInput = jwtHeader + "." + jwtPayload;
      const key = await crypto.subtle.importKey(
        "raw", new TextEncoder().encode(env.LIVEKIT_API_SECRET),
        { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
      );
      const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(signingInput));
      return json({
        livekit_socket_url: env.LIVEKIT_URL,
        access_token: signingInput + "." + toBase64Url(new Uint8Array(signature)),
        myDocId: user.uid,
      }, 200, headers);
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
