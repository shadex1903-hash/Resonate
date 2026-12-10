import { getGoogleToken } from "./games.js";

const PROJECT_ID = "alpha-86532";
const FREE = { extensions: 15, friendAdds: 5, micEntries: 15 };
const PLUS = { extensions: 30, friendAdds: 10, micEntries: 30 };

function json(data, status = 200, headers = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", ...headers },
  });
}

function numberField(fields, name, fallback = 0) {
  const value = fields?.[name]?.integerValue ?? fields?.[name]?.doubleValue;
  if (value === undefined) return fallback;
  const number = Number(value);
  return Number.isSafeInteger(number) ? number : NaN;
}

function mapFields(fields, name) {
  return fields?.[name]?.mapValue?.fields || {};
}

function isPlus(fields, nowMs) {
  const expiry = fields?.plusExpiresAt?.timestampValue
    ? Date.parse(fields.plusExpiresAt.timestampValue) : 0;
  return fields?.plusActive?.booleanValue === true && Number.isFinite(expiry) && expiry > nowMs;
}

export function dailyLimitFor(action, plus) {
  if (!Object.prototype.hasOwnProperty.call(FREE, action)) throw new RangeError("invalid_daily_action");
  return (plus ? PLUS : FREE)[action];
}

export function extensionSeconds(payment, targetPlus) {
  if (payment === "daily") return targetPlus ? 500 : 250;
  if (payment === "gold") return targetPlus ? 400 : 200;
  throw new RangeError("invalid_extension_payment");
}

async function authenticate(request, headers, verifyFirebaseIdToken) {
  const authorization = request.headers.get("authorization") || "";
  const match = authorization.match(/^Bearer (.+)$/i);
  if (!match) return { response: json({ error: "unauthenticated" }, 401, headers) };
  try { return { user: await verifyFirebaseIdToken(match[1]) }; }
  catch (_) { return { response: json({ error: "unauthenticated" }, 401, headers) }; }
}

async function readDocument(base, path, googleToken) {
  const response = await fetch(base + "/" + path, {
    headers: { authorization: "Bearer " + googleToken },
  });
  if (response.status === 404) return null;
  if (!response.ok) throw new Error("firestore_read_failed");
  return response.json();
}

async function commitWrites(base, googleToken, writes) {
  const response = await fetch(base + ":commit", {
    method: "POST",
    headers: { authorization: "Bearer " + googleToken, "content-type": "application/json" },
    body: JSON.stringify({ writes }),
  });
  if (response.status === 409 || response.status === 400) return false;
  if (!response.ok) throw new Error("firestore_commit_failed");
  return true;
}

