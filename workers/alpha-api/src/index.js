const PROJECT_ID = "alpha-86532";
import { handleGameRequest } from "./games.js";
import { handleVampireRequest } from "./vampire.js";
import { handleSpaceGameRequest } from "./space_game.js";
import { handleFriendRelationship, handleFriendRequest, handleRoomEconomyRequest } from "./room_economy.js";
import { handleFeedRequest } from "./feed.js";
const ISSUER = `https://securetoken.google.com/${PROJECT_ID}`;
const JWKS_URL = "https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com";

export function adminGrantRetryDelayMs(attempt) {
  const safeAttempt = Number.isInteger(attempt) ? Math.max(0, attempt) : 0;
  return Math.min(40 * (2 ** safeAttempt), 640);
}

export function isValidPrivateRoomCapacity(capacity) {
  return Number.isInteger(capacity) && capacity >= 1 && capacity <= 12;
}

export function isValidRoomCreationCapacity(roomType, capacity) {
  if (!Number.isInteger(capacity)) return false;
  return roomType === "private" ? capacity >= 1 && capacity <= 12 : [3, 4, 100].includes(capacity);
}

export function getAllowedPublishSources(roomFields = {}, memberFields = {}) {
  const sources = [];
  if (memberFields.isSpeaker?.booleanValue === true) sources.push("microphone");
  if (roomFields.videoChat?.booleanValue === true && memberFields.cameraAllowed?.booleanValue === true && memberFields.isSpeaker?.booleanValue === true) {
    sources.push("camera");
  }
  return sources;
}

