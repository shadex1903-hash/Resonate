import test from "node:test";
import assert from "node:assert/strict";
import worker, { liveKitAdminGrants, adminGrantRetryDelayMs, canGrantRoomCameraPermission, getAllowedPublishSources, isValidPrivateRoomCapacity, isValidRoomCreationCapacity } from "../src/index.js";
import { wheelRewardForRoll, minesCashoutReward, selectMinePositions, chooseMineVoteWinner, validateSharedWheelBets, calculateSharedWheelPayout } from "../src/games.js";
import { dailyLimitFor, extensionSeconds } from "../src/room_economy.js";

test("LiveKit ListRooms token gets only the roomList grant", () => {
  assert.deepEqual(liveKitAdminGrants("/twirp/livekit.RoomService/ListRooms", { names: ["alpha_public_1"] }), { roomList: true });
});

test("LiveKit room creation and deletion use roomCreate grant", () => {
  assert.deepEqual(liveKitAdminGrants("/twirp/livekit.RoomService/CreateRoom", { name: "alpha_public_1" }), { roomCreate: true });
  assert.deepEqual(liveKitAdminGrants("/twirp/livekit.RoomService/DeleteRoom", { room: "alpha_public_1" }), { roomCreate: true });
});

test("LiveKit room administration is scoped to the requested room", () => {
  assert.deepEqual(liveKitAdminGrants("/twirp/livekit.RoomService/ListParticipants", { room: "alpha_public_1" }), { roomAdmin: true, room: "alpha_public_1" });
  assert.throws(() => liveKitAdminGrants("/twirp/livekit.RoomService/ListParticipants", {}), /livekit_admin_room_required/);
});

test("admin reward retry backoff is bounded and increases between conflicts", () => {
  assert.deepEqual(
    [0, 1, 2, 3, 4, 5, 6, 7].map(adminGrantRetryDelayMs),
    [40, 80, 160, 320, 640, 640, 640, 640],
  );
  assert.equal(adminGrantRetryDelayMs(-1), 40);
  assert.equal(adminGrantRetryDelayMs("2"), 40);
});

test("private room creation accepts every capacity from one through twelve", () => {
  for (let capacity = 1; capacity <= 12; capacity++) {
    assert.equal(isValidRoomCreationCapacity("private", capacity), true);
  }
});

test("standard room creation keeps its supported capacities", () => {
  for (const capacity of [3, 4, 100]) {
    assert.equal(isValidRoomCreationCapacity("standard", capacity), true);
  }
  for (const capacity of [1, 2, 5, 12]) {
    assert.equal(isValidRoomCreationCapacity("standard", capacity), false);
  }
});

test("private room capacity accepts every integer from one through twelve", () => {
  for (let capacity = 1; capacity <= 12; capacity++) {
    assert.equal(isValidPrivateRoomCapacity(capacity), true);
  }
});

test("private room capacity rejects values outside one through twelve", () => {
  for (const capacity of [0, 13, -1, 1.5, "4", null]) {
    assert.equal(isValidPrivateRoomCapacity(capacity), false);
  }
});

test("health endpoint stays live while reporting missing dependencies", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/health"), {});
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {
    service: "alpha-api",
    status: "degraded",
    checks: { firebase: false, livekit: false },
  });
});

test("readiness endpoint fails when Firebase and LiveKit secrets are missing", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/ready"), {});
  assert.equal(response.status, 503);
  assert.deepEqual(await response.json(), {
    service: "alpha-api",
    status: "degraded",
    checks: { firebase: false, livekit: false },
  });
});

test("readiness endpoint succeeds only when required runtime secrets exist", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/ready"), {
    FIREBASE_SERVICE_ACCOUNT_JSON: '{"project_id":"alpha-86532"}',
    LIVEKIT_URL: "wss://livekit.example.com",
    LIVEKIT_API_KEY: "test-key",
    LIVEKIT_API_SECRET: "test-secret",
  });
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {
    service: "alpha-api",
    status: "ready",
    checks: { firebase: true, livekit: true },
  });
});

test("session endpoint rejects missing Firebase bearer token", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/session", {
    method: "POST",
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});