export async function handleRoomEconomyRequest(request, env, headers, pathname, verifyFirebaseIdToken) {
  const isDailyAction = pathname === "/v1/users/daily-action";
  const isExtension = pathname === "/v1/rooms/extend";
  if (request.method !== "POST" || (!isDailyAction && !isExtension)) return null;
  const auth = await authenticate(request, headers, verifyFirebaseIdToken);
  if (auth.response) return auth.response;
  let body;
  try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
  const uid = auth.user.uid;
  const roomId = body?.roomId;
  if (isExtension && (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId))) {
    return json({ error: "invalid_room_id" }, 400, headers);
  }
  if (isDailyAction && !["extensions", "friendAdds", "micEntries"].includes(body?.action)) {
    return json({ error: "invalid_action" }, 400, headers);
  }
  if (isDailyAction && body.action === "micEntries" &&
      (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId))) {
    return json({ error: "room_required_for_microphone" }, 400, headers);
  }
  const targetUid = isExtension
    ? (typeof body.targetUid === "string" && body.targetUid.trim() ? body.targetUid.trim() : uid)
    : uid;
  if (targetUid.length > 150) return json({ error: "invalid_target_uid" }, 400, headers);

  try {
    const googleToken = await getGoogleToken(env);
    const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
    const profileUrl = base + "/users/" + encodeURIComponent(uid);
    const profile = await readDocument(base, "users/" + encodeURIComponent(uid), googleToken);
    if (!profile) return json({ error: "profile_not_found" }, 404, headers);
    const nowMs = Date.now();
    const now = new Date(nowMs).toISOString();
    const today = now.slice(0, 10);
    const profileFields = profile.fields || {};

    if (isDailyAction) {
      const action = body.action;
      const plus = isPlus(profileFields, nowMs);
      const limit = dailyLimitFor(action, plus);
      const existingUsage = mapFields(profileFields, "dailyUsage");
      const usage = existingUsage.date?.stringValue === today ? { ...existingUsage } : {};
      const used = Number(usage[action]?.integerValue || usage[action]?.doubleValue || 0);
      if (!Number.isSafeInteger(used) || used < 0) return json({ error: "invalid_daily_usage" }, 409, headers);
      if (used >= limit) return json({ error: "daily_limit_reached", used, limit }, 429, headers);

      let participant = null, participantUrl = null, participantFields = null;
      if (action === "micEntries") {
        participantUrl = base + "/rooms/" + encodeURIComponent(roomId) + "/participants/" + encodeURIComponent(uid);
        participant = await readDocument(base, "rooms/" + encodeURIComponent(roomId) + "/participants/" + encodeURIComponent(uid), googleToken);
        if (!participant) return json({ error: "room_membership_required" }, 403, headers);
        participantFields = participant.fields || {};
        if (participantFields.isSpeaker?.booleanValue !== true || participantFields.isRoomMuted?.booleanValue === true) {
          return json({ error: "active_unmuted_speaker_required" }, 403, headers);
        }
      }

      usage.date = { stringValue: today };
      usage[action] = { integerValue: String(used + 1) };
      let seconds = action === "micEntries" ? (plus ? 500 : 300) : (action === "extensions" && plus ? 500 : 0);
      const writes = [{
        update: { name: profileUrl, fields: {
          dailyUsage: { mapValue: { fields: usage } }, updatedAt: { timestampValue: now },
        } }, updateMask: { fieldPaths: ["dailyUsage", "updatedAt"] },
        currentDocument: { updateTime: profile.updateTime },
      }];

      if (participant) {
        const isAdmin = participantFields.isAdmin?.booleanValue === true;
        const expiry = participantFields.speakerExpiresAt?.timestampValue
          ? Date.parse(participantFields.speakerExpiresAt.timestampValue) : 0;
        if (participantFields.isSpeaker?.booleanValue === true && !isAdmin &&
            Number.isFinite(expiry) && expiry > nowMs) {
          seconds = 0;
        }
        if (seconds > 0) {
          const remaining = numberField(participantFields, "timeRemainingSeconds", 0);
          if (!Number.isSafeInteger(remaining) || remaining < 0 || remaining + seconds > Number.MAX_SAFE_INTEGER) {
            return json({ error: "invalid_participant_timer" }, 409, headers);
          }
          const memberFields = {
            timeRemainingSeconds: { integerValue: String(remaining + seconds) },
            updatedAt: { timestampValue: now },
          };
          const masks = ["timeRemainingSeconds", "updatedAt"];
          if (participantFields.isSpeaker?.booleanValue === true && !isAdmin) {
            memberFields.speakerExpiresAt = { timestampValue: new Date(nowMs + seconds * 1000).toISOString() };
            masks.push("speakerExpiresAt");
          }
          writes.push({
            update: { name: participantUrl, fields: memberFields },
            updateMask: { fieldPaths: masks },
            currentDocument: { updateTime: participant.updateTime },
          });
        }
      }
      const ok = await commitWrites(base, googleToken, writes);
      if (!ok) return json({ error: "daily_action_changed_retry" }, 409, headers);
      return json({ used: used + 1, limit, seconds }, 200, headers);
    }

    const callerMemberPath = "rooms/" + encodeURIComponent(roomId) + "/participants/" + encodeURIComponent(uid);
    const targetMemberPath = "rooms/" + encodeURIComponent(roomId) + "/participants/" + encodeURIComponent(targetUid);
    const roomPath = "rooms/" + encodeURIComponent(roomId);
    const [room, caller, target, targetProfile] = await Promise.all([
      readDocument(base, roomPath, googleToken),
      readDocument(base, callerMemberPath, googleToken),
      readDocument(base, targetMemberPath, googleToken),
      targetUid === uid ? Promise.resolve(profile) : readDocument(base, "users/" + encodeURIComponent(targetUid), googleToken),
    ]);
    if (!room || room.fields?.status?.stringValue !== "live" || !caller || !target || !targetProfile) {
      return json({ error: "active_room_membership_required" }, 403, headers);
    }
    const callerPlus = isPlus(profileFields, nowMs);
    const targetPlus = isPlus(targetProfile.fields || {}, nowMs);
    if (!callerPlus && targetUid !== uid) return json({ error: "plus_required_to_extend_other_users" }, 403, headers);

    const existingUsage = mapFields(profileFields, "dailyUsage");
    const usage = existingUsage.date?.stringValue === today ? { ...existingUsage } : {};
    const used = Number(usage.extensions?.integerValue || usage.extensions?.doubleValue || 0);
    if (!Number.isSafeInteger(used) || used < 0) return json({ error: "invalid_daily_usage" }, 409, headers);
    const limit = dailyLimitFor("extensions", callerPlus);
    let seconds, payment, nextBalance = null;
    const writes = [];
    if (used < limit) {
      seconds = extensionSeconds("daily", targetPlus);
      payment = "daily";
      usage.date = { stringValue: today };
      usage.extensions = { integerValue: String(used + 1) };
      writes.push({
        update: { name: profileUrl, fields: {
          dailyUsage: { mapValue: { fields: usage } }, updatedAt: { timestampValue: now },
        } }, updateMask: { fieldPaths: ["dailyUsage", "updatedAt"] },
        currentDocument: { updateTime: profile.updateTime },
      });
    } else {
      const balance = numberField(profileFields, "goldBalance", 0);
      if (!Number.isSafeInteger(balance) || balance < 2) return json({ error: "insufficient_gold_for_extension", required: 2 }, 409, headers);
      seconds = extensionSeconds("gold", targetPlus);
      payment = "gold";
      nextBalance = balance - 2;
      writes.push({
        update: { name: profileUrl, fields: {
          goldBalance: { integerValue: String(nextBalance) }, updatedAt: { timestampValue: now },
        } }, updateMask: { fieldPaths: ["goldBalance", "updatedAt"] },
        currentDocument: { updateTime: profile.updateTime },
      });
    }

    const targetFields = target.fields || {};
    const currentExpiry = targetFields.speakerExpiresAt?.timestampValue
      ? Date.parse(targetFields.speakerExpiresAt.timestampValue) : nowMs;
    const remaining = numberField(targetFields, "timeRemainingSeconds", 0);
    if (!Number.isFinite(currentExpiry) || !Number.isSafeInteger(remaining) ||
        remaining < 0 || remaining + seconds > Number.MAX_SAFE_INTEGER) {
      return json({ error: "invalid_target_timer" }, 409, headers);
    }
    const memberFields = {
      timeRemainingSeconds: { integerValue: String(remaining + seconds) },
      updatedAt: { timestampValue: now },
    };
    const memberMask = ["timeRemainingSeconds", "updatedAt"];
    if (targetFields.isSpeaker?.booleanValue === true) {
      memberFields.speakerExpiresAt = { timestampValue: new Date(Math.max(nowMs, currentExpiry) + seconds * 1000).toISOString() };
      memberMask.push("speakerExpiresAt");
    }
    writes.push({
      update: { name: base + "/" + targetMemberPath, fields: memberFields },
      updateMask: { fieldPaths: memberMask },
      currentDocument: { updateTime: target.updateTime },
    });

    if (room.fields?.ownerUid?.stringValue === targetUid) {
      const oldHostExpiry = room.fields?.hostExpiresAt?.timestampValue
        ? Date.parse(room.fields.hostExpiresAt.timestampValue) : nowMs;
      if (!Number.isFinite(oldHostExpiry)) return json({ error: "invalid_host_timer" }, 409, headers);
      writes.push({
        update: { name: base + "/" + roomPath, fields: {
          hostExpiresAt: { timestampValue: new Date(Math.max(nowMs, oldHostExpiry) + seconds * 1000).toISOString() },
          updatedAt: { timestampValue: now },
        } }, updateMask: { fieldPaths: ["hostExpiresAt", "updatedAt"] },
        currentDocument: { updateTime: room.updateTime },
      });
    }
    const ok = await commitWrites(base, googleToken, writes);
    if (!ok) return json({ error: "extension_changed_retry" }, 409, headers);
    return json({
      secondsAdded: seconds, used: payment === "daily" ? used + 1 : used,
      limit, targetUid, payment, goldSpent: payment === "gold" ? 2 : 0,
      ...(nextBalance === null ? {} : { balanceAfter: nextBalance }),
    }, 200, headers);
  } catch (_) {
    return json({ error: "room_economy_service_unavailable" }, 503, headers);
  }
}


