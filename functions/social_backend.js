const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentCreated, onDocumentUpdated, onDocumentDeleted } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { defineSecret } = require('firebase-functions/params');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { getStorage } = require('firebase-admin/storage');
const { GoogleAuth } = require('google-auth-library');
const crypto = require('node:crypto');

const db = getFirestore();
const playServiceAccount = defineSecret('PLAY_SERVICE_ACCOUNT_JSON');

const livekitUrlSecret = defineSecret('LIVEKIT_URL');
const livekitApiKeySecret = defineSecret('LIVEKIT_API_KEY');
const livekitApiSecretSecret = defineSecret('LIVEKIT_API_SECRET');
const { RoomServiceClient, AccessToken, VideoGrant } = require('livekit-server-sdk');

function livekitClients() {
  const socketUrl = livekitUrlSecret.value();
  const apiUrl = socketUrl.replace(/^wss:/, 'https:').replace(/^ws:/, 'http:');
  const apiKey = livekitApiKeySecret.value();
  const apiSecret = livekitApiSecretSecret.value();
  return {
    socketUrl,
    roomService: new RoomServiceClient(apiUrl, apiKey, apiSecret),
    apiKey,
    apiSecret,
  };
}

async function createParticipantToken({ roomName, uid, canPublish = true }) {
  const { socketUrl, apiKey, apiSecret } = livekitClients();
  const token = new AccessToken(apiKey, apiSecret, { identity: uid, ttl: '2h' });
  token.addGrant(new VideoGrant({
    roomJoin: true, room: roomName, canPublish,
    canSubscribe: true, canPublishData: true,
  }));
  return { livekit_socket_url: socketUrl, access_token: await token.toJwt() };
}
const FREE = { extensions: 15, friendAdds: 5, micEntries: 15 };
const PLUS = { extensions: 30, friendAdds: 10, micEntries: 30 };
// Shared names used by the callable quota paths.
const FREE_DAILY = FREE;
const PLUS_DAILY = PLUS;
// ALPHA room economy: free mic entry grants 300 seconds; Plus grants 500.
const FREE_MIC_SECONDS = 300;
const PLUS_MIC_SECONDS = 500;
// Plus extension grants 500 seconds per action.
const PLUS_EXTENSION_SECONDS = 500;
const MICROPHONE_SOURCE = 'MICROPHONE';
const PLUS_PRODUCTS = new Set(['alpha_plus_monthly', 'alpha_plus_yearly']);
const uidOf = (r) => { if (!r.auth) throw new HttpsError('unauthenticated', 'Sign in required.'); return r.auth.uid; };
const required = (v, n, max = 500) => { if (typeof v !== 'string' || !v.trim() || v.length > max) throw new HttpsError('invalid-argument', 'Invalid ' + n); return v.trim(); };
const user = (uid) => db.collection('users').doc(uid);

const dayKey = () => new Date().toISOString().slice(0, 10);

// Server-enforced social quotas protect the feed from spam and accidental
// retry storms. Each action has an independent fixed window per account.
async function enforceSocialRateLimit(uid, action, limit, windowMs) {
  const ref = user(uid).collection('socialRateLimits').doc(action);
  const now = Date.now();
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.exists ? snap.data() : {};
    const start = Number(data.windowStartedAtMs || 0);
    const count = Number(data.count || 0);
    const activeWindow = Number.isSafeInteger(start) && start > 0 &&
      now - start >= 0 && now - start < windowMs;
    const nextCount = activeWindow ? count + 1 : 1;
    if (activeWindow && (!Number.isSafeInteger(count) || count < 0 || count >= limit)) {
      throw new HttpsError('resource-exhausted', 'Bu işlemi çok sık yapıyorsun. Biraz sonra tekrar dene.');
    }
    const value = { action, windowStartedAtMs: activeWindow ? start : now,
      count: nextCount, updatedAt: FieldValue.serverTimestamp() };
    if (snap.exists) tx.set(ref, value); else tx.create(ref, value);
  });
}

async function notify(uid, data) {
  const profile = await user(uid).get();
  if (!profile.exists || profile.data().notificationsEnabled === false) return;
  await user(uid).collection('notifications').add({ ...data, read: false, createdAt: FieldValue.serverTimestamp() });
  let tokenDocs;
  try {
    tokenDocs = await user(uid).collection('pushTokens').get();
  } catch (_) {
    return; // The in-app notification is already saved.
  }
  if (!tokenDocs.docs.some((d) => typeof d.data().token === 'string' && d.data().token)) return;
  const notification = {
    title: data.title || 'ALPHA',
    body: data.body || '',
  };
  const payload = Object.fromEntries(
    Object.entries(data.data || {}).map(([k, v]) => [k, String(v)]),
  );
  const deletes = [];
  // FCM multicast accepts at most 500 registration tokens per request.
  for (let offset = 0; offset < tokenDocs.docs.length; offset += 500) {
    const batchDocs = tokenDocs.docs.slice(offset, offset + 500)
      .filter((d) => typeof d.data().token === 'string' && d.data().token);
    const batchTokens = batchDocs.map((d) => d.data().token);
    if (!batchTokens.length) continue;
    try {
      const result = await getMessaging().sendEachForMulticast({
        tokens: batchTokens, notification, data: payload,
        android: { priority: 'high', notification: { channelId: 'alpha_notifications' } },
      });
      result.responses.forEach((r, i) => {
        if (!r.success && ['messaging/invalid-registration-token', 'messaging/registration-token-not-registered'].includes(r.error?.code)) {
          deletes.push(batchDocs[i].ref.delete());
        }
      });
    } catch (_) {
      // Push is best effort; the in-app notification is durable.
      return;
    }
  }
  try { await Promise.all(deletes); } catch (_) {
    // Stale-token cleanup is best effort and never blocks user actions.
  }
}
async function notifyFollowers(uid, payload) {
  const docs = await db.collection('followers').where('followingUserId', '==', uid).get();
  const ids = [...new Set(docs.docs.map((d) => d.data().followerUserId).filter((v) => typeof v === 'string' && v !== uid))];
  // Bound fan-out concurrency so a creator with a large audience cannot
  // overwhelm Firestore or FCM when publishing a single item.
  for (let offset = 0; offset < ids.length; offset += 25) {
    await Promise.all(ids.slice(offset, offset + 25).map(async (id) => {
      try { await notify(id, payload); } catch (_) { /* Continue fan-out for other followers. */ }
    }));
  }
}

exports.createFirebaseStory = onCall(async (request) => {
  const uid = uidOf(request), data = request.data || {};
  const title = required(data.title, 'title', 100);
  const category = required(data.category, 'category', 40);
  const cover = required(data.coverImageUrl, 'coverImageUrl', 2048);
  const storyId = required(data.storyId, 'storyId', 150);
  const ownedAssetPrefix = '/o/stories%2F' + uid + '%2F' + storyId + '%2F';
  if (!cover.startsWith('https://') && !cover.includes(ownedAssetPrefix)) throw new HttpsError('permission-denied', 'Story cover must be HTTPS or belong to the current user.');
  const chapters = Array.isArray(data.chapters) ? data.chapters : [];
  if (!chapters.length || chapters.length > 30) throw new HttpsError('invalid-argument', 'Story must contain 1–30 chapters.');
  const profile = await user(uid).get();
  if (!profile.exists) throw new HttpsError('failed-precondition', 'Complete your profile first.');
  const p = profile.data(), ref = db.collection('stories').doc(storyId), batch = db.batch();
  if ((await ref.get()).exists) throw new HttpsError('already-exists', 'Story id already exists.');
  batch.create(ref, {
    title, description: typeof data.description === 'string' ? data.description.slice(0, 2000) : '',
    category, coverImgUrl: cover, creatorId: uid, creatorName: p.displayName || p.name || '',
    creatorImgUrl: p.profileImageUrl || p.photoUrl || '', likes: 0,
    playDuration: chapters.reduce((n, c) => n + Math.max(0, Number(c.playDuration) || 0), 0),
    tintColor: typeof data.tintColor === 'string' ? data.tintColor : 'ffcbc6c6',
    tags: Array.isArray(data.tags) ? data.tags.filter((x) => typeof x === 'string').slice(0, 10) : [],
    createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
  });
  chapters.forEach((c, i) => {
    if (!c || typeof c !== 'object') throw new HttpsError('invalid-argument', 'Invalid chapter.');
    const chapterCover = required(c.coverImageUrl, 'chapter cover', 2048);
    const chapterAudio = required(c.audioFileUrl, 'chapter audio', 2048);
    if ((!chapterCover.startsWith('https://') && !chapterCover.includes(ownedAssetPrefix)) || (!chapterAudio.startsWith('https://') && !chapterAudio.includes(ownedAssetPrefix))) throw new HttpsError('permission-denied', 'Chapter media must be HTTPS or belong to the current user.');
    batch.create(ref.collection('chapters').doc(String(c.id || i)), {
      title: required(c.title, 'chapter title', 100),
      description: typeof c.description === 'string' ? c.description.slice(0, 1000) : '',
      coverImgUrl: chapterCover,
      audioFileUrl: chapterAudio,
      lyrics: typeof c.lyrics === 'string' ? c.lyrics.slice(0, 50000) : '',
      playDuration: Math.max(0, Number(c.playDuration) || 0),
      tintColor: typeof c.tintColor === 'string' ? c.tintColor : 'ffcbc6c6',
      order: i, createdAt: FieldValue.serverTimestamp(),
    });
  });
  await batch.commit();
  await notifyFollowers(uid, { type: 'story', title: 'Yeni hikâye', body: (p.displayName || 'Bir kullanıcı') + ' yeni bir hikâye paylaştı: ' + title, data: { storyId: ref.id, type: 'story' } });
  return { storyId: ref.id };
});

exports.likeFirebaseStory = onCall(async (request) => {
  const uid = uidOf(request), id = required(request.data?.storyId, 'storyId', 150);
  const ref = db.collection('stories').doc(id), like = ref.collection('likes').doc(uid);
  let changed = false;
  await db.runTransaction(async (tx) => {
    const [s, l] = await Promise.all([tx.get(ref), tx.get(like)]);
    if (!s.exists) throw new HttpsError('not-found', 'Story not found.');
    if (l.exists) return;
    tx.create(like, { uid, createdAt: FieldValue.serverTimestamp() });
    tx.update(ref, { likes: FieldValue.increment(1), updatedAt: FieldValue.serverTimestamp() });
    changed = true;
  });
  if (changed) {
    const story = (await ref.get()).data();
    if (story.creatorId !== uid) {
      const p = (await user(uid).get()).data() || {};
      await notify(story.creatorId, { type: 'like', title: 'Hikâyen beğenildi', body: (p.username || p.displayName || 'Bir kullanıcı') + ' hikâyeni beğendi', data: { storyId: id, uid, type: 'like' } });
    }
  }
  return { liked: true };
});

