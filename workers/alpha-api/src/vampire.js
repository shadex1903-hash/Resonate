const PROJECT_ID = "alpha-86532";
const ROOT = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";

function reply(data, status = 200, headers = {}) {
  return new Response(JSON.stringify(data), { status, headers: { "content-type": "application/json; charset=utf-8", ...headers } });
}
function s(v) { return { stringValue: String(v) }; }
function n(v) { return { integerValue: String(v) }; }
function b(v) { return { booleanValue: !!v }; }
function arr(v) { return { arrayValue: { values: v.map(x => s(x)) } }; }
function fieldString(fields, key) { return fields?.[key]?.stringValue || ""; }
function fieldNumber(fields, key, fallback = 0) { return Number(fields?.[key]?.integerValue ?? fields?.[key]?.doubleValue ?? fallback); }
async function googleToken(env) {
  if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) throw new Error("firebase_admin_not_configured");
  const a = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT_JSON);
  if (a.project_id !== PROJECT_ID || !a.client_email || !a.private_key) throw new Error("invalid_service_account");
  const now = Math.floor(Date.now() / 1000);
  const enc = value => {
    const bytes = new TextEncoder().encode(JSON.stringify(value)); let binary = "";
    for (const byte of bytes) binary += String.fromCharCode(byte);
    return btoa(binary).replace(/=/g, "").replaceAll("+", "-").replaceAll("/", "_");
  };
  const input = enc({ alg: "RS256", typ: "JWT", kid: a.private_key_id }) + "." + enc({
    iss: a.client_email, scope: "https://www.googleapis.com/auth/datastore",
    aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600,
  });
  const pem = a.private_key.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\\s/g, "");
  const raw = Uint8Array.from(atob(pem), c => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", raw, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const sig = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(input));
  const assertion = input + "." + btoa(String.fromCharCode(...new Uint8Array(sig))).replace(/=/g, "").replaceAll("+", "-").replaceAll("/", "_");
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  if (!response.ok) throw new Error("google_oauth_failed");
  const data = await response.json(); if (!data.access_token) throw new Error("google_oauth_missing_token");
  return data.access_token;
}
async function read(path, token) {
  const r = await fetch(ROOT + "/" + path, { headers: { authorization: "Bearer " + token } });
  if (r.status === 404) return null; if (!r.ok) throw new Error("firestore_read_failed"); return r.json();
}
async function write(token, writes) {
  const r = await fetch(ROOT + ":commit", { method: "POST", headers: { authorization: "Bearer " + token, "content-type": "application/json" }, body: JSON.stringify({ writes }) });
  if (r.status === 400 || r.status === 409) return false; if (!r.ok) throw new Error("firestore_commit_failed"); return true;
}
function safeId(v) { return typeof v === "string" && /^[A-Za-z0-9_-]{1,128}$/.test(v); }
function shuffle(items) {
  const out = [...items];
  for (let i = out.length - 1; i > 0; i--) {
    const j = crypto.getRandomValues(new Uint32Array(1))[0] % (i + 1);
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}
function roleSet(count) {
  const roles = ["vampire", "doctor", "seer"];
  while (roles.length < count) roles.push("villager");
  return roles;
}
export async function handleVampireRequest(request, env, headers, pathname, verifyFirebaseIdToken) {
  const routes = new Set(["/v1/vampire/join", "/v1/vampire/start", "/v1/vampire/night-action", "/v1/vampire/vote", "/v1/vampire/reset", "/v1/vampire/my-role"]);
  if (!routes.has(pathname) || request.method !== "POST") return null;
  const match = (request.headers.get("authorization") || "").match(/^Bearer (.+)$/i);
  if (!match) return reply({ error: "unauthenticated" }, 401, headers);
  let user;
  try { user = await verifyFirebaseIdToken(match[1]); } catch (_) { return reply({ error: "unauthenticated" }, 401, headers); }
  let body; try { body = await request.json(); } catch (_) { return reply({ error: "invalid_json" }, 400, headers); }
  if (!safeId(body?.roomId)) return reply({ error: "invalid_room_id" }, 400, headers);
  try {
    const token = await googleToken(env), uid = user.uid, roomId = body.roomId;
    const room = await read("rooms/" + roomId, token);
    if (!room || room.fields?.status?.stringValue !== "live") return reply({ error: "room_unavailable" }, 404, headers);
    const member = await read("rooms/" + roomId + "/participants/" + uid, token);
    if (!member) return reply({ error: "room_membership_required" }, 403, headers);
    const gamePath = "vampireGames/" + roomId, game = await read(gamePath, token);
    const now = new Date().toISOString();
    if (pathname === "/v1/vampire/join") {
      if (game && game.fields?.status?.stringValue !== "waiting") return reply({ error: "game_already_started" }, 409, headers);
      const playerPath = ROOT + "/" + gamePath + "/players/" + uid;
      const profile = await read("users/" + uid, token);
      const displayName = profile?.fields?.username?.stringValue || profile?.fields?.displayName?.stringValue || "Oyuncu";
      const players = game?.fields?.playerUids?.arrayValue?.values?.map(x => x.stringValue) || [];
      if (!players.includes(uid) && players.length >= 15) return reply({ error: "game_full" }, 409, headers);
      const next = [...new Set([...players, uid])];
      const writes = [{
        update: { name: playerPath, fields: { uid: s(uid), displayName: s(displayName), alive: b(true), joinedAt: { timestampValue: now } } },
        currentDocument: { exists: false },
      }];
      const gameFields = { roomId: s(roomId), status: s("waiting"), phase: s("waiting"), playerUids: arr(next),
        playerCount: n(next.length), round: n(0), updatedAt: { timestampValue: now } };
      if (game) writes.push({ update: { name: ROOT + "/" + gamePath, fields: gameFields },
        updateMask: { fieldPaths: ["playerUids", "playerCount", "updatedAt"] }, currentDocument: { updateTime: game.updateTime } });
      else writes.push({ update: { name: ROOT + "/" + gamePath, fields: { ...gameFields, createdBy: s(uid), createdAt: { timestampValue: now } } }, currentDocument: { exists: false } });
      if (!await write(token, writes)) return reply({ error: "game_changed_retry" }, 409, headers);
      return reply({ ok: true, playerCount: next.length, status: "waiting" }, 200, headers);
    }
    if (!game) return reply({ error: "game_not_found" }, 404, headers);
    if (pathname === "/v1/vampire/my-role") {
      const privateRole = await read(gamePath + "/privateRoles/" + uid, token);
      return reply({ role: fieldString(privateRole?.fields, "role"), phase: fieldString(game.fields, "phase"), status: fieldString(game.fields, "status") }, 200, headers);
    }
    const playerUids = game.fields?.playerUids?.arrayValue?.values?.map(x => x.stringValue) || [];
    if (!playerUids.includes(uid)) return reply({ error: "game_membership_required" }, 403, headers);
    if (pathname === "/v1/vampire/start") {
      const owner = fieldString(room.fields, "ownerUid");
      if (owner !== uid && fieldString(game.fields, "createdBy") !== uid) return reply({ error: "host_only" }, 403, headers);
      if (playerUids.length < 5 || playerUids.length > 15) return reply({ error: "requires_5_to_15_players" }, 409, headers);
      if (game.fields?.status?.stringValue !== "waiting") return reply({ error: "game_already_started" }, 409, headers);
      const roles = shuffle(roleSet(playerUids.length)), writes = [];
      for (let i = 0; i < playerUids.length; i++) {
        writes.push({ update: { name: ROOT + "/" + gamePath + "/privateRoles/" + playerUids[i],
          fields: { role: s(roles[i]), usedAbility: b(false) } }, currentDocument: { exists: false } });
      }
      writes.push({ update: { name: ROOT + "/" + gamePath, fields: { status: s("playing"), phase: s("night"),
        round: n(1), nightDeadline: { timestampValue: new Date(Date.now() + 45000).toISOString() }, updatedAt: { timestampValue: now } } },
        updateMask: { fieldPaths: ["status", "phase", "round", "nightDeadline", "updatedAt"] }, currentDocument: { updateTime: game.updateTime } });
      if (!await write(token, writes)) return reply({ error: "game_changed_retry" }, 409, headers);
      const roleDoc = await read(gamePath + "/privateRoles/" + uid, token);
      return reply({ ok: true, phase: "night", role: roleDoc?.fields?.role?.stringValue || roles[playerUids.indexOf(uid)] }, 200, headers);
    }
    if (pathname === "/v1/vampire/reset") {
      if (fieldString(room.fields, "ownerUid") !== uid && fieldString(game.fields, "createdBy") !== uid) return reply({ error: "host_only" }, 403, headers);
      const ok = await write(token, [{ update: { name: ROOT + "/" + gamePath, fields: {
        status: s("waiting"), phase: s("waiting"), round: n(0), playerUids: arr([]), playerCount: n(0), updatedAt: { timestampValue: now },
      } }, updateMask: { fieldPaths: ["status", "phase", "round", "playerUids", "playerCount", "updatedAt"] }, currentDocument: { updateTime: game.updateTime } }]);
      return reply(ok ? { ok: true } : { error: "game_changed_retry" }, ok ? 200 : 409, headers);
    }
    if (game.fields?.status?.stringValue !== "playing") return reply({ error: "game_not_playing" }, 409, headers);
    const roleDoc = await read(gamePath + "/privateRoles/" + uid, token);
    const role = fieldString(roleDoc?.fields, "role");
    if (!roleDoc || !role) return reply({ error: "role_not_assigned" }, 409, headers);
    const phase = fieldString(game.fields, "phase");
    const targetUid = body?.targetUid;
    if (!safeId(targetUid) || !playerUids.includes(targetUid) || targetUid === uid) return reply({ error: "invalid_target" }, 400, headers);
    if (pathname === "/v1/vampire/night-action") {
      if (phase !== "night") return reply({ error: "not_night_phase" }, 409, headers);
      if (!["vampire", "doctor", "seer"].includes(role)) return reply({ error: "role_has_no_night_action" }, 403, headers);
      const actor = await read(gamePath + "/players/" + uid, token);
      if (!actor || actor.fields?.alive?.booleanValue !== true) return reply({ error: "eliminated_player" }, 403, headers);
      const targetRole = await read(gamePath + "/privateRoles/" + targetUid, token);
      if (role === "vampire" && fieldString(targetRole?.fields, "role") === "vampire") return reply({ error: "cannot_attack_teammate" }, 409, headers);
      const actionPath = ROOT + "/" + gamePath + "/nightActions/" + uid;
      const action = role === "vampire" ? "attack" : role === "doctor" ? "protect" : "inspect";
      const target = await read(gamePath + "/players/" + targetUid, token);
      if (!target || target.fields?.alive?.booleanValue !== true) return reply({ error: "target_not_alive" }, 409, headers);
      const ok = await write(token, [{ update: { name: actionPath, fields: { actorUid: s(uid), targetUid: s(targetUid), action: s(action), createdAt: { timestampValue: now } } } }]);
      if (!ok) return reply({ error: "action_failed" }, 409, headers);
      const actionsResponse = await fetch(ROOT + "/" + gamePath + "/nightActions?pageSize=30", { headers: { authorization: "Bearer " + token } });
      const playerResponse = await fetch(ROOT + "/" + gamePath + "/players?pageSize=30", { headers: { authorization: "Bearer " + token } });
      if (!actionsResponse.ok || !playerResponse.ok) return reply({ error: "night_status_unavailable" }, 502, headers);
      const actionDocs = (await actionsResponse.json()).documents || [];
      const aliveDocs = ((await playerResponse.json()).documents || []).filter(doc => doc.fields?.alive?.booleanValue === true);
      const submitted = new Map(actionDocs.map(doc => [doc.fields?.action?.stringValue, doc.fields?.targetUid?.stringValue]));
      const requiredActions = [];
      for (const aliveDoc of aliveDocs) {
        const aliveUid = fieldString(aliveDoc.fields, "uid");
        const aliveRoleDoc = await read(gamePath + "/privateRoles/" + aliveUid, token);
        const aliveRole = fieldString(aliveRoleDoc?.fields, "role");
        if (aliveRole === "vampire") requiredActions.push("attack");
        if (aliveRole === "doctor") requiredActions.push("protect");
        if (aliveRole === "seer") requiredActions.push("inspect");
      }
      if (requiredActions.every(required => submitted.has(required))) {
        const victimUid = submitted.get("attack");
        const protectedUid = submitted.get("protect");
        const writes = [{
          update: { name: ROOT + "/" + gamePath, fields: {
            phase: s("day"), updatedAt: { timestampValue: now },
            lastNightVictim: s(victimUid && victimUid !== protectedUid ? victimUid : ""),
          } },
          updateMask: { fieldPaths: ["phase", "updatedAt", "lastNightVictim"] },
          currentDocument: { updateTime: game.updateTime },
        }];
        if (victimUid && victimUid !== protectedUid) {
          const victim = await read(gamePath + "/players/" + victimUid, token);
          if (victim?.fields?.alive?.booleanValue === true) {
            writes.push({ update: { name: ROOT + "/" + gamePath + "/players/" + victimUid, fields: { alive: b(false) } },
              updateMask: { fieldPaths: ["alive"] }, currentDocument: { updateTime: victim.updateTime } });
          }
        }
        for (const doc of actionDocs) writes.push({ delete: doc.name });
        if (!await write(token, writes)) return reply({ error: "night_resolution_conflict" }, 409, headers);
        return reply({ ok: true, submitted: true, phase: "day", victimUid: victimUid && victimUid !== protectedUid ? victimUid : null }, 200, headers);
      }
      return reply({ ok: true, submitted: true, waitingForOtherRoles: true }, 200, headers);
    }
    if (pathname === "/v1/vampire/vote") {
      if (phase !== "day") return reply({ error: "not_voting_phase" }, 409, headers);
      const voter = await read(gamePath + "/players/" + uid, token);
      const target = await read(gamePath + "/players/" + targetUid, token);
      if (!voter || voter.fields?.alive?.booleanValue !== true || !target || target.fields?.alive?.booleanValue !== true) return reply({ error: "invalid_vote" }, 409, headers);
      const ok = await write(token, [{ update: { name: ROOT + "/" + gamePath + "/votes/" + uid, fields: {
        voterUid: s(uid), targetUid: s(targetUid), createdAt: { timestampValue: now },
      } } }]);
      if (!ok) return reply({ error: "vote_failed" }, 409, headers);
      const voteResponse = await fetch(ROOT + "/" + gamePath + "/votes?pageSize=30", { headers: { authorization: "Bearer " + token } });
      const playerResponse = await fetch(ROOT + "/" + gamePath + "/players?pageSize=30", { headers: { authorization: "Bearer " + token } });
      if (!voteResponse.ok || !playerResponse.ok) return reply({ error: "vote_status_unavailable" }, 502, headers);
      const voteDocs = (await voteResponse.json()).documents || [], playerDocs = (await playerResponse.json()).documents || [];
      const alivePlayers = playerDocs.filter(doc => doc.fields?.alive?.booleanValue === true);
      const validVotes = voteDocs.filter(doc => alivePlayers.some(p => p.fields?.uid?.stringValue === doc.fields?.voterUid?.stringValue));
      if (validVotes.length >= alivePlayers.length) {
        const tally = new Map();
        for (const vote of validVotes) {
          const target = vote.fields?.targetUid?.stringValue;
          tally.set(target, (tally.get(target) || 0) + 1);
        }
        const top = [...tally.entries()].sort((a, b) => b[1] - a[1]);
        const eliminatedUid = top.length && (top.length === 1 || top[0][1] > top[1][1]) ? top[0][0] : "";
        const writes = [];
        if (eliminatedUid) {
          const eliminated = await read(gamePath + "/players/" + eliminatedUid, token);
          if (eliminated) writes.push({ update: { name: ROOT + "/" + gamePath + "/players/" + eliminatedUid, fields: { alive: b(false) } },
            updateMask: { fieldPaths: ["alive"] }, currentDocument: { updateTime: eliminated.updateTime } });
        }
        for (const vote of voteDocs) writes.push({ delete: vote.name });
        const aliveUids = new Set(alivePlayers.filter(p => p.fields?.uid?.stringValue !== eliminatedUid).map(p => p.fields.uid.stringValue));
        const roles = [];
        for (const aliveUid of aliveUids) {
          const privateDoc = await read(gamePath + "/privateRoles/" + aliveUid, token);
          roles.push(fieldString(privateDoc?.fields, "role"));
        }
        const vampires = roles.filter(r => r === "vampire").length;
        const villagers = roles.length - vampires;
        const finished = vampires === 0 || vampires >= villagers;
        writes.push({ update: { name: ROOT + "/" + gamePath, fields: {
          phase: s(finished ? "finished" : "night"), status: s(finished ? "finished" : "playing"),
          round: n(fieldNumber(game.fields, "round", 1) + 1), updatedAt: { timestampValue: now },
          lastEliminatedUid: s(eliminatedUid), winner: s(finished ? (vampires === 0 ? "villagers" : "vampires") : ""),
        } }, updateMask: { fieldPaths: ["phase", "status", "round", "updatedAt", "lastEliminatedUid", "winner"] },
          currentDocument: { updateTime: game.updateTime } });
        await write(token, writes);
        return reply({ ok: true, submitted: true, phase: finished ? "finished" : "night", eliminatedUid: eliminatedUid || null, winner: finished ? (vampires === 0 ? "villagers" : "vampires") : null }, 200, headers);
      }
      return reply({ ok: true, submitted: true, waitingForVotes: true }, 200, headers);
    }
    return null;
  } catch (error) {
    const message = String(error?.message || error);
    return reply({ error: message.includes("not_configured") ? message : "vampire_game_unavailable" }, message.includes("not_configured") ? 503 : 502, headers);
  }
}
