const PROJECT_ID = "alpha-86532";

function json(data, status = 200, headers = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", ...headers },
  });
}

function integerField(fields, name) {
  const value = fields?.[name]?.integerValue ?? fields?.[name]?.doubleValue ?? 0;
  const number = Number(value);
  return Number.isSafeInteger(number) ? number : NaN;
}

function integerArrayField(fields, name) {
  const values = fields?.[name]?.arrayValue?.values || [];
  return values.map((value) => Number(value.integerValue ?? value.doubleValue)).filter(Number.isInteger);
}

function stringArrayField(fields, name) {
  return (fields?.[name]?.arrayValue?.values || [])
    .map((value) => value.stringValue).filter((value) => typeof value === "string");
}

export function chooseMineVoteWinner(voteCounts, randomValue = 0) {
  if (!Array.isArray(voteCounts) || voteCounts.length !== 9 ||
      voteCounts.some((count) => !Number.isSafeInteger(count) || count < 0)) {
    throw new TypeError("nine_nonnegative_vote_counts_required");
  }
  const highest = Math.max(...voteCounts);
  const candidates = voteCounts.map((count, index) => count === highest ? index : -1).filter((index) => index >= 0);
  if (highest === 0) {
    if (!Number.isSafeInteger(randomValue) || randomValue < 0) throw new TypeError("valid_random_value_required");
    return randomValue % 9;
  }
  if (!Number.isSafeInteger(randomValue) || randomValue < 0) throw new TypeError("valid_random_value_required");
  return candidates[randomValue % candidates.length];
}

export const SHARED_WHEEL_COLORS = Object.freeze([
  "red", "blue", "green", "yellow", "purple", "orange", "white",
]);
export const SHARED_WHEEL_CHIPS = Object.freeze([1, 5, 10, 50, 100]);
export const SHARED_WHEEL_MAX_COLORS = 5;
export const SHARED_WHEEL_MAX_STAKE = 500;

/**
 * Validate one player's complete per-round color stakes.
 * Amounts are accumulated per color from the 1/5/10/50/100 Gold chips.
 * The caller must still verify the user's balance and atomically persist stakes.
 */
export function validateSharedWheelBets(bets) {
  if (!bets || typeof bets !== "object" || Array.isArray(bets)) {
    return { valid: false, error: "invalid_bets" };
  }
  const entries = Object.entries(bets).filter(([, amount]) => amount !== 0);
  if (entries.length < 1) return { valid: false, error: "empty_bets" };
  if (entries.length > SHARED_WHEEL_MAX_COLORS) {
    return { valid: false, error: "too_many_colors" };
  }
  let total = 0;
  const normalized = {};
  for (const [color, amount] of entries) {
    if (!SHARED_WHEEL_COLORS.includes(color)) {
      return { valid: false, error: "invalid_color" };
    }
    if (!Number.isSafeInteger(amount) || amount < 1) {
      return { valid: false, error: "invalid_bet_amount" };
    }
    total += amount;
    if (!Number.isSafeInteger(total) || total > SHARED_WHEEL_MAX_STAKE) {
      return { valid: false, error: "stake_limit_exceeded" };
    }
    normalized[color] = amount;
  }
  return { valid: true, total, bets: normalized };
}

export function calculateSharedWheelPayout(bets, multipliers, winningColor) {
  const validated = validateSharedWheelBets(bets);
  if (!validated.valid) throw new TypeError(validated.error);
  if (!SHARED_WHEEL_COLORS.includes(winningColor)) throw new TypeError("invalid_winning_color");
  if (!multipliers || typeof multipliers !== "object" || Array.isArray(multipliers)) {
    throw new TypeError("invalid_multipliers");
  }
  const multiplier = multipliers[winningColor];
  if (!Number.isSafeInteger(multiplier) || multiplier < 1) {
    throw new TypeError("invalid_winning_multiplier");
  }
  const winningStake = validated.bets[winningColor] || 0;
  return {
    winningColor,
    multiplier,
    winningStake,
    payout: winningStake * multiplier,
    net: winningStake * multiplier - validated.total,
  };
}

export function wheelRewardForRoll(roll) {
  if (!Number.isInteger(roll) || roll < 0 || roll > 99) throw new RangeError("roll_must_be_0_to_99");
  if (roll < 35) return 0;
  if (roll < 75) return 1;
  if (roll < 95) return 2;
  return 3;
}

export function minesCashoutReward(safeCount) {
  return [0, 1, 1, 2, 3, 5, 8, 12][safeCount] ?? 0;
}

export function selectMinePositions(randomBytes) {
  if (randomBytes !== undefined) {
    if (!(randomBytes instanceof Uint8Array) || randomBytes.length < 2) throw new TypeError("at_least_two_random_bytes_required");
    const selected = new Set();
    for (const byte of randomBytes) {
      if (byte < 252) selected.add(byte % 9);
      if (selected.size === 2) break;
    }
    if (selected.size !== 2) throw new RangeError("not_enough_unique_random_values");
    return [...selected];
  }

  const cells = [0, 1, 2, 3, 4, 5, 6, 7, 8];
  for (let i = cells.length - 1; i > 0; i -= 1) {
    const range = i + 1;
    const limit = Math.floor(256 / range) * range;
    let byte;
    do { byte = crypto.getRandomValues(new Uint8Array(1))[0]; } while (byte >= limit);
    const j = byte % range;
    [cells[i], cells[j]] = [cells[j], cells[i]];
  }
  return cells.slice(0, 2);
}

