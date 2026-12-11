const PROJECT_ID = "alpha-86532";
const ROOT = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
const s = value => ({ stringValue: String(value) });
const n = value => ({ integerValue: String(value) });
const b = value => ({ booleanValue: !!value });
const list = values => ({ arrayValue: { values: values.map(s) } });
const getString = (fields, key) => fields?.[key]?.stringValue || "";
const getNumber = (fields, key, fallback = 0) => Number(fields?.[key]?.integerValue ?? fallback);
const validId = value => typeof value === "string" && /^[A-Za-z0-9_-]{1,128}$/.test(value);
function response(data, status, headers) {
  return new Response(JSON.stringify(data), { status, headers: { "content-type": "application/json; charset=utf-8", ...headers } });
}
async function accessToken(env) {
  if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) throw new Error("firebase_admin_not_configured");
  const account = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT_JSON);
  if (account.project_id !== PROJECT_ID || !account.client_email || !account.private_key) throw new Error("invalid_service_account");
  const encode = value => {
    const bytes = new TextEncoder().encode(JSON.stringify(value)); let raw = "";
    for (const byte of bytes) raw += String.fromCharCode(byte);
    return btoa(raw).replace(/=/g, "").replaceAll("+", "-").replaceAll("/", "_");
  };
  const now = Math.floor(Date.now() / 1000);
  const unsigned = encode({ alg: "RS256", typ: "JWT", kid: account.private_key_id }) + "." + encode({
    iss: account.client_email, scope: "https://www.googleapis.com/auth/datastore",
    aud: "https://oauth2.googleapis.com/token", iat: now, exp: now + 3600,
  });
  const pem = account.private_key.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\\s/g, "");
  const key = await crypto.subtle.importKey("pkcs8", Uint8Array.from(atob(pem), c => c.charCodeAt(0)),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned));
  const assertion = unsigned + "." + btoa(String.fromCharCode(...new Uint8Array(signature))).replace(/=/g, "").replaceAll("+", "-").replaceAll("/", "_");
  const tokenResponse = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST", headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  if (!tokenResponse.ok) throw new Error("google_oauth_failed");
  return (await tokenResponse.json()).access_token;
}
async function read(path, token) {
  const result = await fetch(ROOT + "/" + path, { headers: { authorization: "Bearer " + token } });
  if (result.status === 404) return null;
  if (!result.ok) throw new Error("firestore_read_failed");
  return result.json();
}
async function commit(token, writes) {
  const result = await fetch(ROOT + ":commit", { method: "POST",
    headers: { authorization: "Bearer " + token, "content-type": "application/json" },
    body: JSON.stringify({ writes }) });
  if (result.status === 400 || result.status === 409) return false;
  if (!result.ok) throw new Error("firestore_commit_failed");
  return true;
}
async function collection(path, token) {
  const result = await fetch(ROOT + "/" + path + "?pageSize=100", { headers: { authorization: "Bearer " + token } });
  if (!result.ok) throw new Error("firestore_list_failed");
  return (await result.json()).documents || [];
}
function shuffle(values) {
  const output = [...values];
  for (let i = output.length - 1; i > 0; i--) {
    const j = crypto.getRandomValues(new Uint32Array(1))[0] % (i + 1);
    [output[i], output[j]] = [output[j], output[i]];
  }
  return output;
}
const TASKS = ["engine_fuel", "navigation", "shield_calibration", "oxygen_filter", "reactor_alignment", "comms_repair"];
export async function handleSpaceGameRequest(request, env, headers, pathname, verifyFirebaseIdToken) {
  const actions = new Set(["join", "start", "role", "task", "sabotage", "repair", "kill", "report", "meeting", "vote", "state", "reset"]);
  const match = pathname.match(/^\/v1\/space-game\/(join|start|role|task|sabotage|repair|kill|report|meeting|vote|state|reset)$/);
  if (!match || request.method !== "POST") return null;
  const auth = (request.headers.get("authorization") || "").match(/^Bearer (.+)$/i);
  if (!auth) return response({ error: "unauthenticated" }, 401, headers);
  let user;
  try { user = await verifyFirebaseIdToken(auth[1]); } catch (_) { return response({ error: "unauthenticated" }, 401, headers); }
  let body;
  try { body = await request.json(); } catch (_) { return response({ error: "invalid_json" }, 400, headers); }
  const roomId = body?.roomId, action = match[1];
  if (!validId(roomId)) return response({ error: "invalid_room_id" }, 400, headers);
  try {
    const token = await accessToken(env), uid = user.uid, gamePath = "spaceGames/" + roomId;
    const room = await read("rooms/" + roomId, token);
    if (!room || getString(room.fields, "status") !== "live") return response({ error: "room_unavailable" }, 404, headers);
    if (!await read("rooms/" + roomId + "/participants/" + uid, token)) return response({ error: "room_membership_required" }, 403, headers);
    const game = await read(gamePath, token), now = new Date().toISOString();
    if (action === "join") {
      if (game && getString(game.fields, "status") !== "waiting") return response({ error: "game_already_started" }, 409, headers);
      const playerDocs = await collection(gamePath + "/players", token).catch(() => []);
      const existing = playerDocs.find(doc => getString(doc.fields, "uid") === uid);
      if (!existing && playerDocs.length >= 12) return response({ error: "game_full" }, 409, headers);
      const profile = await read("users/" + uid, token);
      const name = getString(profile?.fields, "username") || getString(profile?.fields, "displayName") || "Oyuncu";
      const writes = [{ update: { name: ROOT + "/" + gamePath + "/players/" + uid,
        fields: { uid: s(uid), displayName: s(name), alive: b(true), tasksDone: n(0), joinedAt: { timestampValue: now } } } }];
      const playerUids = [...new Set([...playerDocs.map(doc => getString(doc.fields, "uid")), uid])];
      const gameFields = { roomId: s(roomId), status: s("waiting"), phase: s("waiting"), playerUids: list(playerUids),
        playerCount: n(playerUids.length), crewTasksDone: n(0), crewTasksTotal: n(0), updatedAt: { timestampValue: now } };
      if (game) writes.push({ update: { name: ROOT + "/" + gamePath, fields: gameFields },
        updateMask: { fieldPaths: ["playerUids", "playerCount", "updatedAt"] }, currentDocument: { updateTime: game.updateTime } });
      else writes.push({ update: { name: ROOT + "/" + gamePath, fields: { ...gameFields, createdBy: s(uid), createdAt: { timestampValue: now } } }, currentDocument: { exists: false } });
      if (!await commit(token, writes)) return response({ error: "game_changed_retry" }, 409, headers);
      return response({ ok: true, playerCount: playerUids.length, status: "waiting" }, 200, headers);
    }
    if (!game) return response({ error: "game_not_found" }, 404, headers);
    const playerUids = game.fields?.playerUids?.arrayValue?.values?.map(value => value.stringValue) || [];
    if (!playerUids.includes(uid)) return response({ error: "game_membership_required" }, 403, headers);
    if (action === "state") {
      const players = await collection(gamePath + "/players", token);
      const publicPlayers = players.map(doc => ({ uid: getString(doc.fields, "uid"), displayName: getString(doc.fields, "displayName"),
        alive: doc.fields?.alive?.booleanValue === true, tasksDone: getNumber(doc.fields, "tasksDone") }));
      return response({ ok: true, status: getString(game.fields, "status"), phase: getString(game.fields, "phase"),
        round: getNumber(game.fields, "round"), players: publicPlayers, crewTasksDone: getNumber(game.fields, "crewTasksDone"),
        crewTasksTotal: getNumber(game.fields, "crewTasksTotal"), meetingOpen: game.fields?.meetingOpen?.booleanValue === true,
        sabotage: getString(game.fields, "activeSabotage") }, 200, headers);
    }
    if (action === "start") {
      if (getString(room.fields, "ownerUid") !== uid && getString(game.fields, "createdBy") !== uid) return response({ error: "host_only" }, 403, headers);
      if (playerUids.length < 4 || playerUids.length > 12) return response({ error: "requires_4_to_12_players" }, 409, headers);
      if (getString(game.fields, "status") !== "waiting") return response({ error: "game_already_started" }, 409, headers);
      const roles = shuffle(playerUids.map((_, index) => index < Math.max(1, Math.floor(playerUids.length / 4)) ? "vampire" : "crew"));
      const writes = [];
      for (let i = 0; i < playerUids.length; i++) {
        writes.push({ update: { name: ROOT + "/" + gamePath + "/privateRoles/" + playerUids[i],
          fields: { role: s(roles[i]), taskIds: list(roles[i] === "crew" ? shuffle(TASKS).slice(0, 3) : []), taskCount: n(0) } }, currentDocument: { exists: false } });
      }
      writes.push({ update: { name: ROOT + "/" + gamePath, fields: { status: s("playing"), phase: s("tasks"), round: n(1),
        meetingOpen: b(false), crewTasksDone: n(0), crewTasksTotal: n(roles.filter(role => role === "crew").length * 3),
        activeSabotage: s(""), updatedAt: { timestampValue: now } } },
        updateMask: { fieldPaths: ["status", "phase", "round", "meetingOpen", "crewTasksDone", "crewTasksTotal", "activeSabotage", "updatedAt"] },
        currentDocument: { updateTime: game.updateTime } });
      if (!await commit(token, writes)) return response({ error: "game_changed_retry" }, 409, headers);
      return response({ ok: true, phase: "tasks", role: roles[playerUids.indexOf(uid)] }, 200, headers);
    }
    if (action === "reset") {
      if (getString(room.fields, "ownerUid") !== uid && getString(game.fields, "createdBy") !== uid) return response({ error: "host_only" }, 403, headers);
      const players = await collection(gamePath + "/players", token);
      const roles = await collection(gamePath + "/privateRoles", token);
      const votes = await collection(gamePath + "/votes", token);
      const bodies = await collection(gamePath + "/bodies", token);
      const writes = [...players, ...roles, ...votes, ...bodies].map(doc => ({ delete: doc.name }));
      writes.push({ update: { name: ROOT + "/" + gamePath, fields: { status: s("waiting"), phase: s("waiting"),
        playerUids: list([]), playerCount: n(0), round: n(0), meetingOpen: b(false), activeSabotage: s(""),
        crewTasksDone: n(0), crewTasksTotal: n(0), updatedAt: { timestampValue: now } } },
        updateMask: { fieldPaths: ["status", "phase", "playerUids", "playerCount", "round", "meetingOpen", "activeSabotage", "crewTasksDone", "crewTasksTotal", "updatedAt"] },
        currentDocument: { updateTime: game.updateTime } });
      return response(await commit(token, writes) ? { ok: true } : { error: "game_changed_retry" },
        200, headers);
    }
    if (getString(game.fields, "status") !== "playing") return response({ error: "game_not_playing" }, 409, headers);
    const player = await read(gamePath + "/players/" + uid, token);
    if (!player || player.fields?.alive?.booleanValue !== true) return response({ error: "eliminated_player" }, 403, headers);
    const roleDoc = await read(gamePath + "/privateRoles/" + uid, token);
    const role = getString(roleDoc?.fields, "role");
    if (action === "role") return response({ ok: true, role, taskIds: roleDoc?.fields?.taskIds?.arrayValue?.values?.map(v => v.stringValue) || [] }, 200, headers);
    if (action === "task") {
      if (role !== "crew" || getString(game.fields, "phase") !== "tasks" || typeof body.taskId !== "string") return response({ error: "invalid_task" }, 409, headers);
      const tasks = roleDoc.fields?.taskIds?.arrayValue?.values?.map(v => v.stringValue) || [];
      const completed = roleDoc.fields?.completedTasks?.arrayValue?.values?.map(v => v.stringValue) || [];
      if (!tasks.includes(body.taskId) || completed.includes(body.taskId)) return response({ error: "task_unavailable" }, 409, headers);
      const next = [...completed, body.taskId], done = getNumber(game.fields, "crewTasksDone") + 1;
      const total = getNumber(game.fields, "crewTasksTotal");
      const finished = done >= total;
      const writes = [
        { update: { name: ROOT + "/" + gamePath + "/privateRoles/" + uid, fields: { completedTasks: list(next), taskCount: n(next.length) } },
          updateMask: { fieldPaths: ["completedTasks", "taskCount"] }, currentDocument: { updateTime: roleDoc.updateTime } },
        { update: { name: ROOT + "/" + gamePath + "/players/" + uid, fields: { tasksDone: n(next.length) } },
          updateMask: { fieldPaths: ["tasksDone"] }, currentDocument: { updateTime: player.updateTime } },
        { update: { name: ROOT + "/" + gamePath, fields: { crewTasksDone: n(done), status: s(finished ? "finished" : "playing"),
          phase: s(finished ? "finished" : "tasks"), winner: s(finished ? "crew" : ""), updatedAt: { timestampValue: now } } },
          updateMask: { fieldPaths: ["crewTasksDone", "status", "phase", "winner", "updatedAt"] }, currentDocument: { updateTime: game.updateTime } },
      ];
      if (!await commit(token, writes)) return response({ error: "task_conflict" }, 409, headers);
      return response({ ok: true, completed: next.length, total: tasks.length, winner: finished ? "crew" : null }, 200, headers);
    }
    if (action === "sabotage") {
      if (role !== "vampire" || getString(game.fields, "phase") !== "tasks" ||
          !["oxygen", "reactor", "communications"].includes(body.system)) return response({ error: "invalid_sabotage" }, 403, headers);
      const sabotageEnd = new Date(Date.now() + 45000).toISOString();
      const ok = await commit(token, [{ update: { name: ROOT + "/" + gamePath, fields: {
        activeSabotage: s(body.system), sabotageBy: s(uid), sabotageDeadline: { timestampValue: sabotageEnd }, updatedAt: { timestampValue: now },
      } }, updateMask: { fieldPaths: ["activeSabotage", "sabotageBy", "sabotageDeadline", "updatedAt"] }, currentDocument: { updateTime: game.updateTime } }]);
      return response(ok ? { ok: true, sabotage: body.system } : { error: "sabotage_conflict" }, ok ? 200 : 409, headers);
    }
    if (action === "kill") {
      if (role !== "vampire" || getString(game.fields, "phase") !== "tasks") return response({ error: "kill_not_allowed" }, 403, headers);
      const targetUid = body.targetUid;
      if (!validId(targetUid) || targetUid === uid || !playerUids.includes(targetUid)) return response({ error: "invalid_target" }, 400, headers);
      const target = await read(gamePath + "/players/" + targetUid, token);
      if (!target || target.fields?.alive?.booleanValue !== true) return response({ error: "target_not_alive" }, 409, headers);
      const victimRole = await read(gamePath + "/privateRoles/" + targetUid, token);
      if (getString(victimRole?.fields, "role") !== "crew") return response({ error: "cannot_attack_teammate" }, 403, headers);
      const round = getNumber(game.fields, "round", 1);
      if (getNumber(game.fields, "lastKillRound", 0) === round) return response({ error: "kill_already_used_this_round" }, 409, headers);
      const writes = [
        { update: { name: ROOT + "/" + gamePath + "/players/" + targetUid, fields: { alive: b(false), eliminatedAt: { timestampValue: now } } }, updateMask: { fieldPaths: ["alive", "eliminatedAt"] }, currentDocument: { updateTime: target.updateTime } },
        { update: { name: ROOT + "/" + gamePath + "/bodies/" + targetUid, fields: { playerUid: s(targetUid), reported: b(false), createdAt: { timestampValue: now } } }, currentDocument: { exists: false } },
        { update: { name: ROOT + "/" + gamePath, fields: { lastKillRound: n(round), updatedAt: { timestampValue: now } } }, updateMask: { fieldPaths: ["lastKillRound", "updatedAt"] }, currentDocument: { updateTime: game.updateTime } },
      ];
      if (!await commit(token, writes)) return response({ error: "kill_conflict" }, 409, headers);
      return response({ ok: true, message: "target_eliminated" }, 200, headers);
    }
    if (action === "repair") {
      if (role !== "crew" || !getString(game.fields, "activeSabotage")) return response({ error: "no_repairable_sabotage" }, 409, headers);
      const ok = await commit(token, [{ update: { name: ROOT + "/" + gamePath, fields: { activeSabotage: s(""), sabotageBy: s(""), updatedAt: { timestampValue: now } } }, updateMask: { fieldPaths: ["activeSabotage", "sabotageBy", "updatedAt"] }, currentDocument: { updateTime: game.updateTime } }]);
      return response(ok ? { ok: true, message: "sabotage_repaired" } : { error: "repair_conflict" }, ok ? 200 : 409, headers);
    }
    if (action === "report" || action === "meeting") {
      const targetUid = body.targetUid || "";
      if (action === "report") {
        if (!validId(targetUid) || !playerUids.includes(targetUid) || targetUid === uid) return response({ error: "invalid_body_report" }, 400, headers);
        const bodyDoc = await read(gamePath + "/bodies/" + targetUid, token);
        if (!bodyDoc || bodyDoc.fields?.reported?.booleanValue === true) return response({ error: "body_not_available" }, 409, headers);
        if (!await commit(token, [{ update: { name: ROOT + "/" + gamePath + "/bodies/" + targetUid, fields: { reported: b(true), reportedBy: s(uid) } }, updateMask: { fieldPaths: ["reported", "reportedBy"] }, currentDocument: { updateTime: bodyDoc.updateTime } }])) return response({ error: "body_report_conflict" }, 409, headers);
      }
      if (game.fields?.meetingOpen?.booleanValue === true) return response({ error: "meeting_already_open" }, 409, headers);
      const writes = [{ update: { name: ROOT + "/" + gamePath, fields: { phase: s("meeting"), meetingOpen: b(true),
        meetingReason: s(action === "report" ? "body_report" : "emergency"), reportedBy: s(uid),
        reportedPlayer: s(targetUid), activeSabotage: s(""), updatedAt: { timestampValue: now } } },
        updateMask: { fieldPaths: ["phase", "meetingOpen", "meetingReason", "reportedBy", "reportedPlayer", "activeSabotage", "updatedAt"] },
        currentDocument: { updateTime: game.updateTime } }];
      if (!await commit(token, writes)) return response({ error: "meeting_conflict" }, 409, headers);
      return response({ ok: true, phase: "meeting" }, 200, headers);
    }
    if (action === "vote") {
      if (getString(game.fields, "phase") !== "meeting" || game.fields?.meetingOpen?.booleanValue !== true) return response({ error: "meeting_not_open" }, 409, headers);
      const targetUid = body.targetUid === "skip" ? "skip" : body.targetUid;
      if (!validId(targetUid) && targetUid !== "skip") return response({ error: "invalid_vote" }, 400, headers);
      if (targetUid !== "skip" && !playerUids.includes(targetUid)) return response({ error: "invalid_vote" }, 400, headers);
      const votePath = ROOT + "/" + gamePath + "/votes/" + uid;
      if (await read(gamePath + "/votes/" + uid, token)) return response({ error: "already_voted" }, 409, headers);
      if (!await commit(token, [{ update: { name: votePath, fields: { voterUid: s(uid), targetUid: s(targetUid), createdAt: { timestampValue: now } } }, currentDocument: { exists: false } }])) return response({ error: "vote_conflict" }, 409, headers);
      const votes = await collection(gamePath + "/votes", token), players = await collection(gamePath + "/players", token);
      const alive = players.filter(doc => doc.fields?.alive?.booleanValue === true);
      if (votes.length < alive.length) return response({ ok: true, waitingForVotes: true, votes: votes.length, required: alive.length }, 200, headers);
      const tally = new Map();
      for (const vote of votes) { const target = getString(vote.fields, "targetUid"); tally.set(target, (tally.get(target) || 0) + 1); }
      const ranked = [...tally.entries()].filter(([target]) => target !== "skip").sort((a, b) => b[1] - a[1]);
      const ejected = ranked.length && (ranked.length === 1 || ranked[0][1] > ranked[1][1]) ? ranked[0][0] : "";
      const ejectedPlayer = ejected ? await read(gamePath + "/players/" + ejected, token) : null;
      const ejectedRole = ejected ? await read(gamePath + "/privateRoles/" + ejected, token) : null;
      const remaining = alive.filter(doc => getString(doc.fields, "uid") !== ejected);
      const vampireDocs = [];
      for (const doc of remaining) {
        const privateDoc = await read(gamePath + "/privateRoles/" + getString(doc.fields, "uid"), token);
        if (getString(privateDoc?.fields, "role") === "vampire") vampireDocs.push(doc);
      }
      const crewCount = remaining.length - vampireDocs.length;
      const winner = vampireDocs.length === 0 ? "crew" : vampireDocs.length >= crewCount ? "vampires" : "";
      const writes = votes.map(doc => ({ delete: doc.name }));
      if (ejected && ejectedPlayer) writes.push({ update: { name: ROOT + "/" + gamePath + "/players/" + ejected, fields: { alive: b(false) } },
        updateMask: { fieldPaths: ["alive"] }, currentDocument: { updateTime: ejectedPlayer.updateTime } });
      writes.push({ update: { name: ROOT + "/" + gamePath, fields: { status: s(winner ? "finished" : "playing"),
        phase: s(winner ? "finished" : "tasks"), meetingOpen: b(false), round: n(getNumber(game.fields, "round", 1) + 1),
        lastEjectedUid: s(ejected), lastEjectedRole: s(getString(ejectedRole?.fields, "role")),
        winner: s(winner), updatedAt: { timestampValue: now } } },
        updateMask: { fieldPaths: ["status", "phase", "meetingOpen", "round", "lastEjectedUid", "lastEjectedRole", "winner", "updatedAt"] },
        currentDocument: { updateTime: game.updateTime } });
      if (!await commit(token, writes)) return response({ error: "vote_resolution_conflict" }, 409, headers);
      return response({ ok: true, phase: winner ? "finished" : "tasks", ejectedUid: ejected || null,
        ejectedRole: getString(ejectedRole?.fields, "role") || null, winner: winner || null }, 200, headers);
    }
    return response({ error: "unsupported_action" }, 400, headers);
  } catch (error) {
    const message = String(error?.message || error);
    return response({ error: message.includes("not_configured") ? message : "space_game_unavailable" },
      message.includes("not_configured") ? 503 : 502, headers);
  }
}