exports.unlikeFirebaseStory = onCall(async (request) => {
  const uid = uidOf(request), id = required(request.data?.storyId, 'storyId', 150);
  const ref = db.collection('stories').doc(id), like = ref.collection('likes').doc(uid);
  await db.runTransaction(async (tx) => {
    const [s, l] = await Promise.all([tx.get(ref), tx.get(like)]);
    if (!s.exists || !l.exists) return;
    tx.delete(like); tx.update(ref, { likes: FieldValue.increment(-1), updatedAt: FieldValue.serverTimestamp() });
  });
  return { liked: false };
});

exports.deleteFirebaseStory = onCall(async (request) => {
  const uid = uidOf(request), id = required(request.data?.storyId, 'storyId', 150);
  const ref = db.collection('stories').doc(id), story = await ref.get();
  if (!story.exists) return { deleted: true };
  if (story.data().creatorId !== uid) throw new HttpsError('permission-denied', 'Only creator can delete this story.');
  const [chapters, likes] = await Promise.all([ref.collection('chapters').get(), ref.collection('likes').get()]);
  const batch = db.batch(); chapters.docs.concat(likes.docs).forEach((d) => batch.delete(d.ref)); batch.delete(ref); await batch.commit();
  try { await getStorage().bucket().deleteFiles({ prefix: 'stories/' + uid + '/' + id + '/' }); } catch (_) {}
  return { deleted: true };
});