async function authenticate(request, headers, verifyFirebaseIdToken) {
  const authorization = request.headers.get("authorization") || "";
  const match = authorization.match(/^Bearer (.+)$/i);
  if (!match) return { response: json({ error: "unauthenticated" }, 401, headers) };
  try {
    return { user: await verifyFirebaseIdToken(match[1]) };
  } catch (_) {
    return { response: json({ error: "unauthenticated" }, 401, headers) };
  }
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

async function queryWheelBets(base, googleToken, roomId, round) {
  const response = await fetch(base + ":runQuery", {
    method: "POST",
    headers: { authorization: "Bearer " + googleToken, "content-type": "application/json" },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: "roomMiniGameBets" }],
        where: {
          compositeFilter: {
            op: "AND",
            filters: [
              { fieldFilter: { field: { fieldPath: "roomId" }, op: "EQUAL", value: { stringValue: roomId } } },
              { fieldFilter: { field: { fieldPath: "round" }, op: "EQUAL", value: { integerValue: String(round) } } },
            ],
          },
        },
        limit: 100,
      },
    }),
  });
  if (!response.ok) throw new Error("wheel_bets_query_failed");
  const rows = await response.json();
  if (!Array.isArray(rows)) throw new Error("wheel_bets_query_invalid");
  const documents = rows.map((row) => row?.document).filter(Boolean);
  if (documents.length >= 100) throw new Error("wheel_bet_participant_limit_exceeded");
  return documents;
}

function mapIntegerFields(fields, name) {
  const nested = fields?.[name]?.mapValue?.fields || {};
  return Object.fromEntries(Object.entries(nested).map(([key, value]) => [
    key, Number(value.integerValue ?? value.doubleValue),
  ]));
}

export async function getGoogleToken(env) {
  if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) throw new Error("firebase_admin_not_configured");
  const account = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT_JSON);
  if (!account.client_email || !account.private_key || account.project_id !== PROJECT_ID) throw new Error("invalid_service_account");
  const now = Math.floor(Date.now() / 1000);
  const encode = (value) => {
    const bytes = new TextEncoder().encode(JSON.stringify(value));
    let binary = "";
    for (const byte of bytes) binary += String.fromCharCode(byte);
    return btoa(binary).replace(/=/g, "").replaceAll("+", "-").replaceAll("/", "_");
  };
  const header = encode({ alg: "RS256", typ: "JWT", kid: account.private_key_id });
  const payload = encode({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/datastore",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  });
  const pem = account.private_key.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  const binary = atob(pem);
  const keyBytes = Uint8Array.from(binary, (char) => char.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", keyBytes, { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"]);
  const input = header + "." + payload;
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(input));
  const encodedSignature = btoa(String.fromCharCode(...new Uint8Array(signature))).replace(/=/g, "").replaceAll("+", "-").replaceAll("/", "_");
  const assertion = input + "." + encodedSignature;
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  if (!response.ok) throw new Error("google_oauth_failed");
  const data = await response.json();
  if (!data.access_token) throw new Error("google_oauth_missing_token");
  return data.access_token;
}