export function canGrantRoomCameraPermission(roomFields = {}, allowed) {
  return allowed !== true || roomFields.videoChat?.booleanValue === true;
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


const ALPHA_ROOM_DEFINITIONS = [
  { id: "alpha_public_1", name: "Ortaya Karışık", capacity: 4, color: "5B2DA8" },
  { id: "alpha_public_2", name: "Yeni İnsanlar", capacity: 4, color: "E91E63" },
  { id: "alpha_public_3", name: "Serbest Sohbet", capacity: 6, color: "F59E0B" },
];

function pemToBytes(pem) {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const binary = atob(body);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

async function signJwt(payload, privateKeyPem, keyId) {
  const header = base64Url(new TextEncoder().encode(JSON.stringify({ alg: "RS256", typ: "JWT", ...(keyId ? { kid: keyId } : {}) })));
  const body = base64Url(new TextEncoder().encode(JSON.stringify(payload)));
  const input = header + "." + body;
  const key = await crypto.subtle.importKey("pkcs8", pemToBytes(privateKeyPem),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(input));
  return input + "." + base64Url(new Uint8Array(signature));
}

async function getGoogleAccessToken(env) {
  if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) throw new Error("firebase_admin_not_configured");
  const account = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT_JSON);
  if (!account.client_email || !account.private_key || account.project_id !== PROJECT_ID) throw new Error("invalid_service_account");
  const now = Math.floor(Date.now() / 1000);
  const assertion = await signJwt({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/datastore",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }, account.private_key, account.private_key_id);
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) throw new Error("google_oauth_failed");
  const data = await response.json();
  if (!data.access_token) throw new Error("google_oauth_missing_token");
  return data.access_token;
}

export function liveKitAdminGrants(path, body = {}) {
  if (path.endsWith("/ListRooms")) return { roomList: true };
  if (path.endsWith("/CreateRoom") || path.endsWith("/DeleteRoom")) return { roomCreate: true };
  if (typeof body.room !== "string" || !body.room) throw new Error("livekit_admin_room_required");
  return { roomAdmin: true, room: body.room };
}

async function liveKitAdminRequest(env, path, body) {
  const now = Math.floor(Date.now() / 1000);
  // LiveKit API secrets are symmetric HS256 secrets, not RSA private-key PEMs.
  // signJwt() is reserved for Firebase service-account RS256 assertions.
  const encode = (value) => base64Url(new TextEncoder().encode(JSON.stringify(value)));
  const input = encode({ alg: "HS256", typ: "JWT" }) + "." + encode({
    iss: env.LIVEKIT_API_KEY,
    nbf: now - 5,
    exp: now + 300,
    video: liveKitAdminGrants(path, body),
  });
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(env.LIVEKIT_API_SECRET),
    { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(input));
  const token = input + "." + base64Url(new Uint8Array(signature));
  const apiUrl = env.LIVEKIT_URL.trim().replace(/^wss:/i, "https:").replace(/^ws:/i, "http:").replace(/\/+$/, "");
  let response;
  try {
    response = await fetch(apiUrl + path, {
      method: "POST",
      headers: { authorization: "Bearer " + token, "content-type": "application/json" },
      body: JSON.stringify(body || {}),
    });
  } catch (_) {
    throw new Error("livekit_network_error");
  }
  if (!response.ok) {
    // Keep provider response text out of client responses; HTTP status is enough
    // to distinguish bad credentials, wrong endpoint, and provider outages.
    throw new Error("livekit_http_" + response.status);
  }
  try {
    return await response.json();
  } catch (_) {
    throw new Error("livekit_invalid_response");
  }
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


async function runExpirySweep(env) {
  const googleToken = await getGoogleAccessToken(env);
  const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
  const headers = { authorization: "Bearer " + googleToken, "content-type": "application/json" };
  const now = new Date().toISOString();
  const speakerQuery = await fetch(base + ":runQuery", {
    method: "POST", headers,
    body: JSON.stringify({ structuredQuery: {
      from: [{ collectionId: "participants", allDescendants: true }],
      where: { fieldFilter: {
        field: { fieldPath: "speakerExpiresAt" }, op: "LESS_THAN_OR_EQUAL",
        value: { timestampValue: now },
      } },
      limit: 200,
    } }),
  });
  if (!speakerQuery.ok) throw new Error("expired_speaker_query_failed");
  const speakerRows = await speakerQuery.json();
  for (const row of speakerRows) {
    const doc = row.document;
    if (!doc?.name) continue;
    const match = doc.name.match(/\/documents\/rooms\/([^/]+)\/participants\/([^/]+)$/);
    if (!match) continue;
    const roomId = match[1], uid = match[2];
    const roomUrl = base + "/rooms/" + encodeURIComponent(roomId);
    const memberUrl = roomUrl + "/participants/" + encodeURIComponent(uid);
    const [roomResponse, memberResponse] = await Promise.all([
      fetch(roomUrl, { headers }), fetch(memberUrl, { headers }),
    ]);
    if (roomResponse.status === 404 || memberResponse.status === 404) continue;
    if (!roomResponse.ok || !memberResponse.ok) throw new Error("expired_speaker_read_failed");
    const [room, member] = await Promise.all([roomResponse.json(), memberResponse.json()]);
    const rf = room.fields || {}, mf = member.fields || {};
    const expiry = mf.speakerExpiresAt?.timestampValue ? Date.parse(mf.speakerExpiresAt.timestampValue) : Infinity;
    if (!Number.isFinite(expiry) || expiry > Date.now()) continue;
    if (mf.isAdmin?.booleanValue === true || mf.isSpeaker?.booleanValue !== true) {
      const patch = await fetch(memberUrl + "?updateMask.fieldPaths=speakerExpiresAt&updateMask.fieldPaths=updatedAt", {
        method: "PATCH", headers,
        body: JSON.stringify({ fields: { updatedAt: { timestampValue: now } } }),
      });
      if (!patch.ok && patch.status !== 404) throw new Error("expired_speaker_timer_clear_failed");
      continue;
    }
    const kickOnExpiry = rf.expiryMode?.stringValue === "kick" ||
      rf.roomType?.stringValue === "alpha" || rf.roomType?.stringValue === "private" ||
      rf.isPrivate?.booleanValue === true || rf.isSystemRoom?.booleanValue === true;
    if (kickOnExpiry) {
      const count = Number(rf.participantCount?.integerValue || 0);
      const permanentAlpha = rf.roomType?.stringValue === "alpha" || rf.isSystemRoom?.booleanValue === true;
      const commit = await fetch(base + ":commit", {
        method: "POST", headers,
        body: JSON.stringify({ writes: [
          { delete: memberUrl, currentDocument: { updateTime: member.updateTime } },
          { update: { name: roomUrl, fields: {
            participantCount: { integerValue: String(permanentAlpha ? Math.max(0, count - 1) : Math.max(1, count - 1)) },
            updatedAt: { timestampValue: now },
          } }, updateMask: { fieldPaths: ["participantCount", "updatedAt"] }, currentDocument: { updateTime: room.updateTime } },
        ] }),
      });
      if (commit.status === 409 || commit.status === 400) continue;
      if (!commit.ok) throw new Error("expired_speaker_kick_commit_failed");
      if (env.LIVEKIT_URL && env.LIVEKIT_API_KEY && env.LIVEKIT_API_SECRET) {
        try { await liveKitAdminRequest(env, "/twirp/livekit.RoomService/RemoveParticipant", { room: roomId, identity: uid }); } catch (_) {}
      }
    } else {
      const patch = await fetch(memberUrl + "?updateMask.fieldPaths=isSpeaker&updateMask.fieldPaths=isMicOn&updateMask.fieldPaths=hasRequestedToBeSpeaker&updateMask.fieldPaths=speakerExpiresAt&updateMask.fieldPaths=activeGift&updateMask.fieldPaths=updatedAt", {
        method: "PATCH", headers,
        body: JSON.stringify({ fields: {
          isSpeaker: { booleanValue: false }, isMicOn: { booleanValue: false },
          hasRequestedToBeSpeaker: { booleanValue: false }, updatedAt: { timestampValue: now },
        } }),
      });
      if (!patch.ok) throw new Error("expired_speaker_demotion_failed");
      if (env.LIVEKIT_URL && env.LIVEKIT_API_KEY && env.LIVEKIT_API_SECRET) {
        try {
          await liveKitAdminRequest(env, "/twirp/livekit.RoomService/UpdateParticipant", {
            room: roomId, identity: uid,
            permission: { can_subscribe: true, can_publish: false, can_publish_data: false, can_publish_sources: [] },
          });
        } catch (_) {}
      }
    }
  }

  const roomQuery = await fetch(base + ":runQuery", {
    method: "POST", headers,
    body: JSON.stringify({ structuredQuery: {
      from: [{ collectionId: "rooms" }],
      where: { fieldFilter: {
        field: { fieldPath: "hostExpiresAt" }, op: "LESS_THAN_OR_EQUAL",
        value: { timestampValue: now },
      } },
      limit: 50,
    } }),
  });
  if (!roomQuery.ok) throw new Error("expired_room_query_failed");
  const roomRows = await roomQuery.json();
  for (const row of roomRows) {
    const room = row.document;
    if (!room?.name || room.fields?.status?.stringValue !== "live") continue;
    const roomId = room.name.split("/").pop();
    const roomUrl = base + "/rooms/" + encodeURIComponent(roomId);
    const list = await fetch(roomUrl + "/participants?pageSize=100", { headers });
    if (!list.ok) throw new Error("expired_room_participants_failed");
    const participants = (await list.json()).documents || [];
    const writes = participants.map((member) => ({ delete: "https://firestore.googleapis.com/v1/" + member.name }));
    writes.push({ update: { name: roomUrl, fields: {
      status: { stringValue: "ended" }, endedAt: { timestampValue: now },
      participantCount: { integerValue: "0" }, updatedAt: { timestampValue: now },
    } }, updateMask: { fieldPaths: ["status", "endedAt", "hostExpiresAt", "participantCount", "updatedAt"] }, currentDocument: { updateTime: room.updateTime } });
    const commit = await fetch(base + ":commit", {
      method: "POST", headers, body: JSON.stringify({ writes }),
    });
    if (commit.status === 409 || commit.status === 400) continue;
    if (!commit.ok) throw new Error("expired_room_end_commit_failed");
    if (env.LIVEKIT_URL && env.LIVEKIT_API_KEY && env.LIVEKIT_API_SECRET) {
      try { await liveKitAdminRequest(env, "/twirp/livekit.RoomService/DeleteRoom", { room: roomId }); } catch (_) {}
    }
  }

  const minesCutoff = new Date(Date.now() - 30 * 60 * 1000).toISOString();
  const minesQuery = await fetch(base + ":runQuery", {
    method: "POST", headers,
    body: JSON.stringify({ structuredQuery: {
      from: [{ collectionId: "miniGameSessions" }],
      where: { fieldFilter: {
        field: { fieldPath: "createdAt" }, op: "LESS_THAN_OR_EQUAL",
        value: { timestampValue: minesCutoff },
      } },
      limit: 200,
    } }),
  });
  if (!minesQuery.ok) throw new Error("expired_mines_query_failed");
  const minesRows = await minesQuery.json();
  for (const row of minesRows) {
    const game = row.document;
    if (!game?.name || game.fields?.status?.stringValue !== "active") continue;
    const commit = await fetch(base + ":commit", {
      method: "POST", headers,
      body: JSON.stringify({ writes: [{
        update: { name: game.name, fields: {
          status: { stringValue: "expired" }, endedAt: { timestampValue: now },
        } },
        updateMask: { fieldPaths: ["status", "endedAt"] },
        currentDocument: { updateTime: game.updateTime },
      }] }),
    });
    if (commit.status === 409 || commit.status === 400) continue;
    if (!commit.ok) throw new Error("expired_mines_commit_failed");
  }

}

export default {
  async fetch(request, env) {
    const origin = request.headers.get("origin") || "";
    const headers = corsHeaders(origin, env);
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers });
    const url = new URL(request.url);
    if (request.method === "GET" && (url.pathname === "/health" || url.pathname === "/ready")) {
      const firebaseConfigured = Boolean(env.FIREBASE_SERVICE_ACCOUNT_JSON);
      const liveKitConfigured = Boolean(env.LIVEKIT_URL && env.LIVEKIT_API_KEY && env.LIVEKIT_API_SECRET);
      const ready = firebaseConfigured && liveKitConfigured;
      const payload = {
        service: "alpha-api",
        status: ready ? "ready" : "degraded",
        checks: { firebase: firebaseConfigured, livekit: liveKitConfigured },
      };
      // /health is a liveness probe; /ready is a dependency readiness probe.
      return json(payload, url.pathname === "/health" ? 200 : (ready ? 200 : 503), headers);
    }









    // Founder-only admin endpoints. Authorization is checked on the server from
    // the verified Firebase ID token; never trust a client-side role flag.
    const isAlphaFounder = (user, env) =>
      user.emailVerified === true &&
      (user.email || "").toLowerCase() ===
        (env.ALPHA_SUPER_ADMIN_EMAIL || "onurmetecaliskann@gmail.com").toLowerCase();

    if (request.method === "GET" && url.pathname === "/v1/admin/me") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated", isAdmin: false }, 401, headers);
      try {
        const user = await verifyFirebaseIdToken(match[1]);
        const isAdmin = isAlphaFounder(user, env);
        return json({ isAdmin, role: isAdmin ? "founder" : null }, isAdmin ? 200 : 403, headers);
      } catch (_) {
        return json({ error: "unauthenticated", isAdmin: false }, 401, headers);
      }
    }

    if (request.method === "POST" && url.pathname === "/v1/admin/grant") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let admin;
      try { admin = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      if (!isAlphaFounder(admin, env)) return json({ error: "admin_required" }, 403, headers);

      let body;
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const { targetUsername, gold = 0, crystal = 0, plusDays = 0, reason = "" } = body || {};
      const username = typeof targetUsername === "string" ? targetUsername.trim().replace(/^@/, "") : "";
      if (!/^[A-Za-z0-9_.]{3,24}$/.test(username) ||
          !Number.isSafeInteger(gold) || gold < 0 || gold > 1000000 ||
          !Number.isSafeInteger(crystal) || crystal < 0 || crystal > 1000000 ||
          !Number.isSafeInteger(plusDays) || plusDays < 0 || plusDays > 3650 ||
          (gold === 0 && crystal === 0 && plusDays === 0) ||
          typeof reason !== "string" || reason.length > 240) {
        return json({ error: "invalid_grant" }, 400, headers);
      }

      try {
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const authHeaders = { authorization: "Bearer " + googleToken, "content-type": "application/json" };
        const lookupResponse = await fetch(base + ":runQuery", {
          method: "POST", headers: authHeaders,
          body: JSON.stringify({ structuredQuery: {
            from: [{ collectionId: "users" }],
            where: { fieldFilter: { field: { fieldPath: "username" }, op: "EQUAL", value: { stringValue: username } } },
            limit: 2,
          } }),
        });
        if (!lookupResponse.ok) throw new Error("admin_username_lookup_failed");
        const lookupRows = await lookupResponse.json();
        const matches = lookupRows.map((row) => row.document).filter(Boolean);
        if (matches.length === 0) return json({ error: "user_not_found" }, 404, headers);
        if (matches.length > 1) return json({ error: "username_not_unique" }, 409, headers);
        const targetUid = matches[0].name.split("/").pop();
        const profileUrl = base + "/users/" + encodeURIComponent(targetUid);

        // Re-read the current profile after every optimistic-concurrency conflict.
        // This avoids asking the founder to retry for normal balance updates.
        for (let attempt = 0; attempt < 8; attempt++) {
          const profileResponse = await fetch(profileUrl, { headers: authHeaders });
          if (profileResponse.status === 404) return json({ error: "user_not_found" }, 404, headers);
          if (!profileResponse.ok) throw new Error("admin_profile_read_failed");
          const profile = await profileResponse.json();
          const fields = profile.fields || {};
          const oldGold = Number(fields.goldBalance?.integerValue || fields.goldBalance?.doubleValue || 0);
          const oldCrystal = Number(fields.crystalBalance?.integerValue || fields.crystalBalance?.doubleValue || 0);
          if (!Number.isSafeInteger(oldGold) || !Number.isSafeInteger(oldCrystal) ||
              oldGold + gold > Number.MAX_SAFE_INTEGER || oldCrystal + crystal > Number.MAX_SAFE_INTEGER) {
            return json({ error: "invalid_existing_balance" }, 409, headers);
          }
          const now = new Date().toISOString();
          const updatedFields = { updatedAt: { timestampValue: now } };
          const masks = ["updatedAt"];
          if (gold > 0) { updatedFields.goldBalance = { integerValue: String(oldGold + gold) }; masks.push("goldBalance"); }
          if (crystal > 0) { updatedFields.crystalBalance = { integerValue: String(oldCrystal + crystal) }; masks.push("crystalBalance"); }
          let plusExpiresAt = fields.plusExpiresAt?.timestampValue || null;
          if (plusDays > 0) {
            const oldExpiry = fields.plusActive?.booleanValue === true && plusExpiresAt && Date.parse(plusExpiresAt) > Date.now()
              ? Date.parse(plusExpiresAt) : Date.now();
            plusExpiresAt = new Date(oldExpiry + plusDays * 86400000).toISOString();
            updatedFields.plusActive = { booleanValue: true };
            updatedFields.plusExpiresAt = { timestampValue: plusExpiresAt };
            masks.push("plusActive", "plusExpiresAt");
          }
          const auditId = crypto.randomUUID().replaceAll("-", "");
          const writes = [
            { update: { name: profileUrl, fields: updatedFields }, updateMask: { fieldPaths: masks },
              currentDocument: { updateTime: profile.updateTime } },
            { update: { name: base + "/adminAuditLogs/" + auditId, fields: {
              adminUid: { stringValue: admin.uid }, targetUid: { stringValue: targetUid },
              gold: { integerValue: String(gold) }, crystal: { integerValue: String(crystal) },
              plusDays: { integerValue: String(plusDays) }, reason: { stringValue: reason },
              createdAt: { timestampValue: now },
            } }, currentDocument: { exists: false } },
          ];
          const commit = await fetch(base + ":commit", {
            method: "POST", headers: authHeaders, body: JSON.stringify({ writes }),
          });
          if (commit.status === 409 || commit.status === 400) {
            // Concurrent wallet changes are normal under load. Back off before
            // re-reading the latest Firestore updateTime and retrying.
            if (attempt < 7) {
              await new Promise((resolve) => setTimeout(resolve, adminGrantRetryDelayMs(attempt)));
            }
            continue;
          }
          if (!commit.ok) throw new Error("admin_grant_commit_failed");
          return json({ ok: true, targetUid, goldBalance: oldGold + gold,
            crystalBalance: oldCrystal + crystal, plusActive: plusDays > 0 || fields.plusActive?.booleanValue === true,
            plusExpiresAt }, 200, headers);
        }
        return json({ error: "balance_changed_retry" }, 409, headers);
      } catch (error) {
        return json({ error: "admin_grant_failed", cause: String(error?.message || error).slice(0, 120) }, 502, headers);
      }
    }

    if (request.method === "POST" && url.pathname === "/v1/rooms/boost") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let user;
      try { user = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      let body;
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const { roomId } = body || {};
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId)) return json({ error: "invalid_room_id" }, 400, headers);
      try {
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const roomUrl = base + "/rooms/" + encodeURIComponent(roomId);
        const profileUrl = base + "/users/" + encodeURIComponent(user.uid);
        const authHeader = { authorization: "Bearer " + googleToken };
        const [roomResponse, profileResponse] = await Promise.all([
          fetch(roomUrl, { headers: authHeader }), fetch(profileUrl, { headers: authHeader }),
        ]);
        if (roomResponse.status === 404 || profileResponse.status === 404) return json({ error: "room_or_profile_not_found" }, 404, headers);
        if (!roomResponse.ok || !profileResponse.ok) throw new Error("firestore_read_failed");
        const [room, profile] = await Promise.all([roomResponse.json(), profileResponse.json()]);
        const rf = room.fields || {}, pf = profile.fields || {};
        if (rf.status?.stringValue !== "live" || rf.roomType?.stringValue !== "private" ||
            rf.isSystemRoom?.booleanValue === true) return json({ error: "private_room_unavailable" }, 404, headers);
        if (rf.ownerUid?.stringValue !== user.uid) return json({ error: "permission_denied" }, 403, headers);
        const balance = Number(pf.crystalBalance?.integerValue || pf.crystalBalance?.doubleValue || 0);
        const cost = 10;
        if (!Number.isSafeInteger(balance) || balance < cost) return json({ error: "insufficient_crystals", required: cost }, 409, headers);
        const nowMs = Date.now();
        const oldExpiry = rf.boostExpiresAt?.timestampValue ? Date.parse(rf.boostExpiresAt.timestampValue) : 0;
        const boostExpiresAt = new Date(Math.max(nowMs, Number.isFinite(oldExpiry) ? oldExpiry : 0) + 86400000).toISOString();
        const now = new Date(nowMs).toISOString();
        const transactionId = crypto.randomUUID().replaceAll("-", "");
        const nextBalance = balance - cost;
        const boostCount = Number(rf.boostCount?.integerValue || 0) + 1;
        stage = "firestore_commit";
        const commit = await fetch(base + ":commit", {
          method: "POST", headers: { ...authHeader, "content-type": "application/json" },
          body: JSON.stringify({ writes: [
            { update: { name: profileUrl, fields: {
              crystalBalance: { integerValue: String(nextBalance) }, updatedAt: { timestampValue: now },
            } }, updateMask: { fieldPaths: ["crystalBalance", "updatedAt"] }, currentDocument: { updateTime: profile.updateTime } },
            { update: { name: roomUrl, fields: {
              boostCount: { integerValue: String(boostCount) }, boostExpiresAt: { timestampValue: boostExpiresAt },
              boostedAt: { timestampValue: now }, updatedAt: { timestampValue: now },
            } }, updateMask: { fieldPaths: ["boostCount", "boostExpiresAt", "boostedAt", "updatedAt"] }, currentDocument: { updateTime: room.updateTime } },
            { update: { name: base + "/crystalTransactions/" + transactionId, fields: {
              uid: { stringValue: user.uid }, roomId: { stringValue: roomId },
              type: { stringValue: "private_room_boost" }, amount: { integerValue: String(-cost) },
              balanceAfter: { integerValue: String(nextBalance) }, createdAt: { timestampValue: now },
            } }, currentDocument: { exists: false } },
          ] }),
        });
        if (commit.status === 409 || commit.status === 400) return json({ error: "balance_or_room_changed_retry" }, 409, headers);
        if (!commit.ok) throw new Error("room_boost_commit_failed");
        return json({ boosted: true, crystalsSpent: cost, boostExpiresAt: Date.parse(boostExpiresAt), balanceAfter: nextBalance }, 200, headers);
      } catch (error) {
        const reason = String(error?.message || error);
        return json({ error: reason.includes("not_configured") ? reason : "room_boost_failed" },
          reason.includes("not_configured") ? 503 : 502, headers);
      }
    }

    if (request.method === "POST" && url.pathname === "/v1/rooms/settings") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let user;
      try { user = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      let body;
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const { roomId, name, description = "", roomColor, videoChat } = body || {};
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId) ||
          typeof name !== "string" || !name.trim() || name.trim().length > 50 ||
          typeof description !== "string" || description.length > 240 ||
          typeof roomColor !== "string" || !/^[0-9A-Fa-f]{6}$/.test(roomColor) ||
          typeof videoChat !== "boolean") return json({ error: "invalid_private_room_settings" }, 400, headers);
      try {
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const roomUrl = base + "/rooms/" + encodeURIComponent(roomId);
        const authHeader = { authorization: "Bearer " + googleToken };
        const response = await fetch(roomUrl, { headers: authHeader });
        if (response.status === 404) return json({ error: "room_unavailable" }, 404, headers);
        if (!response.ok) throw new Error("firestore_read_failed");
        const room = await response.json();
        const fields = room.fields || {};
        if (fields.status?.stringValue !== "live" || fields.roomType?.stringValue !== "private" ||
            fields.isSystemRoom?.booleanValue === true) return json({ error: "private_room_unavailable" }, 404, headers);
        if (fields.ownerUid?.stringValue !== user.uid) return json({ error: "permission_denied" }, 403, headers);
        const now = new Date().toISOString();
        const params = new URLSearchParams();
        for (const field of ["name", "description", "roomColor", "videoChat", "updatedAt"]) params.append("updateMask.fieldPaths", field);
        params.set("currentDocument.updateTime", room.updateTime);
        const update = await fetch(roomUrl + "?" + params.toString(), {
          method: "PATCH", headers: { ...authHeader, "content-type": "application/json" },
          body: JSON.stringify({ fields: {
            name: { stringValue: name.trim() }, description: { stringValue: description.trim() },
            roomColor: { stringValue: roomColor.toUpperCase() }, videoChat: { booleanValue: videoChat },
            updatedAt: { timestampValue: now },
          } }),
        });
        if (update.status === 409 || update.status === 400) return json({ error: "room_changed_retry" }, 409, headers);
        if (!update.ok) throw new Error("private_room_settings_update_failed");
        if (fields.videoChat?.booleanValue === true && !videoChat) {
          let pageToken = "";
          do {
            const listUrl = roomUrl + "/participants?pageSize=100" + (pageToken ? "&pageToken=" + encodeURIComponent(pageToken) : "");
            const listed = await fetch(listUrl, { headers: authHeader });
            if (!listed.ok) throw new Error("participant_list_failed");
            const data = await listed.json();
            for (const member of data.documents || []) {
              const memberFields = member.fields || {};
              if (memberFields.cameraEnabled?.booleanValue === true) {
                const memberUrl = base + "/" + member.name;
                const patch = await fetch(memberUrl + "?updateMask.fieldPaths=cameraEnabled&updateMask.fieldPaths=cameraUpdatedAt", {
                  method: "PATCH", headers: { ...authHeader, "content-type": "application/json" },
                  body: JSON.stringify({ fields: {
                    cameraEnabled: { booleanValue: false }, cameraUpdatedAt: { timestampValue: now },
                  } }),
                });
                if (!patch.ok) throw new Error("camera_disable_failed");
              }
            }
            pageToken = data.nextPageToken || "";
          } while (pageToken);
        }
        if (env.LIVEKIT_URL && env.LIVEKIT_API_KEY && env.LIVEKIT_API_SECRET) {
          try {
            const listed = await liveKitAdminRequest(env, "/twirp/livekit.RoomService/ListParticipants", { room: roomId });
            for (const participant of listed.participants || []) {
              const memberResponse = await fetch(roomUrl + "/participants/" + encodeURIComponent(participant.identity), { headers: authHeader });
              if (!memberResponse.ok) continue;
              const member = await memberResponse.json();
              const canPublish = member.fields?.isSpeaker?.booleanValue === true;
              const sources = canPublish
                ? ["MICROPHONE", ...(videoChat && member.fields?.cameraAllowed?.booleanValue === true ? ["CAMERA"] : [])]
                : [];
              await liveKitAdminRequest(env, "/twirp/livekit.RoomService/UpdateParticipant", {
                room: roomId, identity: participant.identity,
                permission: { can_subscribe: true, can_publish: canPublish, can_publish_data: canPublish, can_publish_sources: sources },
              });
            }
          } catch (_) { return json({ error: "settings_saved_livekit_sync_failed" }, 502, headers); }
        }
        return json({ updated: true }, 200, headers);
      } catch (error) {
        const reason = String(error?.message || error);
        return json({ error: reason.includes("not_configured") ? reason : "private_room_settings_update_failed" },
          reason.includes("not_configured") ? 503 : 502, headers);
      }
    }


    if (request.method === "POST" && url.pathname === "/v1/rooms/leave") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let user;
      try { user = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      let body;
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const { roomId } = body || {};
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId)) return json({ error: "invalid_room_id" }, 400, headers);
      try {
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const roomUrl = base + "/rooms/" + encodeURIComponent(roomId);
        const memberUrl = roomUrl + "/participants/" + encodeURIComponent(user.uid);
        const authHeader = { authorization: "Bearer " + googleToken };
        const [roomResponse, memberResponse] = await Promise.all([
          fetch(roomUrl, { headers: authHeader }), fetch(memberUrl, { headers: authHeader }),
        ]);
        if (roomResponse.status === 404) return json({ left: true }, 200, headers);
        if (!roomResponse.ok) throw new Error("room_read_failed");
        if (memberResponse.status === 404) return json({ left: true }, 200, headers);
        if (!memberResponse.ok) throw new Error("participant_read_failed");
        const [room, member] = await Promise.all([roomResponse.json(), memberResponse.json()]);
        const count = Number(room.fields?.participantCount?.integerValue || 1);
        const isAlpha = room.fields?.roomType?.stringValue === "alpha" || room.fields?.isSystemRoom?.booleanValue === true;
        const nextCount = isAlpha ? Math.max(0, count - 1) : Math.max(1, count - 1);
        const fields = {
          participantCount: { integerValue: String(nextCount) },
          updatedAt: { timestampValue: new Date().toISOString() },
        };
        const masks = ["participantCount", "updatedAt"];
        if (room.fields?.roomControllerUid?.stringValue === user.uid) masks.push("roomControllerUid", "roomControllerClaimedAt");
        const params = new URLSearchParams();
        for (const field of masks) params.append("updateMask.fieldPaths", field);
        params.set("currentDocument.updateTime", room.updateTime);
        const commit = await fetch(base + ":commit", {
          method: "POST", headers: { ...authHeader, "content-type": "application/json" },
          body: JSON.stringify({ writes: [
            { delete: memberUrl, currentDocument: { updateTime: member.updateTime } },
            { update: { name: roomUrl, fields }, updateMask: { fieldPaths: masks }, currentDocument: { updateTime: room.updateTime } },
          ] }),
        });
        if (commit.status === 409 || commit.status === 400) return json({ error: "room_changed_retry" }, 409, headers);
        if (!commit.ok) throw new Error("room_leave_commit_failed");
        if (env.LIVEKIT_URL && env.LIVEKIT_API_KEY && env.LIVEKIT_API_SECRET) {
          try { await liveKitAdminRequest(env, "/twirp/livekit.RoomService/RemoveParticipant", { room: roomId, identity: user.uid }); } catch (_) {}
        }
        return json({ left: true, roomId }, 200, headers);
      } catch (error) {
        const reason = String(error?.message || error);
        return json({ error: reason.includes("not_configured") ? reason : "room_leave_failed" },
          reason.includes("not_configured") ? 503 : 502, headers);
      }
    }

    if (request.method === "POST" && url.pathname === "/v1/rooms/lock") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let user;
      try { user = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      let body;
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const { roomId, locked } = body || {};
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId) || typeof locked !== "boolean") {
        return json({ error: "invalid_room_lock_request" }, 400, headers);
      }
      try {
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const roomUrl = base + "/rooms/" + encodeURIComponent(roomId);
        const response = await fetch(roomUrl, { headers: { authorization: "Bearer " + googleToken } });
        if (response.status === 404) return json({ error: "room_unavailable" }, 404, headers);
        if (!response.ok) throw new Error("firestore_read_failed");
        const room = await response.json();
        if (room.fields?.status?.stringValue !== "live" || room.fields?.ownerUid?.stringValue !== user.uid) {
          return json({ error: "permission_denied" }, 403, headers);
        }
        const params = new URLSearchParams();
        params.append("updateMask.fieldPaths", "isLocked");
        params.append("updateMask.fieldPaths", "updatedAt");
        params.set("currentDocument.updateTime", room.updateTime);
        const update = await fetch(roomUrl + "?" + params.toString(), {
          method: "PATCH", headers: { authorization: "Bearer " + googleToken, "content-type": "application/json" },
          body: JSON.stringify({ fields: { isLocked: { booleanValue: locked }, updatedAt: { timestampValue: new Date().toISOString() } } }),
        });
        if (update.status === 409 || update.status === 400) return json({ error: "room_changed_retry" }, 409, headers);
        if (!update.ok) throw new Error("room_lock_update_failed");
        return json({ roomId, locked }, 200, headers);
      } catch (error) {
        const reason = String(error?.message || error);
        return json({ error: reason.includes("not_configured") ? reason : "room_lock_update_failed" },
          reason.includes("not_configured") ? 503 : 502, headers);
      }
    }

    if (request.method === "POST" && url.pathname === "/v1/rooms/moderate") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let user;
      try { user = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      let body;
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const { roomId, targetUid, action } = body || {};
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId) ||
          typeof targetUid !== "string" || !targetUid || targetUid.length > 128 ||
          !["listener", "speaker", "moderator", "kick"].includes(action) || targetUid === user.uid) {
        return json({ error: "invalid_moderation_request" }, 400, headers);
      }
      try {
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const roomUrl = base + "/rooms/" + encodeURIComponent(roomId);
        const actorUrl = roomUrl + "/participants/" + encodeURIComponent(user.uid);
        const targetUrl = roomUrl + "/participants/" + encodeURIComponent(targetUid);
        const profileUrl = base + "/users/" + encodeURIComponent(targetUid);
        const authHeader = { authorization: "Bearer " + googleToken };
        const [roomResponse, actorResponse, targetResponse] = await Promise.all([
          fetch(roomUrl, { headers: authHeader }), fetch(actorUrl, { headers: authHeader }),
          fetch(targetUrl, { headers: authHeader }),
        ]);
        if ([roomResponse, actorResponse, targetResponse].some((r) => r.status === 404)) {
          return json({ error: "room_or_participant_not_found" }, 404, headers);
        }
        if (!roomResponse.ok || !actorResponse.ok || !targetResponse.ok) throw new Error("firestore_read_failed");
        const [room, actor, target] = await Promise.all([roomResponse.json(), actorResponse.json(), targetResponse.json()]);
        const rf = room.fields || {}, af = actor.fields || {}, tf = target.fields || {};
        if (rf.status?.stringValue !== "live") return json({ error: "room_unavailable" }, 404, headers);
        const isOwner = rf.ownerUid?.stringValue === user.uid;
        const isModerator = af.isModerator?.booleanValue === true || af.isAdmin?.booleanValue === true;
        if (!isOwner && !isModerator) return json({ error: "permission_denied" }, 403, headers);
        if (tf.isAdmin?.booleanValue === true || (tf.isModerator?.booleanValue === true && !isOwner)) {
          return json({ error: "target_protected" }, 403, headers);
        }
        if (!isOwner && action === "moderator") return json({ error: "only_owner_can_appoint_moderator" }, 403, headers);
        const now = new Date().toISOString();
        if (action === "kick") {
          const count = Number(rf.participantCount?.integerValue || 1);
          const markerUrl = roomUrl + "/kickedUsers/" + encodeURIComponent(targetUid);
          const commit = await fetch(base + ":commit", {
            method: "POST", headers: { ...authHeader, "content-type": "application/json" },
            body: JSON.stringify({ writes: [
              { update: { name: markerUrl, fields: {
                uid: { stringValue: targetUid }, kickedBy: { stringValue: user.uid }, createdAt: { timestampValue: now },
              } }, currentDocument: { exists: false } },
              { delete: targetUrl, currentDocument: { updateTime: target.updateTime } },
              { update: { name: roomUrl, fields: {
                participantCount: { integerValue: String(Math.max(1, count - 1)) },
                updatedAt: { timestampValue: now },
              } }, updateMask: { fieldPaths: ["participantCount", "updatedAt"] }, currentDocument: { updateTime: room.updateTime } },
            ] }),
          });
          if (commit.status === 409 || commit.status === 400) return json({ error: "room_changed_retry" }, 409, headers);
          if (!commit.ok) throw new Error("moderation_commit_failed");
          if (env.LIVEKIT_URL && env.LIVEKIT_API_KEY && env.LIVEKIT_API_SECRET) {
            try { await liveKitAdminRequest(env, "/twirp/livekit.RoomService/RemoveParticipant", { room: roomId, identity: targetUid }); } catch (_) {}
          }
          return json({ kicked: true, targetUid }, 200, headers);
        }
        const profileResponse = await fetch(profileUrl, { headers: authHeader });
        if (!profileResponse.ok && profileResponse.status !== 404) throw new Error("profile_read_failed");
        const profile = profileResponse.ok ? await profileResponse.json() : { fields: {} };
        const expiresAt = profile.fields?.plusExpiresAt?.timestampValue ? Date.parse(profile.fields.plusExpiresAt.timestampValue) : 0;
        const plus = profile.fields?.plusActive?.booleanValue === true && expiresAt > Date.now();
        const seconds = plus ? 500 : 300;
        const speaker = action !== "listener";
        const fields = {
          isModerator: { booleanValue: action === "moderator" },
          isSpeaker: { booleanValue: speaker },
          isMicOn: { booleanValue: false },
          isRoomMuted: { booleanValue: false },
          hasRequestedToBeSpeaker: { booleanValue: false },
          timeRemainingSeconds: { integerValue: String(speaker ? seconds : 0) },
          updatedAt: { timestampValue: now },
        };
        const masks = Object.keys(fields);
        if (speaker && tf.isAdmin?.booleanValue !== true) fields.speakerExpiresAt = { timestampValue: new Date(Date.now() + seconds * 1000).toISOString() };
        else masks.push("speakerExpiresAt");
        if (!speaker) masks.push("activeGift");
        const params = new URLSearchParams();
        for (const mask of masks) params.append("updateMask.fieldPaths", mask);
        params.set("currentDocument.updateTime", target.updateTime);
        const update = await fetch(targetUrl + "?" + params.toString(), {
          method: "PATCH", headers: { ...authHeader, "content-type": "application/json" }, body: JSON.stringify({ fields }),
        });
        if (update.status === 409 || update.status === 400) return json({ error: "room_changed_retry" }, 409, headers);
        if (!update.ok) throw new Error("moderation_update_failed");
        if (env.LIVEKIT_URL && env.LIVEKIT_API_KEY && env.LIVEKIT_API_SECRET) {
          const sources = speaker ? ["MICROPHONE", ...(rf.videoChat?.booleanValue === true && tf.cameraAllowed?.booleanValue === true ? ["CAMERA"] : [])] : [];
          try {
            await liveKitAdminRequest(env, "/twirp/livekit.RoomService/UpdateParticipant", {
              room: roomId, identity: targetUid,
              permission: { can_subscribe: true, can_publish: speaker, can_publish_data: speaker, can_publish_sources: sources },
            });
          } catch (_) { return json({ error: "moderation_saved_livekit_sync_failed" }, 502, headers); }
        }
        return json({ kicked: false, role: action, speakerExpiresInSeconds: speaker ? seconds : 0 }, 200, headers);
      } catch (error) {
        const reason = String(error?.message || error);
        return json({ error: reason.includes("not_configured") ? reason : "room_moderation_failed" },
          reason.includes("not_configured") ? 503 : 502, headers);
      }
    }

    if (request.method === "POST" && url.pathname === "/v1/rooms/mute") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let user;
      try { user = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      let body;
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const { roomId, targetUid, muted } = body || {};
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId) ||
          typeof targetUid !== "string" || !targetUid || targetUid.length > 128 ||
          typeof muted !== "boolean" || targetUid === user.uid) return json({ error: "invalid_mute_request" }, 400, headers);
      try {
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const roomUrl = base + "/rooms/" + encodeURIComponent(roomId);
        const actorUrl = roomUrl + "/participants/" + encodeURIComponent(user.uid);
        const targetUrl = roomUrl + "/participants/" + encodeURIComponent(targetUid);
        const authHeader = { authorization: "Bearer " + googleToken };
        const [roomResponse, actorResponse, targetResponse] = await Promise.all([
          fetch(roomUrl, { headers: authHeader }), fetch(actorUrl, { headers: authHeader }), fetch(targetUrl, { headers: authHeader }),
        ]);
        if ([roomResponse, actorResponse, targetResponse].some((r) => r.status === 404)) return json({ error: "room_or_participant_not_found" }, 404, headers);
        if (!roomResponse.ok || !actorResponse.ok || !targetResponse.ok) throw new Error("firestore_read_failed");
        const [room, actor, target] = await Promise.all([roomResponse.json(), actorResponse.json(), targetResponse.json()]);
        if (room.fields?.status?.stringValue !== "live" ||
            room.fields?.roomControllerUid?.stringValue !== user.uid ||
            target.fields?.isAdmin?.booleanValue === true) return json({ error: "permission_denied" }, 403, headers);
        const update = await fetch(targetUrl + "?updateMask.fieldPaths=isMicOn&updateMask.fieldPaths=isRoomMuted&updateMask.fieldPaths=updatedAt&currentDocument.updateTime=" + encodeURIComponent(target.updateTime), {
          method: "PATCH", headers: { ...authHeader, "content-type": "application/json" },
          body: JSON.stringify({ fields: {
            isMicOn: { booleanValue: muted ? false : target.fields?.isMicOn?.booleanValue === true },
            isRoomMuted: { booleanValue: muted }, updatedAt: { timestampValue: new Date().toISOString() },
          } }),
        });
        if (update.status === 409 || update.status === 400) return json({ error: "room_changed_retry" }, 409, headers);
        if (!update.ok) throw new Error("mute_state_update_failed");
        if (env.LIVEKIT_URL && env.LIVEKIT_API_KEY && env.LIVEKIT_API_SECRET) {
          try {
            const listed = await liveKitAdminRequest(env, "/twirp/livekit.RoomService/ListParticipants", { room: roomId });
            const participant = (listed.participants || []).find((p) => p.identity === targetUid);
            const microphone = participant?.tracks?.find((track) => track.source === "MICROPHONE" || track.type === "AUDIO");
            if (microphone?.sid) await liveKitAdminRequest(env, "/twirp/livekit.RoomService/MutePublishedTrack", {
              room: roomId, identity: targetUid, track_sid: microphone.sid, muted,
            });
          } catch (_) { return json({ error: "mute_saved_livekit_sync_failed" }, 502, headers); }
        }
        return json({ muted, targetUid }, 200, headers);
      } catch (error) {
        const reason = String(error?.message || error);
        return json({ error: reason.includes("not_configured") ? reason : "room_mute_failed" },
          reason.includes("not_configured") ? 503 : 502, headers);
      }
    }

    if (request.method === "POST" && url.pathname === "/v1/rooms/camera-permission") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let user;
      try { user = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) return json({ error: "firebase_admin_not_configured" }, 503, headers);
      let body;
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const { roomId, targetUid, allowed } = body || {};
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId) ||
          typeof targetUid !== "string" || !targetUid || targetUid.length > 128 ||
          typeof allowed !== "boolean") return json({ error: "invalid_camera_permission_request" }, 400, headers);
      try {
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const roomUrl = base + "/rooms/" + encodeURIComponent(roomId);
        const actorUrl = roomUrl + "/participants/" + encodeURIComponent(user.uid);
        const targetUrl = roomUrl + "/participants/" + encodeURIComponent(targetUid);
        const authHeader = { authorization: "Bearer " + googleToken };
        const [roomResponse, actorResponse, targetResponse] = await Promise.all([
          fetch(roomUrl, { headers: authHeader }),
          fetch(actorUrl, { headers: authHeader }),
          fetch(targetUrl, { headers: authHeader }),
        ]);
        if (roomResponse.status === 404 || actorResponse.status === 404 || targetResponse.status === 404) {
          return json({ error: "room_or_participant_not_found" }, 404, headers);
        }
        if (!roomResponse.ok || !actorResponse.ok || !targetResponse.ok) throw new Error("firestore_read_failed");
        const [room, actor, target] = await Promise.all([
          roomResponse.json(), actorResponse.json(), targetResponse.json(),
        ]);
        const roomFields = room.fields || {};
        const actorFields = actor.fields || {};
        const targetFields = target.fields || {};
        if (roomFields.status?.stringValue !== "live") return json({ error: "room_unavailable" }, 404, headers);
        const isOwner = roomFields.ownerUid?.stringValue === user.uid;
        const isModerator = actorFields.isModerator?.booleanValue === true || actorFields.isAdmin?.booleanValue === true;
        if (!isOwner && !isModerator) return json({ error: "permission_denied" }, 403, headers);
        if (!canGrantRoomCameraPermission(roomFields, allowed)) {
          return json({ error: "room_camera_disabled" }, 409, headers);
        }
        if (targetUid === user.uid && (!isOwner || !allowed)) {
          return json({ error: "self_camera_permission_denied" }, 403, headers);
        }
        if (!isOwner && (targetFields.isAdmin?.booleanValue === true || targetFields.isModerator?.booleanValue === true)) {
          return json({ error: "moderator_camera_permission_denied" }, 403, headers);
        }
        const now = new Date().toISOString();
        const fields = {
          cameraAllowed: { booleanValue: allowed },
          cameraPermissionUpdatedAt: { timestampValue: now },
        };
        const masks = ["cameraAllowed", "cameraPermissionUpdatedAt"];
        if (!allowed) {
          fields.cameraEnabled = { booleanValue: false };
          masks.push("cameraEnabled");
        }
        const params = new URLSearchParams();
        for (const mask of masks) params.append("updateMask.fieldPaths", mask);
        params.set("currentDocument.updateTime", target.updateTime);
        const update = await fetch(targetUrl + "?" + params.toString(), {
          method: "PATCH",
          headers: { ...authHeader, "content-type": "application/json" },
          body: JSON.stringify({ fields }),
        });
        if (update.status === 409 || update.status === 400) return json({ error: "room_changed_retry" }, 409, headers);
        if (!update.ok) throw new Error("camera_permission_write_failed");
        if (env.LIVEKIT_URL && env.LIVEKIT_API_KEY && env.LIVEKIT_API_SECRET) {
          try {
            const listed = await liveKitAdminRequest(env, "/twirp/livekit.RoomService/ListParticipants", { room: roomId });
            const online = (listed.participants || []).some((participant) => participant.identity === targetUid);
            if (online) {
              const canPublish = targetFields.isSpeaker?.booleanValue === true;
              const sources = canPublish
                ? ["MICROPHONE", ...(allowed && roomFields.videoChat?.booleanValue === true ? ["CAMERA"] : [])]
                : [];
              await liveKitAdminRequest(env, "/twirp/livekit.RoomService/UpdateParticipant", {
                room: roomId,
                identity: targetUid,
                permission: {
                  can_subscribe: true,
                  can_publish: canPublish,
                  can_publish_data: canPublish,
                  can_publish_sources: sources,
                },
              });
            }
          } catch (_) {
            return json({ error: "permission_saved_livekit_sync_failed_retry" }, 502, headers);
          }
        }
        return json({ roomId, targetUid, allowed }, 200, headers);
      } catch (error) {
        const reason = String(error?.message || error);
        return json({ error: reason.includes("not_configured") ? reason : "camera_permission_update_failed" },
          reason.includes("not_configured") ? 503 : 502, headers);
      }
    }

    if (request.method === "POST" && url.pathname === "/v1/rooms/capacity") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let user;
      try { user = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) return json({ error: "firebase_admin_not_configured" }, 503, headers);
      let body;
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const { roomId, capacity } = body || {};
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId) ||
          !isValidPrivateRoomCapacity(capacity)) {
        return json({ error: "invalid_room_capacity" }, 400, headers);
      }
      try {
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const docUrl = base + "/rooms/" + encodeURIComponent(roomId);
        const authHeader = { authorization: "Bearer " + googleToken };
        const response = await fetch(docUrl, { headers: authHeader });
        if (response.status === 404) return json({ error: "room_unavailable" }, 404, headers);
        if (!response.ok) throw new Error("firestore_read_failed");
        const room = await response.json();
        const fields = room.fields || {};
        if (fields.status?.stringValue !== "live") return json({ error: "room_unavailable" }, 404, headers);
        if (fields.ownerUid?.stringValue !== user.uid) return json({ error: "permission_denied" }, 403, headers);
        if (fields.roomType?.stringValue !== "private" || fields.isSystemRoom?.booleanValue === true) {
          return json({ error: "capacity_change_not_allowed" }, 409, headers);
        }
        const count = Number(fields.participantCount?.integerValue || fields.participantCount?.doubleValue || 0);
        if (capacity < count) return json({ error: "capacity_below_occupancy" }, 409, headers);
        const params = new URLSearchParams();
        params.append("updateMask.fieldPaths", "capacity");
        params.append("updateMask.fieldPaths", "updatedAt");
        params.set("currentDocument.updateTime", room.updateTime);
        const update = await fetch(docUrl + "?" + params.toString(), {
          method: "PATCH",
          headers: { ...authHeader, "content-type": "application/json" },
          body: JSON.stringify({ fields: {
            capacity: { integerValue: String(capacity) },
            updatedAt: { timestampValue: new Date().toISOString() },
          } }),
        });
        if (update.status === 409 || update.status === 400) return json({ error: "room_changed_retry" }, 409, headers);
        if (!update.ok) throw new Error("room_capacity_update_failed");
        return json({ roomId, capacity }, 200, headers);
      } catch (error) {
        const reason = String(error?.message || error);
        return json({ error: reason.includes("not_configured") ? reason : "room_capacity_update_failed" },
          reason.includes("not_configured") ? 503 : 502, headers);
      }
    }

    if (request.method === "POST" && url.pathname === "/v1/rooms/create") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      let user;
      try { user = await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      if (!env.LIVEKIT_URL || !env.LIVEKIT_API_KEY || !env.LIVEKIT_API_SECRET) {
        return json({ error: "livekit_not_configured" }, 503, headers);
      }
      if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) return json({ error: "firebase_admin_not_configured" }, 503, headers);
      let body;
      try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
      const {
        name, description = "", tags = [], capacity = 4, roomType = "standard",
        category = "Sohbet", videoChat = false, roomColor = "6B35F5",
      } = body || {};
      
      if (typeof name !== "string" || !name.trim() || name.length > 80 ||
          typeof description !== "string" || description.length > 500 ||
          !Array.isArray(tags) || tags.length > 10 ||
          !isValidRoomCreationCapacity(roomType, capacity) ||
          !["standard", "private"].includes(roomType) ||
          typeof category !== "string" || category.length > 40 ||
          typeof videoChat !== "boolean" ||
          typeof roomColor !== "string" || !/^[0-9A-Fa-f]{6}$/.test(roomColor)) {
        return json({ error: "invalid_room_details" }, 400, headers);
      }
      let roomId;
      let stage = "firebase_auth";
      try {
        stage = "firestore_auth";
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const firestoreHeaders = { authorization: "Bearer " + googleToken, "content-type": "application/json" };
        const profileUrl = base + "/users/" + encodeURIComponent(user.uid);
        stage = "profile_read";
        const profileResponse = await fetch(profileUrl, { headers: firestoreHeaders });
        if (profileResponse.status === 404) return json({ error: "profile_unavailable" }, 412, headers);
        if (!profileResponse.ok) throw new Error("profile_read_failed");
        const profile = await profileResponse.json();
        const fields = profile.fields || {};
        const expiresAt = fields.plusExpiresAt?.timestampValue ? Date.parse(fields.plusExpiresAt.timestampValue) : 0;
        const plus = fields.plusActive?.booleanValue === true && expiresAt > Date.now();
        const fee = roomType === "private" ? (plus ? 15 : 25) : 0;
        const balance = Number(fields.goldBalance?.integerValue || fields.goldBalance?.doubleValue || 0);
        if (!Number.isSafeInteger(balance) || balance < fee) {
          return json({ error: "insufficient_gold", required: fee }, 409, headers);
        }
        roomId = "alpha_" + crypto.randomUUID().replaceAll("-", "").slice(0, 24);
        stage = "livekit_create";
        await liveKitAdminRequest(env, "/twirp/livekit.RoomService/CreateRoom", {
          name: roomId, empty_timeout: 300, max_participants: 12,
        });
        const now = new Date().toISOString();
        const hostSeconds = plus ? 500 : 300;
        const hostExpires = new Date(Date.now() + hostSeconds * 1000).toISOString();
        const roomUrl = base + "/rooms/" + roomId;
        const participantUrl = roomUrl + "/participants/" + encodeURIComponent(user.uid);
        const writes = [
          { update: { name: roomUrl, fields: {
            name: { stringValue: name.trim() },
            description: { stringValue: description.trim() },
            ownerUid: { stringValue: user.uid },
            capacity: { integerValue: String(capacity) },
            participantCount: { integerValue: "1" },
            isPrivate: { booleanValue: roomType === "private" },
            roomType: { stringValue: roomType },
            category: { stringValue: category.trim() },
            videoChat: { booleanValue: videoChat },
            roomColor: { stringValue: roomColor },
            isSystemRoom: { booleanValue: false },
            isLocked: { booleanValue: false },
            expiryMode: { stringValue: "kick" },
            hostExpiresAt: { timestampValue: hostExpires },
            createdAt: { timestampValue: now },
            updatedAt: { timestampValue: now },
            status: { stringValue: "live" },
            tags: { arrayValue: { values: tags.filter((tag) => typeof tag === "string").slice(0, 10).map((tag) => ({ stringValue: tag })) } },
            reportedUsers: { arrayValue: { values: [] } },
          } }, currentDocument: { exists: false } },
          { update: { name: participantUrl, fields: {
            uid: { stringValue: user.uid }, isAdmin: { booleanValue: true },
            isModerator: { booleanValue: true }, isSpeaker: { booleanValue: true },
            isMicOn: { booleanValue: false }, hasRequestedToBeSpeaker: { booleanValue: false },
            cameraAllowed: { booleanValue: true }, cameraEnabled: { booleanValue: false },
            timeRemainingSeconds: { integerValue: String(hostSeconds) },
            speakerExpiresAt: { timestampValue: hostExpires }, joinedAt: { timestampValue: now },
          } }, currentDocument: { exists: false } },
        ];
        if (fee > 0) {
          writes.push({ update: { name: profileUrl, fields: {
            goldBalance: { integerValue: String(balance - fee) },
            updatedAt: { timestampValue: now },
          } }, updateMask: { fieldPaths: ["goldBalance", "updatedAt"] }, currentDocument: { updateTime: profile.updateTime } });
          const transactionId = crypto.randomUUID().replaceAll("-", "");
          writes.push({ update: { name: base + "/goldTransactions/" + transactionId, fields: {
            uid: { stringValue: user.uid }, type: { stringValue: "private_room_creation" },
            amount: { integerValue: String(-fee) }, balanceAfter: { integerValue: String(balance - fee) },
            roomId: { stringValue: roomId }, roomName: { stringValue: name.trim() },
            createdAt: { timestampValue: now },
          } }, currentDocument: { exists: false } });
        }
        stage = "livekit_token";
        const token = await mintLiveKitToken(env, user.uid, roomId,
          { videoChat: { booleanValue: videoChat } },
          { isSpeaker: { booleanValue: true }, cameraAllowed: { booleanValue: true } });
        const commit = await fetch(base + ":commit", {
          method: "POST", headers: firestoreHeaders, body: JSON.stringify({ writes }),
        });
        if (!commit.ok) throw new Error("room_firestore_commit_failed_" + commit.status);
        return json({ livekit_room: { name: roomId }, ...token }, 200, headers);
      } catch (error) {
        if (roomId) {
          try { await liveKitAdminRequest(env, "/twirp/livekit.RoomService/DeleteRoom", { room: roomId }); } catch (_) {}
        }
        const reason = String(error?.message || error);
        const configured = reason.includes("not_configured");
        // Return a bounded, non-secret diagnostic so the client can report the
        // failing upstream stage instead of hiding every cause behind HTTP 502.
        const safeReason = reason.replace(/[^A-Za-z0-9_:\-]/g, "").slice(0, 100) || "unknown";
        return json({
          error: configured ? reason : "room_creation_failed",
          stage,
          cause: safeReason,
        }, configured ? 503 : 502, headers);
      }
    }

    if (request.method === "POST" && url.pathname === "/v1/rooms/ensure-alpha") {
      const authorization = request.headers.get("authorization") || "";
      const match = authorization.match(/^Bearer (.+)$/i);
      if (!match) return json({ error: "unauthenticated" }, 401, headers);
      try { await verifyFirebaseIdToken(match[1]); }
      catch (_) { return json({ error: "unauthenticated" }, 401, headers); }
      if (!env.LIVEKIT_URL || !env.LIVEKIT_API_KEY || !env.LIVEKIT_API_SECRET) {
        return json({ error: "livekit_not_configured" }, 503, headers);
      }
      if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) return json({ error: "firebase_admin_not_configured" }, 503, headers);
      let stage = "firebase_admin_auth";
      try {
        const googleToken = await getGoogleAccessToken(env);
        const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
        const firestoreHeaders = { authorization: "Bearer " + googleToken, "content-type": "application/json" };
        stage = "livekit_list_rooms";
        const listed = await liveKitAdminRequest(env, "/twirp/livekit.RoomService/ListRooms", { names: ALPHA_ROOM_DEFINITIONS.map((room) => room.id) });
        const liveRooms = new Set((listed.rooms || []).map((room) => room.name));
        for (const room of ALPHA_ROOM_DEFINITIONS) {
          let liveRoomMissing = !liveRooms.has(room.id);
          if (liveRoomMissing) {
            stage = "livekit_create_room";
            try {
              await liveKitAdminRequest(env, "/twirp/livekit.RoomService/CreateRoom", {
                name: room.id, empty_timeout: 31536000, max_participants: room.capacity,
              });
            } catch (createError) {
              // Another app instance may have created the room after ListRooms.
              const refreshed = await liveKitAdminRequest(env, "/twirp/livekit.RoomService/ListRooms", { names: [room.id] });
              if (!(refreshed.rooms || []).some((item) => item.name === room.id)) throw createError;
            }
          }

          stage = "firestore_read_room";
          const docUrl = base + "/rooms/" + room.id;
          let existing = await fetch(docUrl, { headers: firestoreHeaders });
          if (!existing.ok && existing.status !== 404) throw new Error("firestore_read_failed");
          let existingFields = {};
          if (existing.ok) {
            existingFields = (await existing.json()).fields || {};
          }

          // Rebuild missing/stale Firestore metadata even when the LiveKit room
          // already exists. The app's room list filters on status=live and
          // roomType/isSystemRoom, so these fields must always be canonical.
          const now = new Date().toISOString();
          const fields = {
            name: { stringValue: room.name },
            description: { stringValue: "Herkese açık, sürekli aktif ALPHA odası" },
            ownerUid: { stringValue: "__alpha_system__" },
            roomType: { stringValue: "alpha" },
            isSystemRoom: { booleanValue: true },
            category: { stringValue: "Sohbet" },
            roomColor: { stringValue: room.color },
            capacity: { integerValue: String(room.capacity) },
            isPrivate: { booleanValue: false },
            isLocked: { booleanValue: false },
            expiryMode: { stringValue: "kick" },
            status: { stringValue: "live" },
            tags: { arrayValue: { values: [{ stringValue: "ALPHA" }, { stringValue: "Herkese Açık" }] } },
            reportedUsers: { arrayValue: { values: [] } },
            updatedAt: { timestampValue: now },
          };

          if (liveRoomMissing) {
            stage = "firestore_cleanup_stale_participants";
            const staleMembers = await fetch(docUrl + "/participants?pageSize=100", { headers: firestoreHeaders });
            if (staleMembers.status !== 404 && !staleMembers.ok) throw new Error("firestore_participant_list_failed");
            const staleData = staleMembers.ok ? await staleMembers.json() : {};
            for (const member of staleData.documents || []) {
              const removed = await fetch("https://firestore.googleapis.com/v1/" + member.name, {
                method: "DELETE", headers: firestoreHeaders,
              });
              if (!removed.ok && removed.status !== 404) throw new Error("stale_participant_cleanup_failed");
            }
            fields.participantCount = { integerValue: "0" };
          } else if (!existingFields.participantCount) {
            fields.participantCount = { integerValue: "0" };
          }

          if (existing.status === 404) {
            stage = "firestore_create_room_document";
            fields.createdAt = { timestampValue: now };
            const created = await fetch(docUrl + "?currentDocument.exists=false", {
              method: "PATCH", headers: firestoreHeaders, body: JSON.stringify({ fields }),
            });
            if (!created.ok && created.status !== 409) throw new Error("alpha_room_document_create_failed");
            if (created.status === 409) {
              const retry = await fetch(docUrl, { headers: firestoreHeaders });
              if (!retry.ok) throw new Error("alpha_room_document_race_recovery_failed");
            }
          } else {
            stage = "firestore_repair_room_document";
            const updateMask = Object.keys(fields).map((field) => "updateMask.fieldPaths=" + encodeURIComponent(field)).join("&");
            const updated = await fetch(docUrl + "?" + updateMask, {
              method: "PATCH", headers: firestoreHeaders, body: JSON.stringify({ fields }),
            });
            if (!updated.ok) throw new Error("alpha_room_document_repair_failed");
          }
        }
        return json({ rooms: ALPHA_ROOM_DEFINITIONS.map(({ id, name, capacity }) => ({ id, name, capacity })) }, 200, headers);
      } catch (error) {
        const reason = String(error?.message || error);
        const status = reason.includes("not_configured") ? 503 : 502;
        const safeCause = reason.replace(/[^A-Za-z0-9_:\-]/g, "").slice(0, 100) || "unknown";
        return json({
          error: status === 503 ? reason : "alpha_rooms_setup_failed",
          stage,
          cause: safeCause,
        }, status, headers);
      }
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
      const kickedUrl = roomUrl + "/kickedUsers/" + encodeURIComponent(user.uid);
      // The Firebase ID token is used only to authenticate the caller above.
      // Room membership and kicked-user records are server-owned, so read and
      // commit them with the service-account token instead of client Firestore
      // rules (which intentionally deny direct access to kickedUsers).
      const googleToken = await getGoogleAccessToken(env);
      const authHeader = { authorization: "Bearer " + googleToken };
      const [roomResponse, memberResponse, profileResponse, kickedResponse] = await Promise.all([
        fetch(roomUrl, { headers: authHeader }), fetch(memberUrl, { headers: authHeader }),
        fetch(profileUrl, { headers: authHeader }), fetch(kickedUrl, { headers: authHeader }),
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
      if (kickedResponse.ok) return json({ error: "room_access_revoked" }, 403, headers);
      if (kickedResponse.status !== 404) return json({ error: "firestore_unavailable" }, 502, headers);
      if (!profileResponse.ok) return json({ error: "profile_unavailable" }, 412, headers);
      if (roomFields.isLocked?.booleanValue === true && roomFields.ownerUid?.stringValue !== user.uid) {
        return json({ error: "room_locked" }, 403, headers);
      }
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
      let token;
      try {
        token = await mintLiveKitToken(env, user.uid, roomId, roomFields, memberFields);
      } catch (_) {
        return json({ error: "token_issue_failed_retry" }, 502, headers);
      }
      const commit = await fetch(base + ":commit", {
        method: "POST", headers: { ...authHeader, "content-type": "application/json" },
        body: JSON.stringify({ writes: [
          { update: { name: memberUrl, fields: memberFields }, currentDocument: { exists: false } },
          { update: { name: roomUrl, fields: nextRoomFields }, updateMask: { fieldPaths: ["participantCount", "updatedAt"] }, currentDocument: { updateTime: roomDocument.updateTime } },
        ] }),
      });
      if (commit.status === 409 || commit.status === 400) return json({ error: "room_changed_retry" }, 409, headers);
      if (!commit.ok) return json({ error: "room_join_denied" }, 403, headers);
      return json(token, 200, headers);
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

    const feedResponse = await handleFeedRequest(request, env, headers, url.pathname, verifyFirebaseIdToken);
    if (feedResponse) return feedResponse;

    const friendRelationshipResponse = await handleFriendRelationship(request, env, headers, url.pathname, verifyFirebaseIdToken);
    if (friendRelationshipResponse) return friendRelationshipResponse;

    const friendResponse = await handleFriendRequest(request, env, headers, url.pathname, verifyFirebaseIdToken);
    if (friendResponse) return friendResponse;

    const economyResponse = await handleRoomEconomyRequest(request, env, headers, url.pathname, verifyFirebaseIdToken);
    if (economyResponse) return economyResponse;

    const spaceGameResponse = await handleSpaceGameRequest(request, env, headers, url.pathname, verifyFirebaseIdToken);
    if (spaceGameResponse) return spaceGameResponse;

    const vampireResponse = await handleVampireRequest(request, env, headers, url.pathname, verifyFirebaseIdToken);
    if (vampireResponse) return vampireResponse;

    const gameResponse = await handleGameRequest(request, env, headers, url.pathname, verifyFirebaseIdToken);
    if (gameResponse) return gameResponse;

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
  async scheduled(_event, env, ctx) {
    ctx.waitUntil(runExpirySweep(env));
  },
};

export { verifyFirebaseIdToken };