export async function handleFriendRequest(request, env, headers, pathname, verifyFirebaseIdToken) {
  if (pathname !== "/v1/friends/request" || request.method !== "POST") return null;
  const auth = await authenticate(request, headers, verifyFirebaseIdToken);
  if (auth.response) return auth.response;
  let body;
  try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
  const uid = auth.user.uid;
  const receiverUid = typeof body?.receiverUid === "string" ? body.receiverUid.trim() : "";
  if (!receiverUid || receiverUid.length > 150 || receiverUid === uid ||
      !/^[A-Za-z0-9_-]+$/.test(receiverUid)) {
    return json({ error: "invalid_receiver_uid" }, 400, headers);
  }
  const requestId = [uid, receiverUid].sort().join("_");
  try {
    const googleToken = await getGoogleToken(env);
    const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
    const requestPath = "friendRequests/" + encodeURIComponent(requestId);
    const [existing, sender, receiver] = await Promise.all([
      readDocument(base, requestPath, googleToken),
      readDocument(base, "users/" + encodeURIComponent(uid), googleToken),
      readDocument(base, "users/" + encodeURIComponent(receiverUid), googleToken),
    ]);
    if (existing) return json({ requestId, existing: true }, 200, headers);
    if (!sender || !receiver) return json({ error: "profile_not_found" }, 404, headers);
    const nowMs = Date.now(), now = new Date(nowMs).toISOString();
    const senderFields = sender.fields || {}, receiverFields = receiver.fields || {};
    const plus = isPlus(senderFields, nowMs);
    const usageFields = mapFields(senderFields, "dailyUsage");
    const usage = usageFields.date?.stringValue === now.slice(0, 10) ? { ...usageFields } : {};
    const used = Number(usage.friendAdds?.integerValue || usage.friendAdds?.doubleValue || 0);
    const limit = dailyLimitFor("friendAdds", plus);
    if (!Number.isSafeInteger(used) || used < 0) return json({ error: "invalid_daily_usage" }, 409, headers);
    if (used >= limit) return json({ error: "daily_limit_reached", used, limit }, 429, headers);
    const stringValue = (fields, ...names) => {
      for (const name of names) {
        const value = fields?.[name]?.stringValue;
        if (typeof value === "string" && value) return value;
      }
      return "";
    };
    const rating = (fields) => {
      const count = numberField(fields, "ratingCount", 0);
      const total = numberField(fields, "ratingTotal", 0);
      return Number.isFinite(count) && Number.isFinite(total) && count > 0 ? total / count : 0;
    };
    usage.date = { stringValue: now.slice(0, 10) };
    usage.friendAdds = { integerValue: String(used + 1) };
    const writes = [
      {
        update: { name: base + "/users/" + encodeURIComponent(uid), fields: {
          dailyUsage: { mapValue: { fields: usage } }, updatedAt: { timestampValue: now },
        } }, updateMask: { fieldPaths: ["dailyUsage", "updatedAt"] },
        currentDocument: { updateTime: sender.updateTime },
      },
      {
        update: { name: base + "/" + requestPath, fields: {
          senderId: { stringValue: uid }, recieverId: { stringValue: receiverUid },
          senderProfileImgUrl: { stringValue: stringValue(senderFields, "profileImageUrl", "photoUrl") },
          recieverProfileImgUrl: { stringValue: stringValue(receiverFields, "profileImageUrl", "photoUrl") },
          senderUsername: { stringValue: stringValue(senderFields, "username", "userName") },
          recieverUsername: { stringValue: stringValue(receiverFields, "username", "userName") },
          senderName: { stringValue: stringValue(senderFields, "displayName", "name") },
          recieverName: { stringValue: stringValue(receiverFields, "displayName", "name") },
          requestStatus: { stringValue: "sent" }, requestSentByUserId: { stringValue: uid },
          docId: { stringValue: requestId },
          users: { arrayValue: { values: [{ stringValue: uid }, { stringValue: receiverUid }] } },
          senderRating: { doubleValue: rating(senderFields) },
          recieverRating: { doubleValue: rating(receiverFields) },
          fromUid: { stringValue: uid }, toUid: { stringValue: receiverUid },
          status: { stringValue: "sent" },
          createdAt: { timestampValue: now }, updatedAt: { timestampValue: now },
        } }, currentDocument: { exists: false },
      },
    ];
    const ok = await commitWrites(base, googleToken, writes);
    if (!ok) return json({ error: "friend_request_changed_retry" }, 409, headers);
    return json({ requestId, used: used + 1, limit }, 200, headers);
  } catch (_) {
    return json({ error: "friend_request_service_unavailable" }, 503, headers);
  }
}