export async function handleGameRequest(request, env, headers, pathname, verifyFirebaseIdToken) {
  const routes = new Set([
    "/v1/games/wheel/play",
    "/v1/games/mines/start",
    "/v1/games/mines/reveal",
    "/v1/games/mines/cashout",
    "/v1/room-games/wheel/spin",
    "/v1/room-games/wheel/bet",
    "/v1/room-games/wheel/settle",
    "/v1/room-games/wheel/state",
    "/v1/room-games/mines/start",
    "/v1/room-games/mines/reveal",
    "/v1/room-games/mines/vote",
    "/v1/room-games/mines/resolve",
    "/v1/room-games/mines/cashout",
  ]);
  if (!routes.has(pathname) || request.method !== "POST") return null;
  const auth = await authenticate(request, headers, verifyFirebaseIdToken);
  if (auth.response) return auth.response;
  let body;
  try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }
  const sharedMinesRoute = pathname.startsWith("/v1/room-games/mines/");
  if (sharedMinesRoute && (typeof body?.roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(body.roomId))) {
    return json({ error: "invalid_room_id" }, 400, headers);
  }
  if (!sharedMinesRoute && pathname !== "/v1/games/wheel/play" &&
      pathname !== "/v1/games/mines/start" &&
      (typeof body?.sessionId !== "string" || !/^[A-Za-z0-9_-]{1,150}$/.test(body.sessionId))) {
    return json({ error: "invalid_session_id" }, 400, headers);
  }
  if ((pathname === "/v1/games/mines/reveal" || pathname === "/v1/room-games/mines/reveal" ||
       pathname === "/v1/room-games/mines/vote") &&
      (!Number.isInteger(body?.index) || body.index < 0 || body.index > 8)) {
    return json({ error: "invalid_cell" }, 400, headers);
  }

  try {
    const googleToken = await getGoogleToken(env);
    const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
    const uid = auth.user.uid;
    if (pathname === "/v1/room-games/wheel/state" || pathname === "/v1/room-games/wheel/settle") {
      const roomId = body?.roomId;
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId)) {
        return json({ error: "invalid_room_id" }, 400, headers);
      }
      const member = await readDocument(base,
        "rooms/" + encodeURIComponent(roomId) + "/participants/" + encodeURIComponent(uid), googleToken);
      if (!member) return json({ error: "room_membership_required" }, 403, headers);
      const gamePath = "roomMiniGames/" + encodeURIComponent(roomId);
      const game = await readDocument(base, gamePath, googleToken);
      if (!game || game.fields?.game?.stringValue !== "wheel") {
        return json({ error: "wheel_round_not_found" }, 404, headers);
      }
      const round = integerField(game.fields, "round");
      if (!Number.isSafeInteger(round) || round < 1) return json({ error: "invalid_room_game_state" }, 409, headers);
      const ownBet = await readDocument(base,
        "roomMiniGameBets/" + encodeURIComponent(roomId + "_" + round + "_" + uid), googleToken);
      if (pathname === "/v1/room-games/wheel/state") {
        return json({
          roomId, round, status: game.fields.status?.stringValue || "unknown",
          bettingEndsAt: game.fields.bettingEndsAt?.timestampValue || null,
          winningColor: game.fields.winningColor?.stringValue || null,
          winningMultiplier: integerField(game.fields, "winningMultiplier"),
          multipliers: mapIntegerFields(game.fields, "multipliers"),
          bets: Object.fromEntries(SHARED_WHEEL_COLORS.map((color) => [color, integerField(ownBet?.fields, color)]).filter(([, amount]) => amount > 0)),
          total: integerField(ownBet?.fields, "total"),
        }, 200, headers);
      }
      if (game.fields.status?.stringValue === "settled") {
        const receipt = await readDocument(base,
          "wheelSettlementReceipts/" + encodeURIComponent(roomId + "_" + round + "_" + uid), googleToken);
        return json({
          roomId, round, status: "settled",
          winningColor: game.fields.winningColor?.stringValue || null,
          winningMultiplier: integerField(game.fields, "winningMultiplier"),
          payoutGold: integerField(receipt?.fields, "payoutGold"),
        }, 200, headers);
      }
      if (game.fields.status?.stringValue !== "betting") {
        return json({ error: "wheel_round_not_settleable" }, 409, headers);
      }
      const endsAt = Date.parse(game.fields.bettingEndsAt?.timestampValue || "");
      if (!Number.isFinite(endsAt) || Date.now() < endsAt) {
        return json({ error: "wheel_betting_still_open", bettingEndsAt: game.fields.bettingEndsAt?.timestampValue || null }, 409, headers);
      }
      const multipliers = mapIntegerFields(game.fields, "multipliers");
      if (SHARED_WHEEL_COLORS.some((color) =>
        !Number.isSafeInteger(multipliers[color]) || multipliers[color] < 2 || multipliers[color] > 10)) {
        return json({ error: "invalid_wheel_multipliers" }, 409, headers);
      }
      const random = crypto.getRandomValues(new Uint32Array(1))[0];
      const winningColor = SHARED_WHEEL_COLORS[random % SHARED_WHEEL_COLORS.length];
      const winningMultiplier = multipliers[winningColor];
      const betDocuments = await queryWheelBets(base, googleToken, roomId, round);
      const writes = [];
      const payoutByUid = new Map();
      for (const betDocument of betDocuments) {
        const fields = betDocument.fields || {};
        const bettorUid = fields.uid?.stringValue;
        if (typeof bettorUid !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(bettorUid)) {
          return json({ error: "invalid_wheel_bet_owner" }, 409, headers);
        }
        const amounts = Object.fromEntries(SHARED_WHEEL_COLORS.map((color) => [color, integerField(fields, color)]).filter(([, amount]) => amount > 0));
        const validation = validateSharedWheelBets(amounts);
        if (!validation.valid || integerField(fields, "total") !== validation.total ||
            fields.roomId?.stringValue !== roomId || integerField(fields, "round") !== round) {
          return json({ error: "invalid_wheel_bet_record" }, 409, headers);
        }
        const payout = (validation.bets[winningColor] || 0) * winningMultiplier;
        if (!Number.isSafeInteger(payout)) return json({ error: "wheel_payout_overflow" }, 409, headers);
        payoutByUid.set(bettorUid, payout);
        const profile = await readDocument(base, "users/" + encodeURIComponent(bettorUid), googleToken);
        const balance = integerField(profile?.fields, "goldBalance");
        const balanceAfter = balance + payout;
        if (!profile || !Number.isSafeInteger(balance) || balance < 0 || !Number.isSafeInteger(balanceAfter)) {
          return json({ error: "wheel_bettor_wallet_invalid" }, 409, headers);
        }
        if (payout > 0) {
          writes.push({
            update: { name: base + "/users/" + encodeURIComponent(bettorUid), fields: {
              goldBalance: { integerValue: String(balanceAfter) }, updatedAt: { timestampValue: new Date().toISOString() },
            } },
            updateMask: { fieldPaths: ["goldBalance", "updatedAt"] },
            currentDocument: { updateTime: profile.updateTime },
          });
        }
        const receiptPath = "wheelSettlementReceipts/" + encodeURIComponent(roomId + "_" + round + "_" + bettorUid);
        writes.push({
          update: { name: base + "/" + receiptPath, fields: {
            uid: { stringValue: bettorUid }, roomId: { stringValue: roomId },
            round: { integerValue: String(round) }, winningColor: { stringValue: winningColor },
            winningMultiplier: { integerValue: String(winningMultiplier) },
            payoutGold: { integerValue: String(payout) }, createdAt: { timestampValue: new Date().toISOString() },
          } },
          currentDocument: { exists: false },
        });
      }
      writes.push({
        update: { name: base + "/" + gamePath, fields: {
          status: { stringValue: "settled" }, winningColor: { stringValue: winningColor },
          winningMultiplier: { integerValue: String(winningMultiplier) },
          settledAt: { timestampValue: new Date().toISOString() },
        } },
        updateMask: { fieldPaths: ["status", "winningColor", "winningMultiplier", "settledAt"] },
        currentDocument: { updateTime: game.updateTime },
      });
      const settled = await commitWrites(base, googleToken, writes);
      if (!settled) return json({ error: "wheel_settlement_conflict_retry" }, 409, headers);
      return json({
        roomId, round, status: "settled", winningColor, winningMultiplier,
        payoutGold: payoutByUid.get(uid) || 0,
      }, 200, headers);
    }

    if (pathname === "/v1/room-games/wheel/bet") {
      const roomId = body?.roomId;
      const color = body?.color;
      const chip = body?.chip;
      const requestId = body?.requestId;
      if (typeof requestId !== "string" || !/^[A-Za-z0-9_-]{8,100}$/.test(requestId)) return json({ error: "invalid_request_id" }, 400, headers);
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId)) return json({ error: "invalid_room_id" }, 400, headers);
      if (!SHARED_WHEEL_COLORS.includes(color)) return json({ error: "invalid_color" }, 400, headers);
      if (!SHARED_WHEEL_CHIPS.includes(chip)) return json({ error: "invalid_chip" }, 400, headers);
      const member = await readDocument(base, "rooms/" + encodeURIComponent(roomId) + "/participants/" + encodeURIComponent(uid), googleToken);
      if (!member) return json({ error: "room_membership_required" }, 403, headers);
      const gamePath = "roomMiniGames/" + encodeURIComponent(roomId);
      const gameUrl = base + "/" + gamePath;
      let game = await readDocument(base, gamePath, googleToken);
      const nowMs = Date.now();
      const now = new Date(nowMs).toISOString();
      if (game?.fields?.game?.stringValue === "mines" && game.fields.status?.stringValue === "active") {
        return json({ error: "room_mines_round_active" }, 409, headers);
      }
      const existingGame = game;
      const isExpiredBettingRound = game?.fields?.game?.stringValue === "wheel" &&
        game.fields?.status?.stringValue === "betting" &&
        Date.parse(game.fields?.bettingEndsAt?.timestampValue || "") <= nowMs;
      if (isExpiredBettingRound ||
          (game?.fields?.game?.stringValue === "wheel" && game.fields?.status?.stringValue !== "settled" &&
           game.fields?.status?.stringValue !== "betting")) {
        return json({ error: "wheel_settlement_pending" }, 409, headers);
      }
      if (!game || game.fields?.game?.stringValue !== "wheel" ||
          game.fields?.status?.stringValue === "settled") {
        const previousRound = game ? integerField(game.fields, "round") : 0;
        if (!Number.isSafeInteger(previousRound) || previousRound < 0) return json({ error: "invalid_room_game_state" }, 409, headers);
        const multipliers = Object.fromEntries(SHARED_WHEEL_COLORS.map((key) => [key, 2 + (crypto.getRandomValues(new Uint32Array(1))[0] % 9)]));
        const round = previousRound + 1;
        const fields = {
          roomId: { stringValue: roomId }, game: { stringValue: "wheel" },
          status: { stringValue: "betting" }, round: { integerValue: String(round) },
          bettingEndsAt: { timestampValue: new Date(nowMs + 30000).toISOString() },
          multipliers: { mapValue: { fields: Object.fromEntries(Object.entries(multipliers).map(([key, value]) => [key, { integerValue: String(value) }])) } },
          updatedAt: { timestampValue: now },
        };
        const write = game
          ? { update: { name: gameUrl, fields }, updateMask: { fieldPaths: Object.keys(fields) }, currentDocument: { updateTime: game.updateTime } }
          : { update: { name: gameUrl, fields }, currentDocument: { exists: false } };
        const opened = await commitWrites(base, googleToken, [write]);
        if (!opened) return json({ error: "wheel_round_changed_retry" }, 409, headers);
        game = { fields };
      }
      const round = integerField(game.fields, "round");
      const betPath = "roomMiniGameBets/" + encodeURIComponent(roomId + "_" + round + "_" + uid);
      const betUrl = base + "/" + betPath;
      const previous = await readDocument(base, betPath, googleToken);
      const bets = {};
      for (const key of SHARED_WHEEL_COLORS) {
        const amount = integerField(previous?.fields, key);
        if (amount > 0) bets[key] = amount;
      }
      bets[color] = (bets[color] || 0) + chip;
      const validation = validateSharedWheelBets(bets);
      if (!validation.valid) return json({ error: validation.error }, 409, headers);
      const requestPath = "wheelBetRequests/" + encodeURIComponent(uid + "_" + requestId);
      const requestUrl = base + "/" + requestPath;
      const priorRequest = await readDocument(base, requestPath, googleToken);
      if (priorRequest) return json({ error: "duplicate_bet_request" }, 409, headers);
      const profileUrl = base + "/users/" + encodeURIComponent(uid);
      const profile = await readDocument(base, "users/" + encodeURIComponent(uid), googleToken);
      if (!profile) return json({ error: "profile_not_found" }, 404, headers);
      const balance = integerField(profile.fields, "goldBalance");
      if (!Number.isSafeInteger(balance) || balance < chip) return json({ error: "insufficient_gold", required: chip }, 409, headers);
      const betFields = {
        roomId: { stringValue: roomId }, round: { integerValue: String(round) }, uid: { stringValue: uid },
        ...Object.fromEntries(SHARED_WHEEL_COLORS.map((key) => [key, { integerValue: String(validation.bets[key] || 0) }])),
        total: { integerValue: String(validation.total) }, updatedAt: { timestampValue: now },
      };
      const betWrite = previous
        ? { update: { name: betUrl, fields: betFields }, updateMask: { fieldPaths: Object.keys(betFields) }, currentDocument: { updateTime: previous.updateTime } }
        : { update: { name: betUrl, fields: betFields }, currentDocument: { exists: false } };
      const ok = await commitWrites(base, googleToken, [
        { update: { name: profileUrl, fields: { goldBalance: { integerValue: String(balance - chip) }, updatedAt: { timestampValue: now } } },
          updateMask: { fieldPaths: ["goldBalance", "updatedAt"] }, currentDocument: { updateTime: profile.updateTime } },
        betWrite,
        { update: { name: requestUrl, fields: { uid: { stringValue: uid }, roomId: { stringValue: roomId }, round: { integerValue: String(round) }, createdAt: { timestampValue: now } } }, currentDocument: { exists: false } },
        { update: { name: base + "/miniGameTransactions/" + crypto.randomUUID().replaceAll("-", ""), fields: {
          uid: { stringValue: uid }, roomId: { stringValue: roomId }, game: { stringValue: "shared_wheel_bet" },
          entryGold: { integerValue: String(chip) }, rewardGold: { integerValue: "0" },
          round: { integerValue: String(round) }, color: { stringValue: color }, createdAt: { timestampValue: now },
        } }, currentDocument: { exists: false } },
      ]);
      if (!ok) return json({ error: "wheel_bet_changed_retry" }, 409, headers);
      return json({ roomId, round, bets: validation.bets, total: validation.total, balanceAfter: balance - chip,
        bettingEndsAt: game.fields.bettingEndsAt?.timestampValue || null }, 200, headers);
    }

    if (pathname === "/v1/room-games/wheel/spin") {
      const roomId = body?.roomId;
      if (typeof roomId !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(roomId)) {
        return json({ error: "invalid_room_id" }, 400, headers);
      }
      const roomMember = await readDocument(base,
        "rooms/" + encodeURIComponent(roomId) + "/participants/" + encodeURIComponent(uid), googleToken);
      if (!roomMember) return json({ error: "room_membership_required" }, 403, headers);
      const profileUrl = base + "/users/" + encodeURIComponent(uid);
      const profile = await readDocument(base, "users/" + encodeURIComponent(uid), googleToken);
      if (!profile) return json({ error: "profile_not_found" }, 404, headers);
      const balance = integerField(profile.fields, "goldBalance");
      if (!Number.isSafeInteger(balance) || balance < 1) return json({ error: "insufficient_gold", required: 1 }, 409, headers);
      const gameUrl = base + "/roomMiniGames/" + encodeURIComponent(roomId);
      const game = await readDocument(base, "roomMiniGames/" + encodeURIComponent(roomId), googleToken);
      if (game?.fields?.game?.stringValue === "mines" && game.fields.status?.stringValue === "active") {
        return json({ error: "room_mines_round_active" }, 409, headers);
      }
      const previousRound = game ? integerField(game.fields, "round") : 0;
      if (!Number.isSafeInteger(previousRound) || previousRound < 0) return json({ error: "invalid_room_game_state" }, 409, headers);
      let randomWord;
      do { randomWord = crypto.getRandomValues(new Uint32Array(1))[0]; } while (randomWord >= 4294967200);
      const roll = randomWord % 100;
      const rewardGold = wheelRewardForRoll(roll);
      const balanceAfter = balance - 1 + rewardGold;
      const round = previousRound + 1;
      const now = new Date().toISOString();
      const gameFields = {
        roomId: { stringValue: roomId }, game: { stringValue: "wheel" },
        round: { integerValue: String(round) }, roll: { integerValue: String(roll) },
        rewardGold: { integerValue: String(rewardGold) }, lastPlayerUid: { stringValue: uid },
        updatedAt: { timestampValue: now },
      };
      const gameWrite = game
        ? { update: { name: gameUrl, fields: gameFields }, updateMask: { fieldPaths: Object.keys(gameFields) }, currentDocument: { updateTime: game.updateTime } }
        : { update: { name: gameUrl, fields: gameFields }, currentDocument: { exists: false } };
      const transactionId = crypto.randomUUID().replaceAll("-", "");
      const ok = await commitWrites(base, googleToken, [
        { update: { name: profileUrl, fields: { goldBalance: { integerValue: String(balanceAfter) }, updatedAt: { timestampValue: now } } },
          updateMask: { fieldPaths: ["goldBalance", "updatedAt"] }, currentDocument: { updateTime: profile.updateTime } },
        gameWrite,
        { update: { name: base + "/miniGameTransactions/" + transactionId, fields: {
          uid: { stringValue: uid }, roomId: { stringValue: roomId }, game: { stringValue: "shared_wheel" },
          entryGold: { integerValue: "1" }, rewardGold: { integerValue: String(rewardGold) },
          round: { integerValue: String(round) }, createdAt: { timestampValue: now },
        } }, currentDocument: { exists: false } },
      ]);
      if (!ok) return json({ error: "room_game_changed_retry" }, 409, headers);
      return json({ roomId, game: "wheel", round, roll, rewardGold, balanceAfter }, 200, headers);
    }

    if (sharedMinesRoute) {
      const roomId = body.roomId;
      const member = await readDocument(base,
        "rooms/" + encodeURIComponent(roomId) + "/participants/" + encodeURIComponent(uid), googleToken);
      if (!member) return json({ error: "room_membership_required" }, 403, headers);
      const gamePath = "roomMiniGames/" + encodeURIComponent(roomId);
      const gameUrl = base + "/" + gamePath;
      const game = await readDocument(base, gamePath, googleToken);
      const privatePath = "roomMiniGamePrivate/" + encodeURIComponent(roomId);
      const privateUrl = base + "/" + privatePath;
      const now = new Date().toISOString();

      if (pathname === "/v1/room-games/mines/start") {
        if (game?.fields?.game?.stringValue === "mines" && game.fields.status?.stringValue === "active") {
          return json({ error: "room_mines_round_active" }, 409, headers);
        }
        const profileUrl = base + "/users/" + encodeURIComponent(uid);
        const profile = await readDocument(base, "users/" + encodeURIComponent(uid), googleToken);
        if (!profile) return json({ error: "profile_not_found" }, 404, headers);
        const balance = integerField(profile.fields, "goldBalance");
        if (!Number.isSafeInteger(balance) || balance < 1) return json({ error: "insufficient_gold", required: 1 }, 409, headers);
        const previousRound = game ? integerField(game.fields, "round") : 0;
        if (!Number.isSafeInteger(previousRound) || previousRound < 0) return json({ error: "invalid_room_game_state" }, 409, headers);
        const round = previousRound + 1;
        const mines = selectMinePositions();
        const publicFields = {
          roomId: { stringValue: roomId }, game: { stringValue: "mines" },
          round: { integerValue: String(round) }, status: { stringValue: "active" },
          ownerUid: { stringValue: uid }, revealed: { arrayValue: { values: [] } },
          safeCount: { integerValue: "0" }, mineHit: { booleanValue: false },
          voteCounts: { arrayValue: { values: Array.from({ length: 9 }, () => ({ integerValue: "0" })) } },
          voterUids: { arrayValue: { values: [] } },
          votingEndsAt: { timestampValue: new Date(Date.now() + 5000).toISOString() },
          updatedAt: { timestampValue: now },
        };
        const gameWrite = game
          ? { update: { name: gameUrl, fields: publicFields }, updateMask: { fieldPaths: Object.keys(publicFields) }, currentDocument: { updateTime: game.updateTime } }
          : { update: { name: gameUrl, fields: publicFields }, currentDocument: { exists: false } };
        const privateFields = {
          roomId: { stringValue: roomId }, round: { integerValue: String(round) },
          mines: { arrayValue: { values: mines.map((value) => ({ integerValue: String(value) })) } },
          updatedAt: { timestampValue: now },
        };
        const privateDoc = await readDocument(base, privatePath, googleToken);
        const privateWrite = privateDoc
          ? { update: { name: privateUrl, fields: privateFields }, updateMask: { fieldPaths: Object.keys(privateFields) }, currentDocument: { updateTime: privateDoc.updateTime } }
          : { update: { name: privateUrl, fields: privateFields }, currentDocument: { exists: false } };
        const transactionId = crypto.randomUUID().replaceAll("-", "");
        const ok = await commitWrites(base, googleToken, [
          { update: { name: profileUrl, fields: { goldBalance: { integerValue: String(balance - 1) }, updatedAt: { timestampValue: now } } },
            updateMask: { fieldPaths: ["goldBalance", "updatedAt"] }, currentDocument: { updateTime: profile.updateTime } },
          gameWrite, privateWrite,
          { update: { name: base + "/miniGameTransactions/" + transactionId, fields: {
            uid: { stringValue: uid }, roomId: { stringValue: roomId }, game: { stringValue: "shared_mines" },
            entryGold: { integerValue: "1" }, rewardGold: { integerValue: "0" },
            round: { integerValue: String(round) }, status: { stringValue: "started" },
            createdAt: { timestampValue: now },
          } }, currentDocument: { exists: false } },
        ]);
        if (!ok) return json({ error: "room_game_changed_retry" }, 409, headers);
        return json({ roomId, game: "mines", round, safeCount: 0, balanceAfter: balance - 1 }, 200, headers);
      }

      if (!game || game.fields?.game?.stringValue !== "mines" ||
          game.fields?.status?.stringValue !== "active") return json({ error: "room_mines_not_active" }, 409, headers);
      if (pathname === "/v1/room-games/mines/vote") {
        const endsAt = Date.parse(game.fields?.votingEndsAt?.timestampValue || "");
        if (!Number.isFinite(endsAt) || Date.now() >= endsAt) return json({ error: "voting_closed" }, 409, headers);
        const voters = stringArrayField(game.fields, "voterUids");
        if (voters.includes(uid)) return json({ error: "already_voted" }, 409, headers);
        const counts = integerArrayField(game.fields, "voteCounts");
        if (counts.length !== 9) return json({ error: "invalid_vote_state" }, 409, headers);
        counts[body.index] += 1;
        voters.push(uid);
        const ok = await commitWrites(base, googleToken, [{
          update: { name: gameUrl, fields: {
            voteCounts: { arrayValue: { values: counts.map((value) => ({ integerValue: String(value) })) } },
            voterUids: { arrayValue: { values: voters.map((value) => ({ stringValue: value })) } },
            updatedAt: { timestampValue: now },
          } },
          updateMask: { fieldPaths: ["voteCounts", "voterUids", "updatedAt"] },
          currentDocument: { updateTime: game.updateTime },
        }]);
        if (!ok) return json({ error: "vote_changed_retry" }, 409, headers);
        return json({ roomId, accepted: true, voteCounts: counts }, 200, headers);
      }

      if (pathname === "/v1/room-games/mines/resolve") {
        const endsAt = Date.parse(game.fields?.votingEndsAt?.timestampValue || "");
        if (!Number.isFinite(endsAt) || Date.now() < endsAt) return json({ error: "voting_still_open" }, 409, headers);
        const counts = integerArrayField(game.fields, "voteCounts");
        if (counts.length !== 9) return json({ error: "invalid_vote_state" }, 409, headers);
        const randomWord = crypto.getRandomValues(new Uint32Array(1))[0];
        const index = chooseMineVoteWinner(counts, randomWord);
        const privateDoc = await readDocument(base, privatePath, googleToken);
        if (!privateDoc || integerField(privateDoc.fields, "round") !== integerField(game.fields, "round")) {
          return json({ error: "room_mines_private_state_missing" }, 409, headers);
        }
        const revealed = integerArrayField(game.fields, "revealed");
        if (revealed.includes(index)) return json({ error: "cell_already_opened" }, 409, headers);
        const mines = integerArrayField(privateDoc.fields, "mines");
        const mine = mines.includes(index);
        const next = [...revealed, index];
        const safeCount = mine ? revealed.length : next.length;
        const fields = {
          revealed: { arrayValue: { values: next.map((value) => ({ integerValue: String(value) })) } },
          safeCount: { integerValue: String(safeCount) }, mineHit: { booleanValue: mine },
          lastIndex: { integerValue: String(index) }, lastVoteCounts: { arrayValue: { values: counts.map((value) => ({ integerValue: String(value) })) } },
          updatedAt: { timestampValue: now },
        };
        const mask = Object.keys(fields);
        if (mine) { fields.status = { stringValue: "lost" }; fields.endedAt = { timestampValue: now }; mask.push("status", "endedAt"); }
        else if (safeCount === 7) { fields.status = { stringValue: "won" }; fields.endedAt = { timestampValue: now }; mask.push("status", "endedAt"); }
        else {
          fields.voteCounts = { arrayValue: { values: Array.from({ length: 9 }, () => ({ integerValue: "0" })) } };
          fields.voterUids = { arrayValue: { values: [] } };
          fields.votingEndsAt = { timestampValue: new Date(Date.now() + 5000).toISOString() };
          mask.push("voteCounts", "voterUids", "votingEndsAt");
        }
        const ok = await commitWrites(base, googleToken, [{
          update: { name: gameUrl, fields }, updateMask: { fieldPaths: mask },
          currentDocument: { updateTime: game.updateTime },
        }]);
        if (!ok) return json({ error: "room_mines_changed_retry" }, 409, headers);
        return json({ roomId, index, mine, safeCount, lost: mine, noVotes: counts.every((value) => value === 0), voteCounts: counts }, 200, headers);
      }

      if (pathname === "/v1/room-games/mines/reveal") {
        return json({ error: "room_mines_use_vote" }, 409, headers);
        if (game.fields?.ownerUid?.stringValue !== uid) {
          return json({ error: "only_round_owner_can_reveal" }, 403, headers);
        }
        const privateDoc = await readDocument(base, privatePath, googleToken);
        if (!privateDoc || integerField(privateDoc.fields, "round") !== integerField(game.fields, "round")) {
          return json({ error: "room_mines_private_state_missing" }, 409, headers);
        }
        const revealed = integerArrayField(game.fields, "revealed");
        if (revealed.includes(body.index)) return json({ error: "cell_already_opened" }, 409, headers);
        const mines = integerArrayField(privateDoc.fields, "mines");
        const mine = mines.includes(body.index);
        const next = [...revealed, body.index];
        const safeCount = mine ? revealed.length : next.length;
        const fields = {
          revealed: { arrayValue: { values: next.map((value) => ({ integerValue: String(value) })) } },
          safeCount: { integerValue: String(safeCount) }, mineHit: { booleanValue: mine },
          lastIndex: { integerValue: String(body.index) },
          updatedAt: { timestampValue: now },
        };
        const mask = Object.keys(fields);
        if (mine) { fields.status = { stringValue: "lost" }; fields.endedAt = { timestampValue: now }; mask.push("status", "endedAt"); }
        const ok = await commitWrites(base, googleToken, [
          { update: { name: gameUrl, fields }, updateMask: { fieldPaths: mask }, currentDocument: { updateTime: game.updateTime } },
        ]);
        if (!ok) return json({ error: "room_mines_changed_retry" }, 409, headers);
        return json({ roomId, mine, safeCount, lost: mine }, 200, headers);
      }

      if (pathname === "/v1/room-games/mines/cashout") {
        if (game.fields?.ownerUid?.stringValue !== uid) return json({ error: "only_round_owner_can_cashout" }, 403, headers);
        const safeCount = integerField(game.fields, "safeCount");
        if (game.fields?.mineHit?.booleanValue === true || safeCount < 1 || safeCount > 7) {
          return json({ error: "open_safe_cell_first" }, 409, headers);
        }
        const profileUrl = base + "/users/" + encodeURIComponent(uid);
        const profile = await readDocument(base, "users/" + encodeURIComponent(uid), googleToken);
        if (!profile) return json({ error: "profile_not_found" }, 404, headers);
        const balance = integerField(profile.fields, "goldBalance");
        const rewardGold = minesCashoutReward(safeCount);
        const balanceAfter = balance + rewardGold;
        const ok = await commitWrites(base, googleToken, [
          { update: { name: profileUrl, fields: { goldBalance: { integerValue: String(balanceAfter) }, updatedAt: { timestampValue: now } } },
            updateMask: { fieldPaths: ["goldBalance", "updatedAt"] }, currentDocument: { updateTime: profile.updateTime } },
          { update: { name: gameUrl, fields: { status: { stringValue: "cashed_out" }, rewardGold: { integerValue: String(rewardGold) }, endedAt: { timestampValue: now }, updatedAt: { timestampValue: now } } },
            updateMask: { fieldPaths: ["status", "rewardGold", "endedAt", "updatedAt"] }, currentDocument: { updateTime: game.updateTime } },
          { update: { name: base + "/miniGameTransactions/" + crypto.randomUUID().replaceAll("-", ""), fields: {
            uid: { stringValue: uid }, roomId: { stringValue: roomId }, game: { stringValue: "shared_mines" },
            entryGold: { integerValue: "0" }, rewardGold: { integerValue: String(rewardGold) },
            safeCount: { integerValue: String(safeCount) }, status: { stringValue: "cashed_out" },
            createdAt: { timestampValue: now },
          } }, currentDocument: { exists: false } },
        ]);
        if (!ok) return json({ error: "room_mines_changed_retry" }, 409, headers);
        return json({ roomId, rewardGold, balanceAfter, safeCount }, 200, headers);
      }
    }

    const profileUrl = base + "/users/" + encodeURIComponent(uid);
    const profile = await readDocument(base, "users/" + encodeURIComponent(uid), googleToken);
    if (!profile) return json({ error: "profile_not_found" }, 404, headers);
    const balance = integerField(profile.fields, "goldBalance");
    if (!Number.isSafeInteger(balance) || balance < 0) return json({ error: "invalid_gold_balance" }, 409, headers);
    const now = new Date().toISOString();

    if (pathname === "/v1/games/wheel/play") {
      if (balance < 1) return json({ error: "insufficient_gold", required: 1 }, 409, headers);
      let randomWord;
      do { randomWord = crypto.getRandomValues(new Uint32Array(1))[0]; } while (randomWord >= 4294967200);
      const roll = randomWord % 100;
      const rewardGold = wheelRewardForRoll(roll);
      const balanceAfter = balance - 1 + rewardGold;
      const transactionId = crypto.randomUUID().replaceAll("-", "");
      const ok = await commitWrites(base, googleToken, [
        { update: { name: profileUrl, fields: {
          goldBalance: { integerValue: String(balanceAfter) }, updatedAt: { timestampValue: now },
        } }, updateMask: { fieldPaths: ["goldBalance", "updatedAt"] }, currentDocument: { updateTime: profile.updateTime } },
        { update: { name: base + "/miniGameTransactions/" + transactionId, fields: {
          uid: { stringValue: uid }, game: { stringValue: "wheel" },
          entryGold: { integerValue: "1" }, rewardGold: { integerValue: String(rewardGold) },
          createdAt: { timestampValue: now },
        } }, currentDocument: { exists: false } },
      ]);
      if (!ok) return json({ error: "balance_changed_retry" }, 409, headers);
      return json({ rewardGold, balanceAfter }, 200, headers);
    }

    if (pathname === "/v1/games/mines/start") {
      if (balance < 1) return json({ error: "insufficient_gold", required: 1 }, 409, headers);
      const sessionId = crypto.randomUUID().replaceAll("-", "");
      const transactionId = crypto.randomUUID().replaceAll("-", "");
      const mines = selectMinePositions();
      const balanceAfter = balance - 1;
      const ok = await commitWrites(base, googleToken, [
        { update: { name: profileUrl, fields: {
          goldBalance: { integerValue: String(balanceAfter) }, updatedAt: { timestampValue: now },
        } }, updateMask: { fieldPaths: ["goldBalance", "updatedAt"] }, currentDocument: { updateTime: profile.updateTime } },
        { update: { name: base + "/miniGameSessions/" + sessionId, fields: {
          uid: { stringValue: uid }, game: { stringValue: "mines" },
          mines: { arrayValue: { values: mines.map((value) => ({ integerValue: String(value) })) } },
          revealed: { arrayValue: { values: [] } }, status: { stringValue: "active" },
          entryGold: { integerValue: "1" }, createdAt: { timestampValue: now },
        } }, currentDocument: { exists: false } },
        { update: { name: base + "/miniGameTransactions/" + transactionId, fields: {
          uid: { stringValue: uid }, game: { stringValue: "mines" },
          sessionId: { stringValue: sessionId }, entryGold: { integerValue: "1" },
          rewardGold: { integerValue: "0" }, status: { stringValue: "started" },
          createdAt: { timestampValue: now },
        } }, currentDocument: { exists: false } },
      ]);
      if (!ok) return json({ error: "balance_changed_retry" }, 409, headers);
      return json({ sessionId, cellCount: 9, mineCount: 2, balanceAfter }, 200, headers);
    }

    const sessionId = body.sessionId;
    const gameUrl = base + "/miniGameSessions/" + encodeURIComponent(sessionId);
    const game = await readDocument(base, "miniGameSessions/" + encodeURIComponent(sessionId), googleToken);
    if (!game || game.fields?.uid?.stringValue !== uid || game.fields?.game?.stringValue !== "mines" ||
        game.fields?.status?.stringValue !== "active") {
      return json({ error: "game_not_active" }, 409, headers);
    }
    const revealed = integerArrayField(game.fields, "revealed");
    const mines = integerArrayField(game.fields, "mines");

    if (pathname === "/v1/games/mines/reveal") {
      const index = body.index;
      if (revealed.includes(index)) return json({ error: "cell_already_opened" }, 409, headers);
      const next = [...revealed, index];
      const isMine = mines.includes(index);
      const fields = {
        revealed: { arrayValue: { values: next.map((value) => ({ integerValue: String(value) })) } },
        updatedAt: { timestampValue: now },
      };
      const mask = ["revealed", "updatedAt"];
      if (isMine) {
        fields.status = { stringValue: "lost" };
        fields.endedAt = { timestampValue: now };
        mask.push("status", "endedAt");
      }
      const ok = await commitWrites(base, googleToken, [
        { update: { name: gameUrl, fields }, updateMask: { fieldPaths: mask }, currentDocument: { updateTime: game.updateTime } },
      ]);
      if (!ok) return json({ error: "game_changed_retry" }, 409, headers);
      return json({ mine: isMine, safeCount: isMine ? revealed.length : next.length, lost: isMine }, 200, headers);
    }

    if (pathname === "/v1/games/mines/cashout") {
      const safeCount = revealed.length;
      if (safeCount < 1 || safeCount > 7) return json({ error: "open_safe_cell_first" }, 409, headers);
      const rewardGold = minesCashoutReward(safeCount);
      const balanceAfter = balance + rewardGold;
      if (!Number.isSafeInteger(balanceAfter)) return json({ error: "balance_overflow" }, 409, headers);
      const transactionId = crypto.randomUUID().replaceAll("-", "");
      const ok = await commitWrites(base, googleToken, [
        { update: { name: profileUrl, fields: {
          goldBalance: { integerValue: String(balanceAfter) }, updatedAt: { timestampValue: now },
        } }, updateMask: { fieldPaths: ["goldBalance", "updatedAt"] }, currentDocument: { updateTime: profile.updateTime } },
        { update: { name: gameUrl, fields: {
          status: { stringValue: "cashed_out" }, rewardGold: { integerValue: String(rewardGold) },
          endedAt: { timestampValue: now },
        } }, updateMask: { fieldPaths: ["status", "rewardGold", "endedAt"] }, currentDocument: { updateTime: game.updateTime } },
        { update: { name: base + "/miniGameTransactions/" + transactionId, fields: {
          uid: { stringValue: uid }, game: { stringValue: "mines" },
          sessionId: { stringValue: sessionId }, entryGold: { integerValue: "0" },
          rewardGold: { integerValue: String(rewardGold) }, safeCount: { integerValue: String(safeCount) },
          status: { stringValue: "cashed_out" }, createdAt: { timestampValue: now },
        } }, currentDocument: { exists: false } },
      ]);
      if (!ok) return json({ error: "game_or_balance_changed_retry" }, 409, headers);
      return json({ rewardGold, balanceAfter, safeCount }, 200, headers);
    }
    return null;
  } catch (_) {
    return json({ error: "game_service_unavailable" }, 503, headers);
  }
}