test("unknown routes return 404", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/nope"), {});
  assert.equal(response.status, 404);
});

test("LiveKit token route rejects unauthenticated callers", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/livekit/token", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ roomId: "alpha_public_1" }),
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});

test("LiveKit token route requires a Firebase bearer token before checking secrets", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/livekit/token", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ roomId: "alpha_public_1" }),
  }), { LIVEKIT_URL: "wss://example.livekit.cloud", LIVEKIT_API_KEY: "key", LIVEKIT_API_SECRET: "secret" });
  assert.equal(response.status, 401);
});


test("listeners cannot publish microphone or camera", () => {
  assert.deepEqual(getAllowedPublishSources({ videoChat: { booleanValue: true } }, { isSpeaker: { booleanValue: false }, cameraAllowed: { booleanValue: true } }), []);
});

test("speakers can publish microphone but camera requires room and participant permission", () => {
  const room = { videoChat: { booleanValue: true } };
  assert.deepEqual(getAllowedPublishSources(room, { isSpeaker: { booleanValue: true }, cameraAllowed: { booleanValue: false } }), ["microphone"]);
  assert.deepEqual(getAllowedPublishSources(room, { isSpeaker: { booleanValue: true }, cameraAllowed: { booleanValue: true } }), ["microphone", "camera"]);
  assert.deepEqual(getAllowedPublishSources({ videoChat: { booleanValue: false } }, { isSpeaker: { booleanValue: true }, cameraAllowed: { booleanValue: true } }), ["microphone"]);
});

test("camera access cannot be granted while room video chat is disabled", () => {
  assert.equal(canGrantRoomCameraPermission({ videoChat: { booleanValue: false } }, true), false);
  assert.equal(canGrantRoomCameraPermission({}, true), false);
  assert.equal(canGrantRoomCameraPermission({ videoChat: { booleanValue: true } }, true), true);
  assert.equal(canGrantRoomCameraPermission({ videoChat: { booleanValue: false } }, false), true);
});


test("room join endpoint rejects unauthenticated callers", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/rooms/join", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ roomId: "alpha_public_1" }),
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});


test("fixed ALPHA room provisioning requires an authenticated user", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/rooms/ensure-alpha", { method: "POST" }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});


test("room creation endpoint requires Firebase authentication", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/rooms/create", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ name: "Test", roomType: "private", capacity: 4 }),
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});


test("private room capacity endpoint requires Firebase authentication", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/rooms/capacity", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ roomId: "private_room_1", capacity: 8 }),
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});


test("camera permission endpoint requires Firebase authentication", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/rooms/camera-permission", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ roomId: "private_room_1", targetUid: "member_1", allowed: false }),
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});


for (const [path, body] of [
  ["/v1/rooms/lock", { roomId: "private_room_1", locked: true }],
  ["/v1/rooms/moderate", { roomId: "private_room_1", targetUid: "member_1", action: "kick" }],
  ["/v1/rooms/mute", { roomId: "private_room_1", targetUid: "member_1", muted: true }],
]) {
  test(path + " requires Firebase authentication", async () => {
    const response = await worker.fetch(new Request("https://alpha-api.test" + path, {
      method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body),
    }), {});
    assert.equal(response.status, 401);
    assert.deepEqual(await response.json(), { error: "unauthenticated" });
  });
}


for (const [path, body] of [
  ["/v1/rooms/settings", { roomId: "private_room_1", name: "Alpha", description: "", roomColor: "6B35F5", videoChat: false }],
  ["/v1/rooms/boost", { roomId: "private_room_1" }],
]) {
  test(path + " requires Firebase authentication", async () => {
    const response = await worker.fetch(new Request("https://alpha-api.test" + path, {
      method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body),
    }), {});
    assert.equal(response.status, 401);
    assert.deepEqual(await response.json(), { error: "unauthenticated" });
  });
}


test("room leave endpoint requires Firebase authentication", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/rooms/leave", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ roomId: "alpha_public_1" }),
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});


test("room leave endpoint requires Firebase authentication", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/rooms/leave", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ roomId: "alpha_public_1" }),
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});