exports.createLiveChapterRecord = onCall(async (request) => {
  const uid = uidOf(request), d = request.data || {};
  const roomId = required(d.livekitRoomId, 'livekitRoomId', 150);
  const storyId = required(d.storyId, 'storyId', 150);
  const title = required(d.chapterTitle, 'chapterTitle', 120);
  const liveRoom = await db.collection('rooms').doc(roomId).get();
  if (!liveRoom.exists || liveRoom.data().ownerUid !== uid) throw new HttpsError('permission-denied', 'Create the LiveKit room before publishing the live chapter.');
  const p = (await user(uid).get()).data() || {}, ref = db.collection('liveChapters').doc(roomId);
  await ref.create({ livekitRoomId: roomId, storyId, authorUid: uid, authorName: p.displayName || p.name || '', authorProfileImageUrl: p.profileImageUrl || p.photoUrl || '', chapterTitle: title, chapterDescription: typeof d.chapterDescription === 'string' ? d.chapterDescription.slice(0, 1000) : '', status: 'live', attendeeCount: 1, createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
  await ref.collection('attendees').doc(uid).set({ uid, name: p.displayName || p.name || '', profileImageUrl: p.profileImageUrl || p.photoUrl || '', joinedAt: FieldValue.serverTimestamp() });
  await notifyFollowers(uid, { type: 'liveChapter', title: 'Canlı bölüm başladı', body: (p.displayName || 'Bir kullanıcı') + ' canlı bölüm başlattı: ' + title, data: { livekitRoomId: roomId, storyId, type: 'liveChapter' } });
  return { id: ref.id };
});

exports.joinLiveChapterRecord = onCall(async (request) => {
  const uid = uidOf(request), id = required(request.data?.roomId, 'roomId', 150), ref = db.collection('liveChapters').doc(id), member = ref.collection('attendees').doc(uid);
  const p = (await user(uid).get()).data() || {};
  await db.runTransaction(async (tx) => { const [r, m] = await Promise.all([tx.get(ref), tx.get(member)]); if (!r.exists || r.data().status !== 'live') throw new HttpsError('not-found', 'Live chapter is not active.'); if (!m.exists) { tx.create(member, { uid, name: p.displayName || p.name || '', profileImageUrl: p.profileImageUrl || p.photoUrl || '', joinedAt: FieldValue.serverTimestamp() }); tx.update(ref, { attendeeCount: FieldValue.increment(1), updatedAt: FieldValue.serverTimestamp() }); } });
  return { joined: true };
});
exports.leaveLiveChapterRecord = onCall(async (request) => {
  const uid = uidOf(request), id = required(request.data?.roomId, 'roomId', 150);
  const ref = db.collection('liveChapters').doc(id), member = ref.collection('attendees').doc(uid);
  const roomRef = db.collection('rooms').doc(id), roomMember = roomRef.collection('participants').doc(uid);
  await db.runTransaction(async (tx) => {
    const [live, attendee, room, participant] = await Promise.all([
      tx.get(ref), tx.get(member), tx.get(roomRef), tx.get(roomMember),
    ]);
    if (!live.exists || live.data().authorUid === uid) return;
    if (attendee.exists) {
      tx.delete(member);
      tx.update(ref, { attendeeCount: FieldValue.increment(-1), updatedAt: FieldValue.serverTimestamp() });
    }
    if (room.exists && participant.exists) {
      const count = Number(room.data().participantCount || 1);
      tx.delete(roomMember);
      tx.update(roomRef, { participantCount: Math.max(0, count - 1), updatedAt: FieldValue.serverTimestamp() });
    }
  });
  return { left: true };
});
exports.endLiveChapterRecord = onCall(async (request) => {
  const uid = uidOf(request), id = required(request.data?.roomId, 'roomId', 150), ref = db.collection('liveChapters').doc(id), snap = await ref.get();
  if (!snap.exists) return { ended: true };
  if (snap.data().authorUid !== uid) throw new HttpsError('permission-denied', 'Only host can end this live chapter.');
  await ref.update({ status: 'ended', endedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
  return { ended: true };
});

exports.sendGoldDuringCall = onCall(async (request) => {
  const senderUid = uidOf(request);
  const callId = required(request.data?.callId, 'callId', 200);
  const amount = request.data?.amount;
  if (!Number.isSafeInteger(amount) || amount < 1 || amount > 100000) {
    throw new HttpsError('invalid-argument', 'Gönderilecek Gold miktarı 1 ile 100.000 arasında olmalı.');
  }
  const callRef = db.collection('friendCalls').doc(callId);
  const senderRef = user(senderUid);
  const ledgerRef = db.collection('goldTransfers').doc();
  return db.runTransaction(async (tx) => {
    const [callSnap, senderSnap] = await Promise.all([tx.get(callRef), tx.get(senderRef)]);
    if (!callSnap.exists || callSnap.data().callStatus !== 'connected') {
      throw new HttpsError('failed-precondition', 'Gold yalnızca devam eden bir arkadaş aramasında gönderilebilir.');
    }
    const call = callSnap.data();
    const receiverUid = call.callerUid === senderUid
      ? call.recieverUid
      : call.recieverUid === senderUid ? call.callerUid : null;
    if (!receiverUid || receiverUid === senderUid || !senderSnap.exists) {
      throw new HttpsError('permission-denied', 'Bu aramanın katılımcısı değilsin.');
    }
    const receiverRef = user(receiverUid);
    const receiverSnap = await tx.get(receiverRef);
    if (!receiverSnap.exists) throw new HttpsError('not-found', 'Alıcı hesabı bulunamadı.');
    const senderBalance = Number(senderSnap.data().goldBalance || 0);
    const receiverBalance = Number(receiverSnap.data().goldBalance || 0);
    if (!Number.isSafeInteger(senderBalance) || senderBalance < amount) {
      throw new HttpsError('failed-precondition', 'Yeterli Gold bakiyen yok.');
    }
    if (!Number.isSafeInteger(receiverBalance) || receiverBalance + amount > Number.MAX_SAFE_INTEGER) {
      throw new HttpsError('failed-precondition', 'Alıcının Gold bakiyesi güncellenemiyor.');
    }
    tx.update(senderRef, { goldBalance: senderBalance - amount, updatedAt: FieldValue.serverTimestamp() });
    tx.update(receiverRef, { goldBalance: receiverBalance + amount, updatedAt: FieldValue.serverTimestamp() });
    tx.create(ledgerRef, {
      senderUid, receiverUid, callId, amountGold: amount,
      createdAt: FieldValue.serverTimestamp(),
    });
    return { sent: true, amountGold: amount, balanceAfter: senderBalance - amount };
  });
});

exports.sendGift = onCall(async (request) => {
  const sender = uidOf(request), receiver = required(request.data?.receiverUid, 'receiverUid', 150), giftId = required(request.data?.giftId, 'giftId', 80);
  if (sender === receiver) throw new HttpsError('invalid-argument', 'You cannot send a gift to yourself.');
  const giftRef = db.collection('giftCatalogue').doc(giftId);
  const senderRef = user(sender), receiverRef = user(receiver);
  const ledger = db.collection('giftTransactions').doc();
  const roomId = typeof request.data?.roomId === 'string' ? required(request.data.roomId, 'roomId', 150) : null;
  const roomRef = roomId ? db.collection('rooms').doc(roomId) : null;
  const senderMemberRef = roomRef ? roomRef.collection('participants').doc(sender) : null;
  const receiverMemberRef = roomRef ? roomRef.collection('participants').doc(receiver) : null;
  const friendshipRef = roomRef ? null : db.collection('friendRequests')
    .doc([sender, receiver].sort().join('_'));
  let giftData;
  await db.runTransaction(async (tx) => {
    const reads = [tx.get(giftRef), tx.get(senderRef), tx.get(receiverRef)];
    if (roomRef) reads.push(tx.get(roomRef), tx.get(senderMemberRef), tx.get(receiverMemberRef));
    else reads.push(tx.get(friendshipRef));
    const snapshots = await Promise.all(reads);
    const [g, s, r] = snapshots;
    if (!g.exists || g.data().active !== true || !s.exists || !r.exists) {
      throw new HttpsError('not-found', 'Gift or user unavailable.');
    }
    let room, senderMember, receiverMember;
    if (roomRef) {
      [room, senderMember, receiverMember] = snapshots.slice(3);
      if (!room.exists || room.data().status !== 'live' || !senderMember.exists || !receiverMember.exists) {
        throw new HttpsError('permission-denied', 'Both users must be active members of a live gift room.');
      }
    } else {
      const friendship = snapshots[3];
      const users = friendship.exists ? friendship.data().users : [];
      if (!friendship.exists || friendship.data().status !== 'accepted' ||
          !Array.isArray(users) || !users.includes(sender) || !users.includes(receiver)) {
        throw new HttpsError('permission-denied', 'Direct gifts are available only between accepted friends.');
      }
    }
    const price = Number(g.data().priceGold), balance = Number(s.data().goldBalance || 0);
    if (!Number.isSafeInteger(price) || price <= 0 || balance < price) {
      throw new HttpsError('failed-precondition', 'Insufficient Gold or invalid gift.');
    }
    giftData = g.data();
    tx.update(senderRef, { goldBalance: balance - price, updatedAt: FieldValue.serverTimestamp() });
    tx.update(receiverRef, { goldReceived: FieldValue.increment(price), updatedAt: FieldValue.serverTimestamp() });
    tx.create(ledger, {
      senderUid: sender, receiverUid: receiver, giftId, roomId, priceGold: price,
      giftName: giftData.name || giftId, giftEmoji: giftData.emoji || '🎁',
      createdAt: FieldValue.serverTimestamp(),
    });
    if (roomRef) {
      tx.update(receiverMemberRef, {
        activeGift: {
          giftId, name: giftData.name || giftId, emoji: giftData.emoji || '🎁',
          senderUid: sender, senderName: s.data().displayName || s.data().username || 'ALPHA',
          createdAt: FieldValue.serverTimestamp(),
        },
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
  });
  await notify(receiver, {
    type: 'gift', title: 'Hediye aldın',
    body: (giftData.name || 'Bir hediye') + ' sana gönderildi',
    data: { giftTransactionId: ledger.id, senderUid: sender, type: 'gift' },
  });
  return { transactionId: ledger.id };
});

exports.moderateRoomParticipant = onCall({
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async (request) => {
  const actorUid = uidOf(request);
  const roomId = required(request.data?.roomId, 'roomId', 150);
  const targetUid = required(request.data?.targetUid, 'targetUid', 150);
  const action = required(request.data?.action, 'action', 20);
  if (!['listener', 'speaker', 'moderator', 'kick'].includes(action) || actorUid === targetUid) {
    throw new HttpsError('invalid-argument', 'Invalid moderation action.');
  }
  const roomRef = db.collection('rooms').doc(roomId);
  const actorRef = roomRef.collection('participants').doc(actorUid);
  const targetRef = roomRef.collection('participants').doc(targetUid);
  const result = await db.runTransaction(async (tx) => {
    const [room, actor, target] = await Promise.all([tx.get(roomRef), tx.get(actorRef), tx.get(targetRef)]);
    if (!room.exists || room.data().status !== 'live' || !actor.exists || !target.exists) {
      throw new HttpsError('not-found', 'Room or participant not found.');
    }
    const isOwner = room.data().ownerUid === actorUid;
    const isModerator = actor.data().isModerator === true || actor.data().isAdmin === true;
    if (!isOwner && !isModerator) throw new HttpsError('permission-denied', 'Moderator permission required.');
    if (target.data().isAdmin === true || (target.data().isModerator === true && !isOwner)) {
      throw new HttpsError('permission-denied', 'You cannot moderate this participant.');
    }
    if (!isOwner && action === 'moderator') {
      throw new HttpsError('permission-denied', 'Only the host can appoint moderators.');
    }
    if (action === 'kick') {
      const count = Number(room.data().participantCount || 1);
      // This only removes the participant's seat in this room. The global
      // user profile, friends, wallet and other room memberships are untouched.
      // A room-scoped marker prevents immediate re-entry into this same room.
      tx.create(roomRef.collection('kickedUsers').doc(targetUid), {
        uid: targetUid,
        kickedBy: actorUid,
        createdAt: FieldValue.serverTimestamp(),
      });
      tx.delete(targetRef);
      tx.update(roomRef, { participantCount: Math.max(1, count - 1), updatedAt: FieldValue.serverTimestamp() });
      return { kicked: true };
    }
    const targetProfile = await tx.get(user(targetUid));
    const plus = targetProfile.exists && targetProfile.data().plusActive === true &&
      targetProfile.data().plusExpiresAt?.toMillis?.() > Date.now();
    const seconds = plus ? PLUS_MIC_SECONDS : FREE_MIC_SECONDS;
    const isSpeaker = action !== 'listener';
    const speakerExpiresAt = isSpeaker && target.data().isAdmin !== true
      ? Timestamp.fromMillis(Date.now() + seconds * 1000)
      : FieldValue.delete();
    tx.update(targetRef, {
      isModerator: action === 'moderator',
      isSpeaker,
      isMicOn: false,
      isRoomMuted: false,
      hasRequestedToBeSpeaker: false,
      speakerExpiresAt,
      timeRemainingSeconds: isSpeaker ? seconds : 0,
      activeGift: isSpeaker ? (target.data().activeGift || null) : FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { kicked: false, role: action, speakerExpiresInSeconds: isSpeaker ? seconds : 0 };
  });
  if (result.kicked) {
    try {
      const { roomService } = livekitClients();
      await roomService.removeParticipant(roomId, targetUid);
    } catch (_) {
      // The Firestore membership removal remains authoritative; LiveKit may
      // already have disconnected the participant.
    }
  }
  return result;
});

exports.setRoomLock = onCall(async (request) => {
  const uid = uidOf(request), roomId = required(request.data?.roomId, 'roomId', 150);
  const locked = request.data?.locked;
  if (typeof locked !== 'boolean') throw new HttpsError('invalid-argument', 'locked must be boolean.');
  const roomRef = db.collection('rooms').doc(roomId);
  await db.runTransaction(async (tx) => {
    const room = await tx.get(roomRef);
    if (!room.exists || room.data().ownerUid !== uid || room.data().status !== 'live') {
      throw new HttpsError('permission-denied', 'Only the host can change the room lock.');
    }
    tx.update(roomRef, { isLocked: locked, updatedAt: FieldValue.serverTimestamp() });
  });
  return { locked };
});

exports.expireRoomTimers = onSchedule({
  schedule: 'every 1 minutes',
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async () => {
  const now = Timestamp.now();
  const [speakers, expiredRooms] = await Promise.all([
    db.collectionGroup('participants').where('speakerExpiresAt', '<=', now).limit(200).get(),
    db.collection('rooms').where('hostExpiresAt', '<=', now).limit(50).get(),
  ]);

  // Room types with a seat timer remove the expired speaker completely.
  // Legacy rooms retain the previous listener-demotion behavior.
  for (const doc of speakers.docs) {
    const roomRef = doc.ref.parent.parent;
    if (!roomRef) continue;
    let shouldDisconnect = false;
    await db.runTransaction(async (tx) => {
      const [roomSnap, memberSnap] = await Promise.all([tx.get(roomRef), tx.get(doc.ref)]);
      if (!memberSnap.exists) return;
      if (!roomSnap.exists) {
        tx.delete(doc.ref);
        return;
      }
      const room = roomSnap.data(), member = memberSnap.data();
      if (member.isAdmin === true) {
        tx.update(doc.ref, {
          speakerExpiresAt: FieldValue.delete(),
          updatedAt: FieldValue.serverTimestamp(),
        });
        return;
      }
      if (member.isSpeaker !== true) {
        tx.update(doc.ref, {
          speakerExpiresAt: FieldValue.delete(),
          updatedAt: FieldValue.serverTimestamp(),
        });
        return;
      }
      const kickOnExpiry = room.expiryMode === 'kick' ||
        room.roomType === 'alpha' || room.roomType === 'private' ||
        room.isPrivate === true || room.isSystemRoom === true;
      if (kickOnExpiry) {
        const count = Number(room.participantCount || 0);
        const permanentAlpha = room.roomType === 'alpha' || room.isSystemRoom === true;
        tx.delete(doc.ref);
        tx.update(roomRef, {
          participantCount: permanentAlpha
            ? Math.max(0, count - 1)
            : Math.max(1, count - 1),
          updatedAt: FieldValue.serverTimestamp(),
        });
        shouldDisconnect = true;
      } else {
        tx.update(doc.ref, {
          isSpeaker: false, isMicOn: false, hasRequestedToBeSpeaker: false,
          speakerExpiresAt: FieldValue.delete(), activeGift: FieldValue.delete(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
    });
    if (shouldDisconnect) {
      try {
        const { roomService } = livekitClients();
        await roomService.removeParticipant(roomRef.id, doc.id);
      } catch (_) {
        // Firestore seat removal remains authoritative.
      }
    }
  }

  for (const roomDoc of expiredRooms.docs) {
    if (roomDoc.data().status !== 'live') continue;
    const members = await roomDoc.ref.collection('participants').get();
    for (let offset = 0; offset < members.docs.length; offset += 450) {
      const batch = db.batch();
      members.docs.slice(offset, offset + 450).forEach((member) => batch.delete(member.ref));
      await batch.commit();
    }
    await roomDoc.ref.update({
      status: 'ended', endedAt: FieldValue.serverTimestamp(),
      hostExpiresAt: FieldValue.delete(),
      participantCount: 0, updatedAt: FieldValue.serverTimestamp(),
    });
    try {
      const { roomService } = livekitClients();
      await roomService.deleteRoom(roomDoc.id);
    } catch (_) {}
  }
});

exports.releaseRoomControlOnLeave = onDocumentDeleted('rooms/{roomId}/participants/{uid}', async (event) => {
  const { roomId, uid } = event.params;
  const roomRef = db.collection('rooms').doc(roomId);
  await db.runTransaction(async (tx) => {
    const room = await tx.get(roomRef);
    if (!room.exists || room.data().roomControllerUid !== uid) return;
    tx.update(roomRef, {
      roomControllerUid: FieldValue.delete(),
      roomControllerClaimedAt: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
});

exports.clearRoomGiftWhenSpeakerDemoted = onDocumentUpdated('rooms/{roomId}/participants/{uid}', async (event) => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!before || !after || before.isSpeaker !== true || after.isSpeaker === true || !after.activeGift) return;
  await event.data.after.ref.update({
    activeGift: FieldValue.delete(),
    updatedAt: FieldValue.serverTimestamp(),
  });
});

exports.grantDailyAction = onCall(async (request) => {
  const uid = uidOf(request), action = required(request.data?.action, 'action', 30);
  if (!['extensions', 'friendAdds', 'micEntries'].includes(action)) throw new HttpsError('invalid-argument', 'Invalid action.');
  const ref = user(uid), today = dayKey();
  const roomId = typeof request.data?.roomId === 'string' ? request.data.roomId : null;
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref); if (!snap.exists) throw new HttpsError('not-found', 'Profile not found.');
    const participantRef = action === 'micEntries' && roomId
      ? db.collection('rooms').doc(roomId).collection('participants').doc(uid)
      : null;
    const participant = participantRef ? await tx.get(participantRef) : null;
    if (action === 'micEntries' && (!participantRef || !participant?.exists)) {
      throw new HttpsError('permission-denied', 'Join a room before entering the microphone.');
    }
    if (action === 'micEntries' &&
        (participant.data().isSpeaker !== true || participant.data().isRoomMuted === true)) {
      throw new HttpsError('permission-denied', 'You must have an active, unmuted speaker seat.');
    }
    const d = snap.data(), plus = d.plusActive === true && d.plusExpiresAt?.toMillis?.() > Date.now();
    const limits = plus ? PLUS : FREE, usage = d.dailyUsage?.date === today ? { ...d.dailyUsage } : { date: today };
    const used = Number(usage[action] || 0); if (used >= limits[action]) throw new HttpsError('resource-exhausted', 'Daily limit reached.');
    usage[action] = used + 1;
    let seconds = action === 'micEntries'
      ? (plus ? PLUS_MIC_SECONDS : FREE_MIC_SECONDS)
      : (action === 'extensions' && plus ? PLUS_EXTENSION_SECONDS : 0);
    tx.set(ref, { dailyUsage: usage, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    if (participantRef && seconds > 0) {
      const member = participant.data();
      const currentExpiry = member.speakerExpiresAt?.toMillis?.() || 0;
      // Speaker assignment already starts the 300/500 second seat timer.
      // Consuming the daily mic-entry right must not silently double that timer.
      if (member.isSpeaker === true && member.isAdmin !== true && currentExpiry > Date.now()) {
        seconds = 0;
      } else {
        const nextExpiry = member.isSpeaker === true && member.isAdmin !== true
          ? Timestamp.fromMillis(Date.now() + seconds * 1000)
          : null;
        tx.update(participantRef, {
          timeRemainingSeconds: FieldValue.increment(seconds),
          ...(nextExpiry ? { speakerExpiresAt: nextExpiry } : {}),
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
    }
    return { used: usage[action], limit: limits[action], seconds };
  });
});

exports.verifyPlusPurchase = onCall({ secrets: [playServiceAccount] }, async (request) => {
  const uid = uidOf(request);
  const productId = required(request.data?.productId, 'productId', 100);
  const token = required(request.data?.purchaseToken, 'purchaseToken', 4096);
  if (!PLUS_PRODUCTS.has(productId)) throw new HttpsError('invalid-argument', 'Unknown Plus product.');

  let credentials;
  try {
    credentials = JSON.parse(playServiceAccount.value());
  } catch (_) {
    throw new HttpsError('failed-precondition', 'Play credentials not configured.');
  }

  const auth = new GoogleAuth({
    credentials,
    scopes: ['https://www.googleapis.com/auth/androidpublisher'],
  });
  const client = await auth.getClient();
  const url = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.alpha.app/purchases/subscriptionsv2/tokens/' + encodeURIComponent(token);
  const response = await client.request({ url, method: 'GET' });
  const purchase = response.data;
  const line = (purchase.lineItems || []).find((item) => item.productId === productId);
  const expiry = Date.parse(line?.expiryTime || '');
  const expectedAccount = crypto.createHash('sha256').update(uid).digest('hex');
  const linkedAccount = purchase.externalAccountIdentifiers?.obfuscatedExternalAccountId;

  if (linkedAccount !== expectedAccount) {
    throw new HttpsError('permission-denied', 'Purchase is not linked to this ALPHA account.');
  }
  if (!line || purchase.subscriptionState !== 'SUBSCRIPTION_STATE_ACTIVE' ||
      !Number.isFinite(expiry) || expiry <= Date.now()) {
    throw new HttpsError('permission-denied', 'No active verified Plus purchase.');
  }

  const tokenHash = crypto.createHash('sha256').update(token).digest('hex');
  const receiptRef = db.collection('verifiedPurchases').doc(tokenHash);
  const profileRef = user(uid);
  const welcomeTransactionRef = db.collection('goldTransactions').doc('plus_welcome_' + uid);
  let welcomeGoldGranted = false;

  await db.runTransaction(async (tx) => {
    const [receipt, profile] = await Promise.all([
      tx.get(receiptRef),
      tx.get(profileRef),
    ]);
    if (!profile.exists) throw new HttpsError('not-found', 'ALPHA profile not found.');

    if (receipt.exists) {
      const prior = receipt.data();
      if (prior.uid !== uid || prior.productId !== productId || prior.type !== 'plus_subscription') {
        throw new HttpsError('already-exists', 'This Google Play purchase token has already been used.');
      }
    } else {
      tx.create(receiptRef, {
        uid,
        productId,
        type: 'plus_subscription',
        tokenHash,
        verifiedAt: FieldValue.serverTimestamp(),
      });
    }

    const profileData = profile.data() || {};
    const update = {
      plusActive: true,
      plusProductId: productId,
      plusExpiresAt: Timestamp.fromMillis(expiry),
      plusPurchaseTokenHash: tokenHash,
      updatedAt: FieldValue.serverTimestamp(),
    };

    // ALPHA's one-time 100 Gold welcome credit is protected by a user-level
    // flag and a deterministic ledger entry, not by a client-side purchase event.
    if (profileData.plusWelcomeGoldGranted !== true) {
      const balance = Number(profileData.goldBalance || 0);
      if (!Number.isSafeInteger(balance) || balance < 0 || balance > Number.MAX_SAFE_INTEGER - 100) {
        throw new HttpsError('failed-precondition', 'Invalid Gold balance.');
      }
      update.goldBalance = balance + 100;
      update.plusWelcomeGoldGranted = true;
      tx.create(welcomeTransactionRef, {
        uid,
        type: 'plus_welcome_credit',
        amount: 100,
        balanceAfter: balance + 100,
        purchaseTokenHash: tokenHash,
        createdAt: FieldValue.serverTimestamp(),
      });
      welcomeGoldGranted = true;
    }
    tx.set(profileRef, update, { merge: true });
  });

  if (purchase.acknowledgementState === 'ACKNOWLEDGEMENT_STATE_PENDING') {
    const acknowledgeUrl = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.alpha.app/purchases/subscriptions/' +
      encodeURIComponent(productId) + '/tokens/' + encodeURIComponent(token) + ':acknowledge';
    await client.request({ url: acknowledgeUrl, method: 'POST', data: {} });
  }

  return {
    active: true,
    expiresAt: new Date(expiry).toISOString(),
    welcomeGoldGranted,
    welcomeGold: welcomeGoldGranted ? 100 : 0,
  };
});
exports.expirePlusEntitlements = onSchedule('every 60 minutes', async () => {
  const docs = await db.collection('users').where('plusActive', '==', true).where('plusExpiresAt', '<=', Timestamp.now()).limit(400).get();
  if (docs.empty) return; const batch = db.batch();
  docs.docs.forEach((d) => batch.update(d.ref, { plusActive: false, plusExpiredAt: FieldValue.serverTimestamp() }));
  await batch.commit();
});


const DEFAULT_GIFTS = [
  { name: 'Gül', priceGold: 10, emoji: '🌹', active: true, sort: 1 },
  { name: 'Kahve', priceGold: 25, emoji: '☕', active: true, sort: 2 },
  { name: 'Kalp', priceGold: 50, emoji: '💜', active: true, sort: 3 },
  { name: 'Yıldız', priceGold: 100, emoji: '⭐', active: true, sort: 4 },
  { name: 'Taç', priceGold: 500, emoji: '👑', active: true, sort: 5 },
];

exports.listGiftCatalogue = onCall(async (request) => {
  uidOf(request);
  const collection = db.collection('giftCatalogue');
  const existing = await collection.get();
  if (existing.empty) {
    const batch = db.batch();
    DEFAULT_GIFTS.forEach((gift, index) => {
      batch.set(collection.doc(['rose', 'coffee', 'heart', 'star', 'crown'][index]), gift);
    });
    await batch.commit();
  }
  const snapshot = await collection.where('active', '==', true).orderBy('sort').get();
  return { gifts: snapshot.docs.map((doc) => ({ id: doc.id, ...doc.data() })) };
});

exports.purchaseCurrencyPack = onCall({ secrets: [playServiceAccount] }, async (request) => {
  const uid = uidOf(request);
  const productId = required(request.data?.productId, 'productId', 100);
  const purchaseToken = required(request.data?.purchaseToken, 'purchaseToken', 4096);
  const packs = {
    alpha_gold_100: { currency: 'goldBalance', amount: 100 },
    alpha_gold_500: { currency: 'goldBalance', amount: 500 },
    alpha_gold_1200: { currency: 'goldBalance', amount: 1200 },
    alpha_crystal_50: { currency: 'crystalBalance', amount: 50 },
    alpha_crystal_250: { currency: 'crystalBalance', amount: 250 },
  };
  const pack = packs[productId];
  if (!pack) throw new HttpsError('invalid-argument', 'Unknown currency pack.');
  let credentials;
  try { credentials = JSON.parse(playServiceAccount.value()); }
  catch (_) { throw new HttpsError('failed-precondition', 'Play credentials not configured.'); }
  const auth = new GoogleAuth({ credentials, scopes: ['https://www.googleapis.com/auth/androidpublisher'] });
  const client = await auth.getClient();
  const base = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.alpha.app/purchases/products/';
  const tokenPath = encodeURIComponent(purchaseToken);
  const verified = await client.request({ url: base + encodeURIComponent(productId) + '/tokens/' + tokenPath, method: 'GET' });
  if (Number(verified.data.purchaseState) !== 0) {
    throw new HttpsError('permission-denied', 'Google Play purchase is not completed.');
  }
  const expectedAccount = crypto.createHash('sha256').update(uid).digest('hex');
  if (verified.data.obfuscatedExternalAccountId !== expectedAccount) {
    throw new HttpsError('permission-denied', 'Purchase is not linked to this ALPHA account.');
  }
  const tokenHash = crypto.createHash('sha256').update(purchaseToken).digest('hex');
  const receiptRef = db.collection('verifiedPurchases').doc(tokenHash);
  const walletRef = user(uid);
  const ledgerRef = db.collection('currencyTransactions').doc('purchase_' + tokenHash);
  let credited = false;

  await db.runTransaction(async (tx) => {
    const [receipt, wallet] = await Promise.all([
      tx.get(receiptRef),
      tx.get(walletRef),
    ]);

    if (receipt.exists) {
      const prior = receipt.data();
      if (prior.uid !== uid || prior.productId !== productId ||
          prior.currency !== pack.currency || prior.amount !== pack.amount) {
        throw new HttpsError('already-exists', 'This Google Play purchase token is already linked to a different account or product.');
      }
      return;
    }

    if (!wallet.exists) throw new HttpsError('not-found', 'Profile not found.');
    const currentBalance = Number(wallet.data()[pack.currency] || 0);
    if (!Number.isSafeInteger(currentBalance) || currentBalance < 0 ||
        currentBalance > Number.MAX_SAFE_INTEGER - pack.amount) {
      throw new HttpsError('failed-precondition', 'Wallet balance is invalid or exceeds the supported limit.');
    }
    const balanceAfter = currentBalance + pack.amount;

    tx.create(receiptRef, {
      uid,
      productId,
      currency: pack.currency,
      amount: pack.amount,
      tokenHash,
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.update(walletRef, {
      [pack.currency]: balanceAfter,
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.create(ledgerRef, {
      uid,
      type: 'store_purchase',
      productId,
      currency: pack.currency,
      amount: pack.amount,
      balanceAfter,
      purchaseTokenHash: tokenHash,
      createdAt: FieldValue.serverTimestamp(),
    });
    credited = true;
  });

  // Consume after the durable receipt and credit commit. A retry after a
  // transient consume failure is safe: the receipt prevents a second credit.
  await client.request({
    url: base + encodeURIComponent(productId) + '/tokens/' + tokenPath + ':consume',
    method: 'POST',
  });
  return { currency: pack.currency, amount: pack.amount, credited };
});


exports.addFirebaseChapters = onCall(async (request) => {
  const uid = uidOf(request), storyId = required(request.data?.storyId, 'storyId', 150);
  const chapters = Array.isArray(request.data?.chapters) ? request.data.chapters : [];
  if (!chapters.length || chapters.length > 30) throw new HttpsError('invalid-argument', 'Invalid chapters.');
  const storyRef = db.collection('stories').doc(storyId), story = await storyRef.get();
  if (!story.exists) throw new HttpsError('not-found', 'Story not found.');
  if (story.data().creatorId !== uid) throw new HttpsError('permission-denied', 'Only creator can add chapters.');
  const batch = db.batch();
  let duration = Number(story.data().playDuration || 0);
  chapters.forEach((chapter, index) => {
    if (!chapter || typeof chapter !== 'object') throw new HttpsError('invalid-argument', 'Invalid chapter.');
    const chapterId = required(chapter.id, 'chapter id', 150);
    const ref = storyRef.collection('chapters').doc(chapterId);
    const coverUrl = required(chapter.coverImageUrl, 'chapter cover', 2048);
    const audioUrl = required(chapter.audioFileUrl, 'chapter audio', 2048);
    const ownedPrefix = '/o/stories%2F' + uid + '%2F' + storyId + '%2F';
    if ((!coverUrl.startsWith('https://') && !coverUrl.includes(ownedPrefix)) || (!audioUrl.startsWith('https://') && !audioUrl.includes(ownedPrefix))) throw new HttpsError('permission-denied', 'Chapter media must be HTTPS or belong to the current user.');
    const playDuration = Math.max(0, Number(chapter.playDuration) || 0);
    duration += playDuration;
    batch.create(ref, {
      title: required(chapter.title, 'chapter title', 100),
      description: typeof chapter.description === 'string' ? chapter.description.slice(0, 1000) : '',
      coverImgUrl: coverUrl,
      audioFileUrl: audioUrl,
      lyrics: typeof chapter.lyrics === 'string' ? chapter.lyrics.slice(0, 50000) : '',
      playDuration, tintColor: typeof chapter.tintColor === 'string' ? chapter.tintColor : 'ffcbc6c6',
      order: Date.now() + index, createdAt: FieldValue.serverTimestamp(),
    });
  });
  batch.update(storyRef, { playDuration: duration, updatedAt: FieldValue.serverTimestamp() });
  await batch.commit();
  return { added: chapters.length };
});


exports.notifyOnFollow = onDocumentCreated('followers/{followerId}', async (event) => {
  const data = event.data?.data() || {};
  const target = data.followingUserId;
  const sender = data.followerUserId;
  if (!target || !sender || target === sender) return;
  await notify(target, {
    type: 'follow', title: 'Yeni takipçi',
    body: (data.followerUsername || 'Bir kullanıcı') + ' seni takip etmeye başladı',
    data: { senderUid: sender, type: 'follow' },
  });
});

exports.notifyOnFriendRequest = onDocumentCreated('friendRequests/{requestId}', async (event) => {
  const data = event.data?.data() || {};
  if (!data.toUid || !data.fromUid) return;
  const sender = (await user(data.fromUid).get()).data() || {};
  await notify(data.toUid, {
    type: 'friendRequest', title: 'Arkadaşlık isteği',
    body: (sender.username || sender.displayName || 'Bir kullanıcı') + ' sana arkadaşlık isteği gönderdi',
    data: { senderUid: data.fromUid, requestId: event.params.requestId, type: 'friendRequest' },
  });
});

exports.notifyOnFriendAccepted = onDocumentUpdated('friendRequests/{requestId}', async (event) => {
  const before = event.data?.before.data() || {}, after = event.data?.after.data() || {};
  if (before.status === 'accepted' || after.status !== 'accepted' || !after.fromUid) return;
  const accepter = (await user(after.toUid).get()).data() || {};
  await notify(after.fromUid, {
    type: 'friendAccepted', title: 'İstek kabul edildi',
    body: (accepter.username || accepter.displayName || 'Bir kullanıcı') + ' arkadaşlık isteğini kabul etti',
    data: { senderUid: after.toUid, requestId: event.params.requestId, type: 'friendAccepted' },
  });
});

exports.notifyOnUpcomingRoomSubscriber = onDocumentCreated('upcomingRooms/{roomId}/subscribers/{uid}', async (event) => {
  const subscriber = event.data?.data() || {};
  const room = await db.collection('upcomingRooms').doc(event.params.roomId).get();
  if (!room.exists) return;
  const owner = room.data().creatorUid;
  if (!owner || owner === event.params.uid) return;
  await notify(owner, {
    type: 'upcomingRoomSubscriber', title: 'Etkinliğine katılım var',
    body: (subscriber.username || subscriber.name || 'Bir kullanıcı') + ' planlanan odana katılacak',
    data: { roomId: event.params.roomId, subscriberUid: event.params.uid, type: 'upcomingRoomSubscriber' },
  });
});

exports.notifyOnRoomMention = onDocumentCreated('rooms/{roomId}/messages/{messageId}', async (event) => {
  const data = event.data?.data() || {};
  const mentions = Array.isArray(data.mentionedUids) ? [...new Set(data.mentionedUids)] : [];
  const targets = mentions.filter((uid) => typeof uid === 'string' && uid !== data.creatorId);
  const sender = (await user(data.creatorId).get()).data() || {};
  await Promise.all(targets.map((targetUid) => notify(targetUid, {
    type: 'roomMention', title: 'Odada senden bahsedildi',
    body: (sender.username || sender.displayName || 'Bir kullanıcı') + ': ' + String(data.content || '').slice(0, 160),
    data: { roomId: event.params.roomId, messageId: event.params.messageId, type: 'roomMention' },
  })));
});


exports.notifyUpcomingRoomSubscribers = onCall(async (request) => {
  const uid = uidOf(request);
  const roomId = required(request.data?.roomId, 'roomId', 150);
  const roomRef = db.collection('upcomingRooms').doc(roomId);
  const room = await roomRef.get();
  if (!room.exists) throw new HttpsError('not-found', 'Upcoming room not found.');
  if (room.data().creatorUid !== uid) throw new HttpsError('permission-denied', 'Only the room host can notify subscribers.');
  const title = required(request.data?.title, 'title', 100);
  const body = required(request.data?.body, 'body', 300);
  const subscribers = await roomRef.collection('subscribers').get();
  const targets = [...new Set(subscribers.docs.map((doc) => doc.id).filter((id) => id !== uid))];
  await Promise.all(targets.map((target) => notify(target, {
    type: 'upcomingRoom', title, body,
    data: { roomId, type: 'upcomingRoom' },
  })));
  return { notified: targets.length };
});

exports.sendFriendCallNotification = onCall(async (request) => {
  const callerUid = uidOf(request);
  const receiverUid = required(request.data?.receiverUid, 'receiverUid', 150);
  const callId = required(request.data?.callId, 'callId', 150);
  const callRef = db.collection('friendCalls').doc(callId);
  const call = await callRef.get();
  if (!call.exists || call.data().callerUid !== callerUid || call.data().recieverUid !== receiverUid) {
    throw new HttpsError('permission-denied', 'Call does not belong to this caller and recipient.');
  }
  const receiver = await user(receiverUid).get();
  if (!receiver.exists) throw new HttpsError('not-found', 'Recipient not found.');
  const status = receiver.data().activityStatus || 'online';
  if (['dnd', 'invisible', 'offline'].includes(status)) return { blocked: true, reason: status };
  const caller = (await user(callerUid).get()).data() || {};
  await notify(receiverUid, {
    type: 'friendCall', title: 'Gelen arama',
    body: (caller.displayName || caller.username || 'Bir arkadaşın') + ' seni arıyor',
    data: {
      call_id: callId,
      caller_uid: callerUid,
      caller_name: call.data().callerName,
      caller_username: call.data().callerUsername,
      caller_profile_image_url: call.data().callerProfileImageUrl,
      livekit_room_id: call.data().livekitRoomId,
      type: 'incoming_call',
      extra: JSON.stringify(call.data()),
    },
  });
  return { blocked: false };
});


exports.joinPairLiveKitRoom = onCall({
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async (request) => {
  const uid = uidOf(request), pairId = required(request.data?.pairId, 'pairId', 150);
  const pair = await db.collection('activePairs').doc(pairId).get();
  if (!pair.exists || ![pair.data().uid1, pair.data().uid2].includes(uid)) {
    throw new HttpsError('permission-denied', 'You are not a member of this pair.');
  }
  const roomName = 'alpha_pair_' + pairId;
  const { roomService } = livekitClients();
  let existing = await roomService.listRooms([roomName]);
  if (!existing.length) {
    try {
      await roomService.createRoom({ name: roomName, emptyTimeout: 60, maxParticipants: 2 });
    } catch (error) {
      existing = await roomService.listRooms([roomName]);
      if (!existing.length) throw error;
    }
  }
  const roomRef = db.collection('rooms').doc(pairId);
  await db.runTransaction(async (tx) => {
    const room = await tx.get(roomRef);
    const memberRef = roomRef.collection('participants').doc(uid);
    const member = await tx.get(memberRef);
    if (!room.exists) {
      tx.create(roomRef, {
        name: roomName, description: 'Private pair voice session',
        ownerUid: pair.data().uid1, capacity: 2, participantCount: 1,
        isPrivate: true, status: 'live', tags: [],
        createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
        reportedUsers: [],
      });
    }
    if (!member.exists) {
      const currentCount = room.exists ? Number(room.data().participantCount || 0) : 0;
      if (currentCount >= 2) throw new HttpsError('resource-exhausted', 'Pair room is full.');
      tx.create(memberRef, {
        uid, isAdmin: uid === pair.data().uid1, isModerator: false,
        isSpeaker: true, isMicOn: false, hasRequestedToBeSpeaker: false,
        joinedAt: FieldValue.serverTimestamp(),
      });
      if (room.exists) tx.update(roomRef, { participantCount: currentCount + 1, updatedAt: FieldValue.serverTimestamp() });
    }
  });
  const token = await createParticipantToken({ roomName, uid });
  return { ...token, myDocId: uid };
});

exports.cleanupPairLiveKitRoom = onDocumentDeleted({
  document: 'activePairs/{pairId}',
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async (event) => {
  const roomId = event.params.pairId;
  const roomRef = db.collection('rooms').doc(roomId);
  try {
    const { roomService } = livekitClients();
    await roomService.deleteRoom('alpha_pair_' + roomId);
  } catch (_) {}
  const members = await roomRef.collection('participants').get();
  const batch = db.batch();
  members.docs.forEach((doc) => batch.delete(doc.ref));
  batch.delete(roomRef);
  await batch.commit();
});


exports.createFriendCall = onCall({
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async (request) => {
  const uid = uidOf(request);
  const receiverUid = required(request.data?.recieverUid, 'recieverUid', 150);
  if (receiverUid === uid) throw new HttpsError('invalid-argument', 'Cannot call yourself.');
  const [outgoing, incoming] = await Promise.all([
    db.collection('friendRequests').where('fromUid', '==', uid).where('toUid', '==', receiverUid).where('status', '==', 'accepted').limit(1).get(),
    db.collection('friendRequests').where('fromUid', '==', receiverUid).where('toUid', '==', uid).where('status', '==', 'accepted').limit(1).get(),
  ]);
  if (outgoing.empty && incoming.empty) throw new HttpsError('permission-denied', 'Friend calls are available only between accepted friends.');
  const [callerSnap, receiverSnap] = await Promise.all([user(uid).get(), user(receiverUid).get()]);
  if (!callerSnap.exists || !receiverSnap.exists) throw new HttpsError('not-found', 'Caller or recipient profile not found.');
  const caller = callerSnap.data(), receiver = receiverSnap.data();
  const roomId = 'alpha_call_' + crypto.randomUUID().replaceAll('-', '').slice(0, 24);
  const { roomService } = livekitClients();
  await roomService.createRoom({ name: roomId, emptyTimeout: 60, maxParticipants: 2 });
  const roomRef = db.collection('rooms').doc(roomId);
  const callRef = db.collection('friendCalls').doc();
  const call = {
    callerName: caller.displayName || caller.name || '',
    recieverName: receiver.displayName || receiver.name || '',
    callerUsername: caller.username || '',
    recieverUsername: receiver.username || '',
    callerUid: uid, recieverUid: receiverUid,
    callerProfileImageUrl: caller.profileImageUrl || caller.photoUrl || '',
    recieverProfileImageUrl: receiver.profileImageUrl || receiver.photoUrl || '',
    livekitRoomId: roomId, callStatus: 'waiting',
    createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
  };
  try {
    await db.runTransaction(async (tx) => {
      tx.create(roomRef, {
        name: roomId, description: 'Private friend call',
        ownerUid: uid, capacity: 2, participantCount: 0,
        isPrivate: true, status: 'live', tags: [],
        createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
        reportedUsers: [],
      });
      tx.create(callRef, call);
    });
  } catch (error) {
    try { await roomService.deleteRoom(roomId); } catch (_) {}
    throw new HttpsError('internal', 'Could not create friend call.', { cause: String(error) });
  }
  const responseCall = { ...call };
  delete responseCall.createdAt;
  delete responseCall.updatedAt;
  return { callId: callRef.id, call: responseCall, livekitRoomId: roomId };
});

exports.cleanupFriendCallRoom = onDocumentUpdated({
  document: 'friendCalls/{callId}',
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async (event) => {
  const before = event.data?.before.data() || {}, after = event.data?.after.data() || {};
  if (before.callStatus === after.callStatus || !['ended', 'declined'].includes(after.callStatus)) return;
  const roomId = after.livekitRoomId;
  if (!roomId) return;
  try { await livekitClients().roomService.deleteRoom(roomId); } catch (_) {}
  const roomRef = db.collection('rooms').doc(roomId);
  const members = await roomRef.collection('participants').get();
  const batch = db.batch();
  members.docs.forEach((doc) => batch.delete(doc.ref));
  batch.delete(roomRef);
  await batch.commit();
});


exports.extendRoomParticipantTime = onCall(async (request) => {
  const uid = uidOf(request);
  const roomId = required(request.data?.roomId, 'roomId', 150);
  const targetUid = required(request.data?.targetUid || uid, 'targetUid', 150);
  const roomRef = db.collection('rooms').doc(roomId);
  const callerRef = roomRef.collection('participants').doc(uid);
  const targetRef = roomRef.collection('participants').doc(targetUid);
  const accountRef = user(uid);
  const targetAccountRef = user(targetUid);
  const day = dayKey();

  return db.runTransaction(async (tx) => {
    const [room, caller, target, account, targetAccount] = await Promise.all([
      tx.get(roomRef), tx.get(callerRef), tx.get(targetRef),
      tx.get(accountRef), tx.get(targetAccountRef),
    ]);
    if (!room.exists || room.data().status !== 'live' ||
        !caller.exists || !target.exists || !account.exists || !targetAccount.exists) {
      throw new HttpsError('permission-denied', 'You and the target must be in the same active room.');
    }
    const profile = account.data();
    const callerPlus = profile.plusActive === true &&
      profile.plusExpiresAt?.toMillis?.() > Date.now();
    const targetProfile = targetAccount.data();
    const targetPlus = targetProfile.plusActive === true &&
      targetProfile.plusExpiresAt?.toMillis?.() > Date.now();
    if (!callerPlus && targetUid !== uid) {
      throw new HttpsError('permission-denied', 'Only Plus members can extend another participant.');
    }

    const usage = profile.dailyUsage?.date === day ? { ...profile.dailyUsage } : { date: day };
    const used = Number(usage.extensions || 0);
    const limit = callerPlus ? PLUS_DAILY.extensions : FREE_DAILY.extensions;
    let seconds, payment;
    if (used < limit) {
      // Daily entitlement is always consumed before Gold.
      usage.extensions = used + 1;
      seconds = targetPlus ? PLUS_EXTENSION_SECONDS : 250;
      payment = 'daily';
      tx.set(accountRef, { dailyUsage: usage, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    } else {
      const balance = Number(profile.goldBalance || 0);
      if (!Number.isSafeInteger(balance) || balance < 2) {
        throw new HttpsError('failed-precondition', 'Daily extension rights are exhausted and 2 Gold are required.');
      }
      seconds = targetPlus ? 400 : 200;
      payment = 'gold';
      tx.update(accountRef, {
        goldBalance: balance - 2,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    const currentExpiry = target.data().speakerExpiresAt?.toMillis?.() || Date.now();
    const nextExpiry = Timestamp.fromMillis(Math.max(Date.now(), currentExpiry) + seconds * 1000);
    tx.update(targetRef, {
      timeRemainingSeconds: FieldValue.increment(seconds),
      ...(target.data().isSpeaker === true ? { speakerExpiresAt: nextExpiry } : {}),
      updatedAt: FieldValue.serverTimestamp(),
    });
    if (room.data().ownerUid === targetUid) {
      const currentHostExpiry = room.data().hostExpiresAt?.toMillis?.() || Date.now();
      tx.update(roomRef, {
        hostExpiresAt: Timestamp.fromMillis(Math.max(Date.now(), currentHostExpiry) + seconds * 1000),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    return { secondsAdded: seconds, used: payment === 'daily' ? usage.extensions : used,
      limit, targetUid, payment, goldSpent: payment === 'gold' ? 2 : 0 };
  });
});




const WHEEL_REWARDS = [
  { below: 35, gold: 0 },
  { below: 75, gold: 1 },
  { below: 95, gold: 2 },
  { below: 100, gold: 3 },
];
const MINES_CASHOUT = [0, 1, 1, 2, 3, 5, 8, 12];

exports.playGoldWheel = onCall(async (request) => {
  const uid = uidOf(request);
  const accountRef = user(uid);
  const roll = crypto.randomInt(100);
  const reward = WHEEL_REWARDS.find((item) => roll < item.below)?.gold ?? 0;
  const ledgerRef = db.collection('miniGameTransactions').doc();
  const result = await db.runTransaction(async (tx) => {
    const account = await tx.get(accountRef);
    if (!account.exists) throw new HttpsError('not-found', 'Profile not found.');
    const balance = Number(account.data().goldBalance || 0);
    if (!Number.isSafeInteger(balance) || balance < 1) {
      throw new HttpsError('failed-precondition', 'Şans Çarkı için 1 Altın gerekli.');
    }
    const balanceAfter = balance - 1 + reward;
    tx.update(accountRef, { goldBalance: balanceAfter, updatedAt: FieldValue.serverTimestamp() });
    tx.create(ledgerRef, {
      uid, game: 'wheel', entryGold: 1, rewardGold: reward,
      createdAt: FieldValue.serverTimestamp(),
    });
    return { rewardGold: reward, balanceAfter };
  });
  return result;
});

exports.startGoldMinesGame = onCall(async (request) => {
  const uid = uidOf(request);
  const accountRef = user(uid);
  const gameRef = db.collection('miniGameSessions').doc();
  const ledgerRef = db.collection('miniGameTransactions').doc();
  const mines = new Set();
  while (mines.size < 2) mines.add(crypto.randomInt(9));
  await db.runTransaction(async (tx) => {
    const account = await tx.get(accountRef);
    if (!account.exists) throw new HttpsError('not-found', 'Profile not found.');
    const balance = Number(account.data().goldBalance || 0);
    if (!Number.isSafeInteger(balance) || balance < 1) {
      throw new HttpsError('failed-precondition', 'Mayın Tarlası için 1 Altın gerekli.');
    }
    tx.update(accountRef, { goldBalance: balance - 1, updatedAt: FieldValue.serverTimestamp() });
    tx.create(gameRef, {
      uid, game: 'mines', mines: [...mines], revealed: [],
      status: 'active', entryGold: 1, createdAt: FieldValue.serverTimestamp(),
    });
    tx.create(ledgerRef, {
      uid, game: 'mines', sessionId: gameRef.id,
      entryGold: 1, rewardGold: 0, status: 'started',
      createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { sessionId: gameRef.id, cellCount: 9, mineCount: 2 };
});

exports.revealGoldMinesCell = onCall(async (request) => {
  const uid = uidOf(request);
  const sessionId = required(request.data?.sessionId, 'sessionId', 150);
  const index = request.data?.index;
  if (!Number.isInteger(index) || index < 0 || index > 8) {
    throw new HttpsError('invalid-argument', 'Invalid cell.');
  }
  const ref = db.collection('miniGameSessions').doc(sessionId);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists || snap.data().uid !== uid || snap.data().status !== 'active') {
      throw new HttpsError('failed-precondition', 'This game is no longer active.');
    }
    const data = snap.data();
    const revealed = Array.isArray(data.revealed) ? data.revealed : [];
    if (revealed.includes(index)) throw new HttpsError('already-exists', 'This cell was already opened.');
    const next = [...revealed, index];
    const mine = (data.mines || []).includes(index);
    if (mine) {
      tx.update(ref, { revealed: next, status: 'lost', endedAt: FieldValue.serverTimestamp() });
      return { mine: true, safeCount: revealed.length, lost: true };
    }
    tx.update(ref, { revealed: next, updatedAt: FieldValue.serverTimestamp() });
    return { mine: false, safeCount: next.length, lost: false };
  });
});

exports.cashOutGoldMinesGame = onCall(async (request) => {
  const uid = uidOf(request);
  const sessionId = required(request.data?.sessionId, 'sessionId', 150);
  const gameRef = db.collection('miniGameSessions').doc(sessionId);
  const accountRef = user(uid);
  const ledgerRef = db.collection('miniGameTransactions').doc();
  return db.runTransaction(async (tx) => {
    const [game, account] = await Promise.all([tx.get(gameRef), tx.get(accountRef)]);
    if (!game.exists || game.data().uid !== uid || game.data().status !== 'active' || !account.exists) {
      throw new HttpsError('failed-precondition', 'This game cannot be cashed out.');
    }
    const safeCount = (game.data().revealed || []).length;
    if (safeCount < 1 || safeCount > 7) {
      throw new HttpsError('failed-precondition', 'Open at least one safe cell first.');
    }
    const reward = MINES_CASHOUT[safeCount] || 0;
    const balanceAfter = Number(account.data().goldBalance || 0) + reward;
    tx.update(accountRef, { goldBalance: balanceAfter, updatedAt: FieldValue.serverTimestamp() });
    tx.update(gameRef, {
      status: 'cashed_out', rewardGold: reward, endedAt: FieldValue.serverTimestamp(),
    });
    tx.create(ledgerRef, {
      uid, game: 'mines', sessionId, entryGold: 0, rewardGold: reward,
      safeCount, status: 'cashed_out', createdAt: FieldValue.serverTimestamp(),
    });
    return { rewardGold: reward, balanceAfter, safeCount };
  });
});



exports.stripLegacyUsernameEmails = onSchedule('every 24 hours', async () => {
  const usernames = db.collection('usernames');
  let cursor = null;
  while (true) {
    let query = usernames.orderBy('__name__').limit(400);
    if (cursor) query = query.startAfter(cursor);
    const page = await query.get();
    if (page.empty) break;
    const batch = db.batch();
    let changed = 0;
    for (const doc of page.docs) {
      if (Object.prototype.hasOwnProperty.call(doc.data(), 'email')) {
        batch.update(doc.ref, { email: FieldValue.delete() });
        changed += 1;
      }
    }
    if (changed) await batch.commit();
    cursor = page.docs[page.docs.length - 1];
    if (page.size < 400) break;
  }
});

exports.expireGoldMinesSessions = onSchedule('every 10 minutes', async () => {
  const cutoff = Timestamp.fromMillis(Date.now() - 30 * 60 * 1000);
  const expired = await db.collection('miniGameSessions')
    .where('status', '==', 'active')
    .where('createdAt', '<=', cutoff)
    .limit(400)
    .get();
  if (expired.empty) return;
  const batch = db.batch();
  expired.docs.forEach((doc) => batch.update(doc.ref, {
    status: 'expired',
    endedAt: FieldValue.serverTimestamp(),
  }));
  await batch.commit();
});

exports.toggleRoomParticipantLike = onCall(async (request) => {
  const uid = uidOf(request);
  const roomId = required(request.data?.roomId, 'roomId', 150);
  const targetUid = required(request.data?.targetUid, 'targetUid', 150);
  if (uid === targetUid) throw new HttpsError('invalid-argument', 'You cannot like yourself.');
  const roomRef = db.collection('rooms').doc(roomId);
  const actorRef = roomRef.collection('participants').doc(uid);
  const targetRef = roomRef.collection('participants').doc(targetUid);
  const likeRef = targetRef.collection('likes').doc(uid);
  return db.runTransaction(async (tx) => {
    const [room, actor, target, like] = await Promise.all([
      tx.get(roomRef), tx.get(actorRef), tx.get(targetRef), tx.get(likeRef),
    ]);
    if (!room.exists || room.data().status !== 'live' || !actor.exists || !target.exists) {
      throw new HttpsError('permission-denied', 'Both users must be in the same active room.');
    }
    const count = Number(target.data().likesCount || 0);
    if (like.exists) {
      tx.delete(likeRef);
      tx.update(targetRef, { likesCount: Math.max(0, count - 1), updatedAt: FieldValue.serverTimestamp() });
      return { liked: false, likesCount: Math.max(0, count - 1) };
    }
    tx.create(likeRef, { uid, createdAt: FieldValue.serverTimestamp() });
    tx.update(targetRef, { likesCount: count + 1, updatedAt: FieldValue.serverTimestamp() });
    return { liked: true, likesCount: count + 1 };
  });
});

exports.claimRoomControl = onCall(async (request) => {
  const uid = uidOf(request);
  const roomId = required(request.data?.roomId, 'roomId', 150);
  const roomRef = db.collection('rooms').doc(roomId);
  const accountRef = user(uid);
  await db.runTransaction(async (tx) => {
    const [room, member, account] = await Promise.all([
      tx.get(roomRef), tx.get(roomRef.collection('participants').doc(uid)), tx.get(accountRef),
    ]);
    if (!room.exists || room.data().status !== 'live' || !member.exists || !account.exists) {
      throw new HttpsError('permission-denied', 'Join the active room before claiming it.');
    }
    if (room.data().roomType === 'alpha' || room.data().isSystemRoom === true) {
      throw new HttpsError('failed-precondition', 'Alpha rooms do not have a room claimant.');
    }
    if (room.data().roomControllerUid && room.data().roomControllerUid !== uid) {
      throw new HttpsError('already-exists', 'This room has already been claimed.');
    }
    if (room.data().roomControllerUid === uid) return;
    const balance = Number(account.data().goldBalance || 0);
    if (!Number.isSafeInteger(balance) || balance < 1) {
      throw new HttpsError('failed-precondition', '1 Gold is required to claim room control.');
    }
    tx.update(accountRef, { goldBalance: balance - 1, updatedAt: FieldValue.serverTimestamp() });
    tx.update(roomRef, {
      roomControllerUid: uid,
      roomControllerClaimedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
  return { claimed: true, goldSpent: 1 };
});

exports.setRoomParticipantMute = onCall({
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async (request) => {
  const uid = uidOf(request);
  const roomId = required(request.data?.roomId, 'roomId', 150);
  const targetUid = required(request.data?.targetUid, 'targetUid', 150);
  const muted = request.data?.muted;
  if (typeof muted !== 'boolean' || targetUid === uid) {
    throw new HttpsError('invalid-argument', 'Invalid mute request.');
  }
  const roomRef = db.collection('rooms').doc(roomId);
  await db.runTransaction(async (tx) => {
    const [room, actor, target] = await Promise.all([
      tx.get(roomRef), tx.get(roomRef.collection('participants').doc(uid)),
      tx.get(roomRef.collection('participants').doc(targetUid)),
    ]);
    if (!room.exists || room.data().status !== 'live' ||
        room.data().roomControllerUid !== uid || !actor.exists || !target.exists) {
      throw new HttpsError('permission-denied', 'Only the room claimant can manage other microphones.');
    }
    if (target.data().isAdmin === true) {
      throw new HttpsError('permission-denied', 'The room host cannot be muted by the claimant.');
    }
    tx.update(roomRef.collection('participants').doc(targetUid), {
      isMicOn: muted ? false : target.data().isMicOn === true,
      isRoomMuted: muted,
      updatedAt: FieldValue.serverTimestamp(),
    });
  });

  // Apply the mute to the actual LiveKit microphone track as well as Firestore.
  try {
    const { roomService } = livekitClients();
    const participants = await roomService.listParticipants(roomId);
    const liveParticipant = participants.find((p) => p.identity === targetUid);
    const microphone = liveParticipant?.tracks?.find((track) =>
      track.source ===  MICROPHONE_SOURCE || track.type === 'AUDIO');
    if (microphone?.sid) {
      await roomService.mutePublishedTrack(roomId, targetUid, microphone.sid, muted);
    }
  } catch (error) {
    if (muted) throw new HttpsError('internal', 'Could not mute the LiveKit microphone.', { cause: String(error) });
  }
  return { muted, targetUid };
});

exports.deleteFirebaseChapter = onCall(async (request) => {
  const uid = uidOf(request), storyId = required(request.data?.storyId, 'storyId', 150);
  const chapterId = required(request.data?.chapterId, 'chapterId', 150);
  const storyRef = db.collection('stories').doc(storyId);
  const chapterRef = storyRef.collection('chapters').doc(chapterId);
  await db.runTransaction(async (tx) => {
    const [story, chapter] = await Promise.all([tx.get(storyRef), tx.get(chapterRef)]);
    if (!story.exists || story.data().creatorId !== uid) throw new HttpsError('permission-denied', 'Only creator can delete chapters.');
    if (!chapter.exists) return;
    const duration = Math.max(0, Number(story.data().playDuration || 0) - Number(chapter.data().playDuration || 0));
    tx.delete(chapterRef);
    tx.update(storyRef, { playDuration: duration, updatedAt: FieldValue.serverTimestamp() });
  });
  return { deleted: true };
});


exports.createFriendRequest = onCall(async (request) => {
  const uid = uidOf(request), receiverUid = required(request.data?.receiverUid, 'receiverUid', 150);
  if (receiverUid === uid) throw new HttpsError('invalid-argument', 'Cannot add yourself.');
  const ids = [uid, receiverUid].sort(), requestId = ids[0] + '_' + ids[1];
  const requestRef = db.collection('friendRequests').doc(requestId);
  const senderRef = user(uid), receiverRef = user(receiverUid);
  await db.runTransaction(async (tx) => {
    const [existing, senderSnap, receiverSnap] = await Promise.all([
      tx.get(requestRef), tx.get(senderRef), tx.get(receiverRef),
    ]);
    if (existing.exists) return;
    if (!senderSnap.exists || !receiverSnap.exists) throw new HttpsError('not-found', 'User profile not found.');
    const sender = senderSnap.data(), receiver = receiverSnap.data();
    const plus = sender.plusActive === true && sender.plusExpiresAt?.toMillis?.() > Date.now();
    const day = dayKey(), usage = sender.dailyUsage?.date === day ? { ...sender.dailyUsage } : { date: day };
    const limit = plus ? PLUS_DAILY.friendAdds : FREE_DAILY.friendAdds;
    const used = Number(usage.friendAdds || 0);
    if (used >= limit) throw new HttpsError('resource-exhausted', 'Daily friend-add limit reached.');
    usage.friendAdds = used + 1;
    const senderRating = Number(sender.ratingCount || 0) > 0 ? Number(sender.ratingTotal || 0) / Number(sender.ratingCount) : 0;
    const receiverRating = Number(receiver.ratingCount || 0) > 0 ? Number(receiver.ratingTotal || 0) / Number(receiver.ratingCount) : 0;
    tx.create(requestRef, {
      senderId: uid, recieverId: receiverUid,
      senderProfileImgUrl: sender.profileImageUrl || sender.photoUrl || '',
      recieverProfileImgUrl: receiver.profileImageUrl || receiver.photoUrl || '',
      senderUsername: sender.username || '', recieverUsername: receiver.username || '',
      senderName: sender.displayName || sender.name || '',
      recieverName: receiver.displayName || receiver.name || '',
      requestStatus: 'sent', requestSentByUserId: uid,
      docId: requestId, users: [uid, receiverUid],
      senderRating, recieverRating,
      fromUid: uid, toUid: receiverUid, status: 'sent',
      createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    });
    tx.set(senderRef, { dailyUsage: usage, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
  });
  return { requestId };
});

exports.acceptFriendRequest = onCall(async (request) => {
  const uid = uidOf(request), requestId = required(request.data?.requestId, 'requestId', 200);
  const ref = db.collection('friendRequests').doc(requestId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'Friend request not found.');
    const data = snap.data();
    if (data.toUid !== uid || data.status !== 'sent') throw new HttpsError('permission-denied', 'Only the recipient can accept this request.');
    tx.update(ref, { requestStatus: 'accepted', status: 'accepted', updatedAt: FieldValue.serverTimestamp() });
  });
  return { accepted: true };
});

exports.deleteFriendRequest = onCall(async (request) => {
  const uid = uidOf(request), requestId = required(request.data?.requestId, 'requestId', 200);
  const ref = db.collection('friendRequests').doc(requestId);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return;
    if (!Array.isArray(snap.data().users) || !snap.data().users.includes(uid)) {
      throw new HttpsError('permission-denied', 'Only a friend in this relationship can remove it.');
    }
    tx.delete(ref);
  });
  return { deleted: true };
});


// Short-video feed and 24-hour social stories.
function ownedStorageUrl(url, folder, uid, id) {
  if (typeof url !== 'string' || !url.startsWith('https://')) return false;
  let decoded = url;
  try { decoded = decodeURIComponent(url); } catch (_) {}
  return decoded.includes('/' + folder + '/' + uid + '/' + id + '.') ||
    decoded.includes(folder + '/' + uid + '/' + id + '.');
}

exports.publishShortVideo = onCall(async (request) => {
  const uid = uidOf(request);
  const data = request.data || {};
  const postId = required(data.postId, 'postId', 150);
  const mediaUrl = required(data.mediaUrl, 'mediaUrl', 2048);
  const caption = typeof data.caption === 'string' ? data.caption.trim().slice(0, 500) : '';
  if (!ownedStorageUrl(mediaUrl, 'shortVideos', uid, postId)) {
    throw new HttpsError('permission-denied', 'Video must be uploaded to your own account storage.');
  }
  await enforceSocialRateLimit(uid, 'video_publish', 5, 60 * 60 * 1000);
  const profile = await user(uid).get();
  if (!profile.exists) throw new HttpsError('failed-precondition', 'Complete your profile first.');
  const p = profile.data() || {};
  const ref = db.collection('videoPosts').doc(postId);
  await ref.create({
    uid,
    authorName: p.displayName || p.name || 'ALPHA kullanıcısı',
    username: p.username || '',
    avatarUrl: p.profileImageUrl || p.photoUrl || '',
    mediaUrl,
    caption,
    status: 'published',
    likeCount: 0,
    commentCount: 0,
    viewCount: 0,
    moderationStatus: 'approved',
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  });
  try {
    await notifyFollowers(uid, {
      type: 'shortVideo',
      title: 'Yeni video',
      body: (p.displayName || p.username || 'Bir kullanıcı') + ' yeni bir video paylaştı.',
      data: { postId, type: 'shortVideo' },
    });
  } catch (_) {
    // Publishing is committed; temporary push failures must not make clients retry.
  }
  return { postId, published: true };
});

exports.toggleShortVideoLike = onCall(async (request) => {
  const uid = uidOf(request);
  const postId = required(request.data?.postId, 'postId', 150);
  const postRef = db.collection('videoPosts').doc(postId);
  const likeRef = postRef.collection('likes').doc(uid);
  let liked = false;
  let likeCount = 0;
  let creatorUid = '';
  await db.runTransaction(async (tx) => {
    const [post, like] = await Promise.all([tx.get(postRef), tx.get(likeRef)]);
    if (!post.exists || post.data().status !== 'published' ||
        post.data().moderationStatus === 'review') {
      throw new HttpsError('not-found', 'Video bulunamadı.');
    }
    creatorUid = post.data().uid || '';
    const storedCount = Number(post.data().likeCount || 0);
    if (!Number.isSafeInteger(storedCount) || storedCount < 0) {
      throw new HttpsError('failed-precondition', 'Beğeni sayısı doğrulanamadı.');
    }
    likeCount = storedCount;
    if (like.exists) {
      tx.delete(likeRef);
      likeCount = Math.max(0, likeCount - 1);
    } else {
      tx.create(likeRef, { uid, createdAt: FieldValue.serverTimestamp() });
      likeCount += 1;
      liked = true;
    }
    tx.update(postRef, { likeCount, updatedAt: FieldValue.serverTimestamp() });
  });
  if (liked && creatorUid && creatorUid !== uid) {
    try {
      const p = (await user(uid).get()).data() || {};
      await notify(creatorUid, {
        type: 'videoLike', title: 'Videon beğenildi',
        body: (p.username || p.displayName || 'Bir kullanıcı') + ' videonu beğendi.',
        data: { postId, uid, type: 'videoLike' },
      });
    } catch (_) {
      // A push failure must not roll back a committed like.
    }
  }
  return { liked, likeCount };
});

exports.toggleShortVideoSave = onCall(async (request) => {
  const uid = uidOf(request);
  const postId = required(request.data?.postId, 'postId', 150);
  const postRef = db.collection('videoPosts').doc(postId);
  const savedRef = db.collection('users').doc(uid).collection('savedVideos').doc(postId);
  let saved = false;
  await db.runTransaction(async (tx) => {
    const [post, existing] = await Promise.all([tx.get(postRef), tx.get(savedRef)]);
    if (!post.exists || post.data().status !== 'published') throw new HttpsError('not-found', 'Video bulunamadı.');
    if (existing.exists) tx.delete(savedRef);
    else {
      tx.create(savedRef, { postId, uid, authorUid: post.data().uid || '', savedAt: FieldValue.serverTimestamp() });
      saved = true;
    }
  });
  return { saved };
});

exports.addShortVideoComment = onCall(async (request) => {
  const uid = uidOf(request);
  const postId = required(request.data?.postId, 'postId', 150);
  const text = required(request.data?.text, 'text', 300)
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, '')
    .trim();
  if (!text) throw new HttpsError('invalid-argument', 'Yorum boş olamaz.');
  await enforceSocialRateLimit(uid, 'video_comment', 30, 60 * 60 * 1000);
  const postRef = db.collection('videoPosts').doc(postId);
  const profileRef = user(uid);
  const commentRef = postRef.collection('comments').doc();
  let creatorUid = '';
  const result = await db.runTransaction(async (tx) => {
    const [post, profile] = await Promise.all([tx.get(postRef), tx.get(profileRef)]);
    if (!post.exists || post.data().status !== 'published' ||
        post.data().moderationStatus === 'review') {
      throw new HttpsError('not-found', 'Video bulunamadı.');
    }
    if (!profile.exists) throw new HttpsError('failed-precondition', 'Kullanıcı profili bulunamadı.');
    const p = profile.data() || {};
    creatorUid = post.data().uid || '';
    tx.create(commentRef, {
      uid, authorUid: uid,
      authorName: p.displayName || p.name || 'ALPHA kullanıcısı',
      username: p.username || '',
      avatarUrl: p.profileImageUrl || p.photoUrl || '',
      text, createdAt: FieldValue.serverTimestamp(),
    });
    tx.update(postRef, {
      commentCount: FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { commentId: commentRef.id };
  });
  if (creatorUid && creatorUid !== uid) {
    try {
      const p = (await profileRef.get()).data() || {};
      await notify(creatorUid, {
        type: 'videoComment', title: 'Videona yorum yapıldı',
        body: (p.username || p.displayName || 'Bir kullanıcı') + ' videona yorum yaptı.',
        data: { postId, commentId: result.commentId, uid, type: 'videoComment' },
      });
    } catch (_) {
      // Notification delivery must not undo a successfully posted comment.
    }
  }
  return result;
});

exports.recordShortVideoView = onCall(async (request) => {
  const uid = uidOf(request);
  const postId = required(request.data?.postId, 'postId', 150);
  const postRef = db.collection('videoPosts').doc(postId);
  const viewRef = postRef.collection('views').doc(uid);
  let counted = false;
  await db.runTransaction(async (tx) => {
    const [post, view] = await Promise.all([tx.get(postRef), tx.get(viewRef)]);
    if (!post.exists || post.data().status !== 'published' ||
        post.data().moderationStatus === 'review') {
      throw new HttpsError('not-found', 'Video bulunamadı.');
    }
    if (post.data().uid === uid || view.exists) return;
    tx.create(viewRef, { uid, createdAt: FieldValue.serverTimestamp() });
    tx.update(postRef, {
      viewCount: FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp(),
    });
    counted = true;
  });
  return { counted };
});

exports.reportShortVideo = onCall(async (request) => {
  const uid = uidOf(request);
  const postId = required(request.data?.postId, 'postId', 150);
  const reason = request.data?.reason;
  const allowedReasons = ['spam', 'harassment', 'nudity', 'violence', 'scam', 'other'];
  if (!allowedReasons.includes(reason)) {
    throw new HttpsError('invalid-argument', 'Geçersiz şikâyet nedeni.');
  }
  await enforceSocialRateLimit(uid, 'video_report', 10, 24 * 60 * 60 * 1000);
  const postRef = db.collection('videoPosts').doc(postId);
  const reportRef = postRef.collection('reports').doc(uid);
  let reportCount = 0;
  await db.runTransaction(async (tx) => {
    const [post, existing] = await Promise.all([
      tx.get(postRef),
      tx.get(reportRef),
    ]);
    if (!post.exists || post.data().status !== 'published') {
      throw new HttpsError('not-found', 'Video bulunamadı.');
    }
    if (post.data().uid === uid) {
      throw new HttpsError('failed-precondition', 'Kendi videonu şikâyet edemezsin.');
    }
    if (existing.exists) {
      throw new HttpsError('already-exists', 'Bu videoyu zaten şikâyet ettin.');
    }
    tx.create(reportRef, {
      reporterUid: uid,
      reason,
      createdAt: FieldValue.serverTimestamp(),
      status: 'pending',
    });
    reportCount = Number(post.data().reportCount || 0) + 1;
    const update = {
      reportCount,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (reportCount >= 5) {
      update.moderationStatus = 'review';
      update.status = 'review';
      update.reviewQueuedAt = FieldValue.serverTimestamp();
    }
    tx.update(postRef, update);
  });
  return { reported: true, reportCount };
});

exports.publishSocialStory = onCall(async (request) => {
  const uid = uidOf(request);
  const data = request.data || {};
  const storyId = required(data.storyId, 'storyId', 150);
  const mediaUrl = required(data.mediaUrl, 'mediaUrl', 2048);
  const mediaType = data.mediaType;
  if (!['image', 'video'].includes(mediaType) ||
      !ownedStorageUrl(mediaUrl, 'socialStories', uid, storyId)) {
    throw new HttpsError('permission-denied', 'Hikâye medyası kendi hesabına yüklenmelidir.');
  }
  await enforceSocialRateLimit(uid, 'story_publish', 20, 24 * 60 * 60 * 1000);
  const profile = await user(uid).get();
  if (!profile.exists) throw new HttpsError('failed-precondition', 'Complete your profile first.');
  const p = profile.data() || {};
  const ref = db.collection('socialStories').doc(storyId);
  const now = Date.now();
  await ref.create({
    uid,
    authorName: p.displayName || p.name || 'ALPHA kullanıcısı',
    username: p.username || '',
    avatarUrl: p.profileImageUrl || p.photoUrl || '',
    mediaUrl,
    mediaType,
    caption: '',
    viewCount: 0,
    createdAt: FieldValue.serverTimestamp(),
    expiresAt: Timestamp.fromMillis(now + 24 * 60 * 60 * 1000),
  });
  try {
    await notifyFollowers(uid, {
      type: 'socialStory',
      title: 'Yeni hikâye',
      body: (p.displayName || p.username || 'Bir kullanıcı') + ' yeni bir hikâye paylaştı.',
      data: { storyId, type: 'socialStory' },
    });
  } catch (_) {
    // Story creation must remain successful when push delivery is unavailable.
  }
  return { storyId, expiresInHours: 24 };
});

exports.recordSocialStoryView = onCall(async (request) => {
  const uid = uidOf(request);
  const storyId = required(request.data?.storyId, 'storyId', 150);
  const storyRef = db.collection('socialStories').doc(storyId);
  const viewRef = storyRef.collection('views').doc(uid);
  let counted = false;
  await db.runTransaction(async (tx) => {
    const [story, view] = await Promise.all([tx.get(storyRef), tx.get(viewRef)]);
    if (!story.exists || !story.data().expiresAt ||
        story.data().expiresAt.toMillis() <= Date.now()) {
      throw new HttpsError('not-found', 'Hikâye artık mevcut değil.');
    }
    if (view.exists) return;
    tx.create(viewRef, { uid, createdAt: FieldValue.serverTimestamp() });
    tx.update(storyRef, {
      viewCount: FieldValue.increment(1),
    });
    counted = true;
  });
  return { counted };
});
