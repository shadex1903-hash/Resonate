import { getGoogleToken } from "./games.js";

const PROJECT_ID = "alpha-86532";
const json = (data, status = 200, headers = {}) => new Response(JSON.stringify(data), {
  status, headers: { "content-type": "application/json; charset=utf-8", ...headers },
});

async function authenticate(request, headers, verifyFirebaseIdToken) {
  const match = (request.headers.get("authorization") || "").match(/^Bearer (.+)$/i);
  if (!match) return { response: json({ error: "unauthenticated" }, 401, headers) };
  try { return { user: await verifyFirebaseIdToken(match[1]) }; }
  catch (_) { return { response: json({ error: "unauthenticated" }, 401, headers) }; }
}

async function readDoc(base, path, token) {
  const response = await fetch(base + "/" + path, { headers: { authorization: "Bearer " + token } });
  if (response.status === 404) return null;
  if (!response.ok) throw new Error("firestore_read_failed");
  return response.json();
}

export async function handleFeedRequest(request, env, headers, pathname, verifyFirebaseIdToken) {
  if (pathname !== "/v1/feed/engagement" || request.method !== "POST") return null;
  let body;
  try { body = await request.json(); } catch (_) { return json({ error: "invalid_json" }, 400, headers); }

  const uid = "";
  const postId = typeof body?.postId === "string" ? body.postId.trim() : "";
  const eventId = typeof body?.eventId === "string" ? body.eventId.trim() : "";
  const type = body?.type;
  const seconds = body?.watchSeconds ?? 0;
  if (!/^[A-Za-z0-9_-]{1,150}$/.test(postId) ||
      !/^[A-Za-z0-9_-]{8,100}$/.test(eventId) ||
      !["watch", "like", "follow", "hide"].includes(type)) {
    return json({ error: "invalid_engagement" }, 400, headers);
  }
  if (type === "watch" && (!Number.isSafeInteger(seconds) || seconds < 1 || seconds > 30)) {
    return json({ error: "invalid_watch_seconds" }, 400, headers);
  }
  if (type !== "watch" && seconds !== 0) return json({ error: "unexpected_watch_seconds" }, 400, headers);

  const auth = await authenticate(request, headers, verifyFirebaseIdToken);
  if (auth.response) return auth.response;
  const uid = auth.user.uid;

  try {
    const googleToken = await getGoogleToken(env);
    const base = "https://firestore.googleapis.com/v1/projects/" + PROJECT_ID + "/databases/(default)/documents";
    const postPath = "videoPosts/" + encodeURIComponent(postId);
    const signalPath = "users/" + encodeURIComponent(uid) + "/feedSignals/" + encodeURIComponent(postId);
    const eventPath = "feedEvents/" + encodeURIComponent(uid + "_" + eventId);
    const [post, signal, event] = await Promise.all([
      readDoc(base, postPath, googleToken),
      readDoc(base, signalPath, googleToken),
      readDoc(base, eventPath, googleToken),
    ]);
    if (!post || post.fields?.status?.stringValue !== "published") return json({ error: "post_not_available" }, 404, headers);
    if (event) return json({ accepted: true, duplicate: true }, 200, headers);

    const fields = signal?.fields || {};
    const oldWatch = Number(fields.watchSeconds?.integerValue || 0);
    if (!Number.isSafeInteger(oldWatch) || oldWatch < 0) return json({ error: "invalid_signal_state" }, 409, headers);
    const nextWatch = type === "watch" ? Math.min(600, oldWatch + seconds) : oldWatch;
    const nextFields = {
      uid: { stringValue: uid },
      postId: { stringValue: postId },
      creatorUid: { stringValue: post.fields?.uid?.stringValue || "" },
      watchSeconds: { integerValue: String(nextWatch) },
      liked: { booleanValue: type === "like" ? true : fields.liked?.booleanValue === true },
      followedCreator: { booleanValue: type === "follow" ? true : fields.followedCreator?.booleanValue === true },
      hidden: { booleanValue: type === "hide" ? true : fields.hidden?.booleanValue === true },
      updatedAt: { timestampValue: new Date().toISOString() },
    };
    const signalUrl = base + "/" + signalPath;
    const eventUrl = base + "/" + eventPath;
    const writes = [{
      update: { name: signalUrl, fields: nextFields },
      ...(signal ? { currentDocument: { updateTime: signal.updateTime } } : { currentDocument: { exists: false } }),
    }, {
      update: { name: eventUrl, fields: {
        uid: { stringValue: uid }, postId: { stringValue: postId },
        type: { stringValue: type }, createdAt: { timestampValue: new Date().toISOString() },
      } },
      currentDocument: { exists: false },
    }];
    const commit = await fetch(base + ":commit", {
      method: "POST",
      headers: { authorization: "Bearer " + googleToken, "content-type": "application/json" },
      body: JSON.stringify({ writes }),
    });
    if (commit.status === 409 || commit.status === 400) return json({ error: "engagement_conflict_retry" }, 409, headers);
    if (!commit.ok) throw new Error("firestore_commit_failed");
    return json({ accepted: true, duplicate: false, watchSeconds: nextWatch }, 200, headers);
  } catch (_) {
    return json({ error: "feed_engagement_unavailable" }, 503, headers);
  }
}