for (const [path, body] of [
  ["/v1/room-games/wheel/spin", { roomId: "alpha_public_1" }],
  ["/v1/room-games/mines/start", { roomId: "alpha_public_1" }],
  ["/v1/room-games/mines/reveal", { roomId: "alpha_public_1", index: 0 }],
  ["/v1/room-games/mines/vote", { roomId: "alpha_public_1", index: 0 }],
  ["/v1/room-games/mines/resolve", { roomId: "alpha_public_1" }],
  ["/v1/room-games/mines/cashout", { roomId: "alpha_public_1" }],
  ["/v1/games/wheel/play", {}],
  ["/v1/games/mines/start", {}],
  ["/v1/games/mines/reveal", { sessionId: "game_1", index: 0 }],
  ["/v1/games/mines/cashout", { sessionId: "game_1" }],
]) {
  test(path + " requires Firebase authentication", async () => {
    const response = await worker.fetch(new Request("https://alpha-api.test" + path, {
      method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body),
    }), {});
    assert.equal(response.status, 401);
    assert.deepEqual(await response.json(), { error: "unauthenticated" });
  });
}


test("shared wheel accepts chip-based stakes across up to five of seven colors", () => {
  const result = validateSharedWheelBets({ red: 100, blue: 100, green: 100, yellow: 100, purple: 100 });
  assert.equal(result.valid, true);
  assert.equal(result.total, 500);
  assert.equal(Object.keys(result.bets).length, 5);
});

test("shared wheel rejects more than five colors and stakes above 500 Gold", () => {
  assert.equal(validateSharedWheelBets({
    red: 1, blue: 1, green: 1, yellow: 1, purple: 1, orange: 1,
  }).error, "too_many_colors");
  assert.equal(validateSharedWheelBets({ red: 500, blue: 1 }).error, "stake_limit_exceeded");
});

test("shared wheel rejects unknown colors and invalid stake amounts", () => {
  assert.equal(validateSharedWheelBets({ pink: 5 }).error, "invalid_color");
  assert.equal(validateSharedWheelBets({ red: 2 }).valid, true);
  assert.equal(validateSharedWheelBets({ red: -5 }).error, "invalid_bet_amount");
  assert.equal(validateSharedWheelBets({ red: 1.5 }).error, "invalid_bet_amount");
  assert.equal(validateSharedWheelBets({}).error, "empty_bets");
});

test("shared wheel pays only the stake placed on the winning color", () => {
  assert.deepEqual(calculateSharedWheelPayout(
    { red: 100, blue: 50, green: 25 },
    { red: 3, blue: 7, green: 2, yellow: 5, purple: 4, orange: 8, white: 6 },
    "blue",
  ), { winningColor: "blue", multiplier: 7, winningStake: 50, payout: 350, net: 175 });
});

test("shared wheel payout rejects an invalid winning multiplier", () => {
  assert.throws(() => calculateSharedWheelPayout({ red: 10 }, { red: 0 }, "red"), TypeError);
});

test("shared wheel stakes are limited to five colors and 500 Gold", () => {
  assert.equal(validateSharedWheelBets({ red: 100, blue: 100, green: 100, yellow: 100, purple: 100 }).valid, true);
  assert.equal(validateSharedWheelBets({ red: 100, blue: 100, green: 100, yellow: 100, purple: 100, white: 1 }).error, "too_many_colors");
  assert.equal(validateSharedWheelBets({ red: 500, blue: 1 }).error, "stake_limit_exceeded");
});

for (const path of ["/v1/room-games/wheel/state", "/v1/room-games/wheel/settle"]) {
  test(path + " requires Firebase authentication", async () => {
    const response = await worker.fetch(new Request("https://alpha-api.test" + path, {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ roomId: "alpha_public_1" }),
    }), {});
    assert.equal(response.status, 401);
    assert.deepEqual(await response.json(), { error: "unauthenticated" });
  });
}

test("wheel payout odds retain the existing 1 Gold game table", () => {
  assert.deepEqual([0, 34, 35, 74, 75, 94, 95, 99].map(wheelRewardForRoll), [0, 0, 1, 1, 2, 2, 3, 3]);
});

