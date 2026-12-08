import test from "node:test";
import assert from "node:assert/strict";
import worker from "../src/index.js";

test("health endpoint reports migration foundation without requiring secrets", async () => {
  const response = await worker.fetch(new Request("https://alpha-api.test/health"), {});
  assert.equal(response.status, 200);
  assert.deepEqual(await response.json(), {
    service: "alpha-api",
    status: "ok",
    migration: "foundation-only",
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