export async function handleFriendRelationship(request, env, headers, pathname, verifyFirebaseIdToken) {
  const isAccept = pathname === "/v1/friends/accept";
  const isDelete = pathname === "/v1/friends/delete";
  if ((!isAccept && !isDelete) || request.method !== "POST") return null;
  const auth = await authenticate(request, headers, verifyFirebaseIdToken);
  if (auth.response) return auth.response;
  let body;
  try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
  const requestId = typeof body?.requestId === "string" ? body.requestId.trim() : "";
  if (!requestId || requestId.length > 310 || !/^[A-Za-z0-9_-]+$/.test(requestId)) {
    return json({ error: "invalid_request_id" }, 400, headers);
  }
  try {
    const googleToken = await getGoogleToken(env);
    const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
    const path = "friendRequests/" + encodeURIComponent(requestId);
    const doc = await readDocument(base, path, googleToken);
    if (!doc) return json({ error: "friend_request_not_found" }, 404, headers);
    const fields = doc.fields || {};
    const uid = auth.user.uid;
    const users = fields.users?.arrayValue?.values?.map((value) => value.stringValue) || [];
    if (isAccept) {
      if (fields.toUid?.stringValue !== uid || fields.status?.stringValue !== "sent") {
        return json({ error: "friend_request_forbidden" }, 403, headers);
      }
      const now = new Date().toISOString();
      const ok = await commitWrites(base, googleToken, [{
        update: { name: doc.name, fields: {
          requestStatus: { stringValue: "accepted" },
          status: { stringValue: "accepted" },
          updatedAt: { timestampValue: now },
        } }, updateMask: { fieldPaths: ["requestStatus", "status", "updatedAt"] },
        currentDocument: { updateTime: doc.updateTime },
      }]);
      if (!ok) return json({ error: "friend_request_changed_retry" }, 409, headers);
      return json({ accepted: true }, 200, headers);
    }
    if (!users.includes(uid)) return json({ error: "friend_request_forbidden" }, 403, headers);
    const response = await fetch(base + ":commit", {
      method: "POST",
      headers: { authorization: "Bearer " + googleToken, "content-type": "application/json" },
      body: JSON.stringify({ writes: [{
        delete: doc.name,
        currentDocument: { updateTime: doc.updateTime },
      }] }),
    });
    if (response.status === 409 || response.status === 400) return json({ error: "friend_request_changed_retry" }, 409, headers);
    if (!response.ok) throw new Error("friend_request_delete_failed");
    return json({ deleted: true }, 200, headers);
  } catch (_) {
    return json({ error: "friend_relationship_service_unavailable" }, 503, headers);
  }
}