test("mines cashout rewards match the existing payout table", () => {
  assert.deepEqual([0, 1, 2, 3, 4, 5, 6, 7, 8].map(minesCashoutReward), [0, 1, 1, 2, 3, 5, 8, 12, 0]);
});

test("mine positions are two distinct valid cells and are not client supplied", () => {
  assert.deepEqual(selectMinePositions(new Uint8Array([2, 2, 5, 8, 1, 3, 4, 6, 7])).sort(), [2, 5]);
  assert.throws(() => wheelRewardForRoll(100), RangeError);
});

test("shared mines opens the cell with the most participant votes", () => {
  assert.equal(chooseMineVoteWinner([0, 1, 4, 0, 2, 0, 0, 0, 0], 3), 2);
});

test("shared mines breaks a voting tie randomly among the tied cells only", () => {
  assert.equal(chooseMineVoteWinner([0, 2, 0, 2, 0, 0, 0, 0, 0], 0), 1);
  assert.equal(chooseMineVoteWinner([0, 2, 0, 2, 0, 0, 0, 0, 0], 1), 3);
});

test("shared mines chooses a random cell when nobody voted", () => {
  assert.equal(chooseMineVoteWinner(Array(9).fill(0), 7), 7);
  assert.throws(() => chooseMineVoteWinner([0, 1], 0), TypeError);
});


for (const [path, body] of [
  ["/v1/users/daily-action", { action: "micEntries", roomId: "alpha_public_1" }],
  ["/v1/rooms/extend", { roomId: "alpha_public_1" }],
]) {
  test(path + " requires Firebase authentication", async () => {
    const response = await worker.fetch(new Request("https://alpha-api.test" + path, {
      method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body),
    }), {});
    assert.equal(response.status, 401);
    assert.deepEqual(await response.json(), { error: "unauthenticated" });
  });
}

test("daily limits preserve free and Plus quotas", () => {
  assert.deepEqual(
    ["extensions", "friendAdds", "micEntries"].map((action) => dailyLimitFor(action, false)),
    [15, 5, 15],
  );
  assert.deepEqual(
    ["extensions", "friendAdds", "micEntries"].map((action) => dailyLimitFor(action, true)),
    [30, 10, 30],
  );
});

test("room extension rewards preserve daily and Gold durations", () => {
  assert.deepEqual([
    extensionSeconds("daily", false),
    extensionSeconds("daily", true),
    extensionSeconds("gold", false),
    extensionSeconds("gold", true),
  ], [250, 500, 200, 400]);
});

test("friend request endpoint requires Firebase authentication", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/friends/request", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ receiverUid: "friend_123" }),
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});

for (const path of ["/v1/friends/accept", "/v1/friends/delete"]) {
  test(path + " requires Firebase authentication", async () => {
    const response = await worker.fetch(new Request("https://alpha-api.test" + path, {
      method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ requestId: "alice_bob" }),
    }), {});
    assert.equal(response.status, 401);
    assert.deepEqual(await response.json(), { error: "unauthenticated" });
  });
}


test("feed engagement endpoint requires Firebase authentication", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/feed/engagement", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ postId: "video_1", eventId: "event_12345678", type: "watch", watchSeconds: 5 }),
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});

test("feed engagement validates bounded watch duration before database access", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/feed/engagement", {
    method: "POST", headers: { authorization: "Bearer invalid", "content-type": "application/json" },
    body: JSON.stringify({ postId: "video_1", eventId: "event_12345678", type: "watch", watchSeconds: 31 }),
  }), {});
  assert.equal(response.status, 400);
});

test("feed engagement rejects malformed event payloads", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/feed/engagement", {
    method: "POST", headers: { authorization: "Bearer invalid", "content-type": "application/json" },
    body: JSON.stringify({ postId: "../users", eventId: "x", type: "watch", watchSeconds: 5 }),
  }), {});
  assert.equal(response.status, 400);
});


test("admin grant endpoint requires a verified founder session", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/v1/admin/grant", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ targetUsername: "alpha_user", gold: 100, crystal: 10, plusDays: 30 }),
  }), {});
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: "unauthenticated" });
});
