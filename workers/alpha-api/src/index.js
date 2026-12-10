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


function base64Url(bytes) {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replaceAll("+", "-").replaceAll("/", "_");
}

async function mintLiveKitToken(env, uid, roomId, roomFields, memberFields) {
  const now = Math.floor(Date.now() / 1000);
  const encodeJson = (value) => base64Url(new TextEncoder().encode(JSON.stringify(value)));
  const publishSources = getAllowedPublishSources(roomFields, memberFields);
  const header = encodeJson({ alg: "HS256", typ: "JWT" });
  const payload = encodeJson({
    iss: env.LIVEKIT_API_KEY, sub: uid, nbf: now - 5, exp: now + 7200,
    video: { roomJoin: true, room: roomId, canPublish: publishSources.length > 0,
      canPublishSources: publishSources, canSubscribe: true, canPublishData: true },
  });
  const input = header + "." + payload;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(env.LIVEKIT_API_SECRET),
    { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(input));
  return { livekit_socket_url: env.LIVEKIT_URL, access_token: input + "." + base64Url(new Uint8Array(signature)), myDocId: uid };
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


    if (request.method === "POST" && url.pathname === "/v1/rooms/join") {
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
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const roomId = body?.roomId;
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId)) {
        return json({ error: "invalid_room_id" }, 400, headers);
      }
      const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
      const roomUrl = base + "/rooms/" + encodeURIComponent(roomId);
      const memberUrl = roomUrl + "/participants/" + encodeURIComponent(user.uid);
      const profileUrl = base + "/users/" + encodeURIComponent(user.uid);
      const authHeader = { authorization: "Bearer " + match[1] };
      const [roomResponse, memberResponse, profileResponse] = await Promise.all([
        fetch(roomUrl, { headers: authHeader }), fetch(memberUrl, { headers: authHeader }),
        fetch(profileUrl, { headers: authHeader }),
      ]);
      if (roomResponse.status === 404) return json({ error: "room_unavailable" }, 404, headers);
      if (!roomResponse.ok) return json({ error: "firestore_unavailable" }, 502, headers);
      const roomDocument = await roomResponse.json();
      const roomFields = roomDocument.fields || {};
      if (roomFields.status?.stringValue !== "live") return json({ error: "room_unavailable" }, 404, headers);
      if (memberResponse.ok) {
        const member = await memberResponse.json();
        return json(await mintLiveKitToken(env, user.uid, roomId, roomFields, member.fields || {}), 200, headers);
      }
      if (memberResponse.status !== 404) return json({ error: "firestore_unavailable" }, 502, headers);
      if (!profileResponse.ok) return json({ error: "profile_unavailable" }, 412, headers);
      if (roomFields.isLocked?.booleanValue === true) return json({ error: "room_locked" }, 403, headers);
      const count = Number(roomFields.participantCount?.integerValue || roomFields.participantCount?.doubleValue || 0);
      const capacity = Number(roomFields.capacity?.integerValue || roomFields.capacity?.doubleValue || 4);
      if (!Number.isSafeInteger(count) || !Number.isSafeInteger(capacity) || count < 0 || count >= capacity) {
        return json({ error: "room_full" }, 409, headers);
      }
      const profile = await profileResponse.json();
      const profileFields = profile.fields || {};
      const expiry = profileFields.plusExpiresAt?.timestampValue ? Date.parse(profileFields.plusExpiresAt.timestampValue) : 0;
      const plus = profileFields.plusActive?.booleanValue === true && expiry > Date.now();
      const alphaRoom = roomFields.roomType?.stringValue === "alpha" || roomFields.isSystemRoom?.booleanValue === true;
      const speakerSeconds = plus ? 500 : 300;
      const joinedAt = new Date().toISOString();
      const memberFields = {
        uid: { stringValue: user.uid }, isAdmin: { booleanValue: false }, isModerator: { booleanValue: false },
        isSpeaker: { booleanValue: alphaRoom }, isMicOn: { booleanValue: false },
        hasRequestedToBeSpeaker: { booleanValue: false }, joinedAt: { timestampValue: joinedAt },
      };
      if (alphaRoom) {
        memberFields.timeRemainingSeconds = { integerValue: String(speakerSeconds) };
        memberFields.speakerExpiresAt = { timestampValue: new Date(Date.now() + speakerSeconds * 1000).toISOString() };
      }
      const nextRoomFields = {
        participantCount: { integerValue: String(count + 1) }, updatedAt: { timestampValue: joinedAt },
      };
      const commit = await fetch(base + ":commit", {
        method: "POST", headers: { ...authHeader, "content-type": "application/json" },
        body: JSON.stringify({ writes: [
          { update: { name: memberUrl, fields: memberFields }, currentDocument: { exists: false } },
          { update: { name: roomUrl, fields: nextRoomFields }, updateMask: { fieldPaths: ["participantCount", "updatedAt"] }, currentDocument: { updateTime: roomDocument.updateTime } },
        ] }),
      });
      if (commit.status === 409 || commit.status === 400) return json({ error: "room_changed_retry" }, 409, headers);
      if (!commit.ok) return json({ error: "room_join_denied" }, 403, headers);
      try {
        return json(await mintLiveKitToken(env, user.uid, roomId, roomFields, memberFields), 200, headers);
      } catch (_) {
        return json({ error: "token_issue_failed_retry" }, 502, headers);
      }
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
      const token = await mintLiveKitToken(env, user.uid, roomId, roomDocument.fields || {}, memberDocument.fields || {});
      return json(token, 200, headers);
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
