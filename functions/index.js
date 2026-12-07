const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');

initializeApp();
const db = getFirestore();

const defaultBadges = [
  { badgeId: 'welcomer', category: 'hosting', metric: 'roomsHosted', threshold: 10, tier: 1 },
  { badgeId: 'icon', category: 'hosting', metric: 'roomsHosted', threshold: 25, tier: 2 },
  { badgeId: 'maestro', category: 'hosting', metric: 'roomsHosted', threshold: 50, tier: 3 },
  { badgeId: 'guard', category: 'moderation', metric: 'roomsModerated', threshold: 10, tier: 1 },
  { badgeId: 'sentinel', category: 'moderation', metric: 'roomsModerated', threshold: 25, tier: 2 },
  { badgeId: 'warden', category: 'moderation', metric: 'roomsModerated', threshold: 50, tier: 3 },
  { badgeId: 'echo', category: 'echo', metric: 'interactions', threshold: 50, tier: 1 },
  { badgeId: 'rhythm', category: 'rhythm', metric: 'longestStreak', threshold: 7, tier: 1 },
  { badgeId: 'core', category: 'core', metric: 'activeDays', threshold: 30, tier: 1 },
];

const dateKey = () => new Date().toISOString().slice(0, 10);
const dayDiff = (a, b) =>
  Math.round((Date.parse(b + 'T00:00:00Z') - Date.parse(a + 'T00:00:00Z')) / 86400000);

exports.recordAchievementActivity = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
  const uid = request.auth.uid;
  const payload = request.data || {};
  const action = payload.action;
  if (!['activity', 'roomCredit', 'display'].includes(action)) {
    throw new HttpsError('invalid-argument', 'Unknown achievement action.');
  }

  const catalogueSnapshot = await db.collection('achievementCatalogue').get();
  const catalogue = catalogueSnapshot.empty
    ? defaultBadges
    : catalogueSnapshot.docs.map((doc) => ({ badgeId: doc.id, ...doc.data() }));
  const statsRef = db.collection('users').doc(uid).collection('stats').doc('summary');
  const today = dateKey();

  return db.runTransaction(async (tx) => {
    const statsDoc = await tx.get(statsRef);
    const old = statsDoc.data() || {};
    let next = {
      roomsHosted: Number(old.roomsHosted || 0),
      roomsModerated: Number(old.roomsModerated || 0),
      interactions: Number(old.interactions || 0),
      activeDays: Number(old.activeDays || 0),
      currentStreak: Number(old.currentStreak || 0),
      longestStreak: Number(old.longestStreak || 0),
      badges: Array.isArray(old.badges) ? old.badges : [],
      displayedBadges: Array.isArray(old.displayedBadges) ? old.displayedBadges : [],
      avatarBadge: old.avatarBadge || null,
      lastActiveDate: old.lastActiveDate || null,
    };

    if (action === 'activity') {
      const interactions = Number(payload.interactions || 0);
      if (!Number.isInteger(interactions) || interactions < 0 || interactions > 1000) {
        throw new HttpsError('invalid-argument', 'Invalid interaction count.');
      }
      next.interactions += interactions;
      if (next.lastActiveDate !== today) {
        next.currentStreak = next.lastActiveDate && dayDiff(next.lastActiveDate, today) === 1
          ? next.currentStreak + 1 : 1;
        next.activeDays += 1;
        next.longestStreak = Math.max(next.longestStreak, next.currentStreak);
        next.lastActiveDate = today;
      }
    } else if (action === 'roomCredit') {
      const roomId = payload.roomId;
      if (typeof roomId !== 'string' || !roomId || roomId.length > 150) {
        throw new HttpsError('invalid-argument', 'Invalid room id.');
      }
      const roomRef = db.collection('rooms').doc(roomId);
      const creditRef = db.collection('users').doc(uid).collection('roomCredits').doc(roomId);
      const [roomDoc, creditDoc] = await Promise.all([tx.get(roomRef), tx.get(creditRef)]);
      if (!roomDoc.exists || roomDoc.data().ownerUid !== uid) {
        throw new HttpsError('permission-denied', 'Only the room owner can receive this credit.');
      }
      if (!creditDoc.exists) {
        next.roomsHosted += 1;
        tx.set(creditRef, { roomId, creditedAt: FieldValue.serverTimestamp() });
      }
    } else {
      const displayed = payload.displayedBadges;
      const avatar = payload.avatarBadge ?? null;
      if (!Array.isArray(displayed) || displayed.length > 3 ||
          displayed.some((id) => typeof id !== 'string') ||
          (avatar !== null && typeof avatar !== 'string')) {
        throw new HttpsError('invalid-argument', 'Invalid badge showcase.');
      }
      if (displayed.some((id) => !next.badges.includes(id)) ||
          (avatar !== null && !next.badges.includes(avatar))) {
        throw new HttpsError('permission-denied', 'You have not earned that badge.');
      }
      next.displayedBadges = [...new Set(displayed)];
      next.avatarBadge = avatar;
    }

    const newlyEarned = catalogue
      .filter((badge) => Number(next[badge.metric] || 0) >= Number(badge.threshold))
      .map((badge) => badge.badgeId)
      .filter((id) => !next.badges.includes(id));
    next.badges = [...next.badges, ...newlyEarned];
    next.updatedAt = FieldValue.serverTimestamp();
    tx.set(statsRef, next, { merge: true });
    delete next.lastActiveDate;
    return { stats: next, newBadges: newlyEarned };
  });
});


// LiveKit credentials are Firebase secrets and never ship in the Android app.
const { defineSecret } = require('firebase-functions/params');
const { RoomServiceClient, AccessToken, VideoGrant } = require('livekit-server-sdk');
const crypto = require('node:crypto');
const livekitUrlSecret = defineSecret('LIVEKIT_URL');
const livekitApiKeySecret = defineSecret('LIVEKIT_API_KEY');
const livekitApiSecretSecret = defineSecret('LIVEKIT_API_SECRET');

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
  const token = new AccessToken(apiKey, apiSecret, {
    identity: uid,
    ttl: '2h',
  });
  token.addGrant(new VideoGrant({
    roomJoin: true,
    room: roomName,
    canPublish,
    canSubscribe: true,
    canPublishData: true,
  }));
  return {
    livekit_socket_url: socketUrl,
    access_token: await token.toJwt(),
  };
}

exports.createLiveKitRoom = onCall({
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
  const uid = request.auth.uid;
  const {
    name, description = '', tags = [], capacity = 4,
    roomType = 'standard', category = 'Sohbet',
    videoChat = false, roomColor = '6B35F5',
  } = request.data || {};
  const allowedCapacity = roomType === 'private' ? [4, 6, 8, 10, 12] : [3, 4, 100];
  if (typeof name !== 'string' || !name.trim() || name.length > 80 ||
      typeof description !== 'string' || description.length > 500 ||
      !Array.isArray(tags) || tags.length > 10 ||
      !allowedCapacity.includes(capacity) ||
      !['standard', 'private'].includes(roomType) ||
      typeof category !== 'string' || category.length > 40 ||
      typeof videoChat !== 'boolean' ||
      typeof roomColor !== 'string' || !/^[0-9A-Fa-f]{6}$/.test(roomColor)) {
    throw new HttpsError('invalid-argument', 'Invalid room details.');
  }

  const profileRef = db.collection('users').doc(uid);
  const roomName = `alpha_${crypto.randomUUID().replaceAll('-', '').slice(0, 24)}`;
  const { roomService } = livekitClients();
  await roomService.createRoom({
    name: roomName,
    emptyTimeout: 5 * 60,
    // LiveKit's hard ceiling is deliberately above the app-level seat count.
    // Firestore callable transactions enforce the owner's adjustable capacity.
    maxParticipants: 12,
  });

  const roomRef = db.collection('rooms').doc(roomName);
  try {
    await db.runTransaction(async (tx) => {
      const profileSnapshot = await tx.get(profileRef);
      if (!profileSnapshot.exists) {
        throw new HttpsError('failed-precondition', 'Kullanıcı profili bulunamadı.');
      }
      const profileData = profileSnapshot.data() || {};
      const plus = profileData.plusActive === true &&
        profileData.plusExpiresAt?.toMillis?.() > Date.now();
      const fee = roomType === 'private' ? (plus ? 15 : 25) : 0;
      const goldBalance = Number(profileData.goldBalance || 0);
      if (!Number.isSafeInteger(goldBalance) || goldBalance < fee) {
        throw new HttpsError('failed-precondition',
          fee > 0 ? `Özel oda oluşturmak için ${fee} Altın gerekiyor.` : 'Yetersiz Altın.');
      }
      if (fee > 0) {
        tx.update(profileRef, {
          goldBalance: goldBalance - fee,
          updatedAt: FieldValue.serverTimestamp(),
        });
        tx.create(db.collection('goldTransactions').doc(), {
          uid,
          type: 'private_room_creation',
          amount: -fee,
          balanceAfter: goldBalance - fee,
          roomId: roomName,
          roomName: name.trim(),
          createdAt: FieldValue.serverTimestamp(),
        });
      }
      const hostSeconds = plus ? 500 : 300;
      const hostExpiresAt = Timestamp.fromMillis(Date.now() + hostSeconds * 1000);
      tx.create(roomRef, {
        name: name.trim(),
        description: description.trim(),
        ownerUid: uid,
        capacity,
        participantCount: 1,
        isPrivate: roomType === 'private',
        roomType,
        category: category.trim(),
        videoChat,
        roomColor,
        isSystemRoom: false,
        isLocked: false,
        expiryMode: 'kick',
        hostExpiresAt,
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
        status: 'live',
        tags: tags.filter((tag) => typeof tag === 'string').slice(0, 10),
        reportedUsers: [],
      });
      tx.create(roomRef.collection('participants').doc(uid), {
        uid,
        isAdmin: true,
        isModerator: true,
        isSpeaker: true,
        isMicOn: false,
        hasRequestedToBeSpeaker: false,
        cameraAllowed: true,
        cameraEnabled: false,
        timeRemainingSeconds: hostSeconds,
        speakerExpiresAt: hostExpiresAt,
        joinedAt: FieldValue.serverTimestamp(),
      });
    });
    const token = await createParticipantToken({ roomName, uid });
    return { livekit_room: { name: roomName }, ...token, myDocId: uid };
  } catch (error) {
    try {
      const members = await roomRef.collection('participants').get();
      const cleanup = db.batch();
      members.docs.forEach((doc) => cleanup.delete(doc.ref));
      cleanup.delete(roomRef);
      await cleanup.commit();
    } catch (_) {}
    try { await roomService.deleteRoom(roomName); } catch (_) {}
    throw new HttpsError('internal', 'Could not create the room.', { cause: String(error) });
  }
});


exports.ensureAlphaRooms = onCall({
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
  const { roomService } = livekitClients();
  const definitions = [
    { id: 'alpha_public_1', name: 'Ortaya Karışık', capacity: 4, color: '5B2DA8' },
    { id: 'alpha_public_2', name: 'Yeni İnsanlar', capacity: 4, color: 'E91E63' },
    { id: 'alpha_public_3', name: 'Serbest Sohbet', capacity: 6, color: 'F59E0B' },
  ];
  for (const definition of definitions) {
    const roomRef = db.collection('rooms').doc(definition.id);
    const existing = await roomRef.get();
    const listed = await roomService.listRooms([definition.id]);
    if (!listed.length) {
      await roomService.createRoom({
        name: definition.id,
        emptyTimeout: 60 * 60 * 24 * 365,
        maxParticipants: definition.capacity,
      });
      // A missing LiveKit room means any old Firestore seats are stale.
      const staleMembers = await roomRef.collection('participants').get();
      const cleanup = db.batch();
      staleMembers.docs.forEach((member) => cleanup.delete(member.ref));
      if (!staleMembers.empty) await cleanup.commit();
    }
    await roomRef.set({
      name: definition.name,
      description: 'Herkese açık, sürekli aktif ALPHA odası',
      ownerUid: '__alpha_system__',
      roomType: 'alpha',
      isSystemRoom: true,
      category: 'Sohbet',
      roomColor: definition.color,
      capacity: definition.capacity,
      participantCount: listed.length ? Number(existing.data()?.participantCount || 0) : 0,
      isPrivate: false,
      isLocked: false,
      expiryMode: 'kick',
      status: 'live',
      tags: ['ALPHA', 'Herkese Açık'],
      reportedUsers: [],
      createdAt: existing.data()?.createdAt || FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  }
  return { rooms: definitions.map(({ id, name, capacity }) => ({ id, name, capacity })) };
});

exports.joinLiveKitRoom = onCall({
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
  const uid = request.auth.uid;
  const { roomId } = request.data || {};
  if (typeof roomId !== 'string' || !roomId || roomId.length > 150) {
    throw new HttpsError('invalid-argument', 'Invalid room id.');
  }
  const roomRef = db.collection('rooms').doc(roomId);
  await db.runTransaction(async (tx) => {
    const memberRef = roomRef.collection('participants').doc(uid);
    const profileRef = db.collection('users').doc(uid);
    const [room, member, profile] = await Promise.all([
      tx.get(roomRef), tx.get(memberRef), tx.get(profileRef),
    ]);
    if (!room.exists || room.data().status !== 'live') {
      throw new HttpsError('not-found', 'Room is not available.');
    }
    if (member.exists) return;
    const kicked = await tx.get(roomRef.collection('kickedUsers').doc(uid));
    if (kicked.exists) {
      throw new HttpsError('permission-denied', 'You have been removed from this room.');
    }
    if (room.data().isLocked === true && room.data().ownerUid !== uid) {
      throw new HttpsError('permission-denied', 'This room is locked.');
    }
    const data = room.data();
    const count = Number(data.participantCount || 0);
    const capacity = Number(data.capacity || 4);
    if (count >= capacity) throw new HttpsError('resource-exhausted', 'Room is full.');
    const isAlphaRoom = data.roomType === 'alpha' || data.isSystemRoom === true;
    const plus = profile.exists && profile.data().plusActive === true &&
      profile.data().plusExpiresAt?.toMillis?.() > Date.now();
    const speakerSeconds = plus ? 500 : 300;
    const speakerExpiresAt = isAlphaRoom
      ? Timestamp.fromMillis(Date.now() + speakerSeconds * 1000)
      : null;
    tx.create(memberRef, {
      uid,
      isAdmin: false,
      isModerator: false,
      isSpeaker: isAlphaRoom,
      isMicOn: false,
      hasRequestedToBeSpeaker: false,
      ...(isAlphaRoom ? {
        timeRemainingSeconds: speakerSeconds,
        speakerExpiresAt,
      } : {}),
      joinedAt: FieldValue.serverTimestamp(),
    });
    tx.update(roomRef, {
      participantCount: count + 1,
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
  try {
    const token = await createParticipantToken({ roomName: roomId, uid });
    return { ...token, myDocId: uid };
  } catch (error) {
    // Do not leave a Firestore seat reserved if LiveKit token issuance fails.
    await db.runTransaction(async (tx) => {
      const room = await tx.get(roomRef);
      const memberRef = roomRef.collection('participants').doc(uid);
      const member = await tx.get(memberRef);
      if (!room.exists || !member.exists) return;
      const count = Number(room.data().participantCount || 0);
      const permanentAlpha = room.data().roomType === 'alpha' || room.data().isSystemRoom === true;
      tx.delete(memberRef);
      tx.update(roomRef, {
        participantCount: permanentAlpha
          ? Math.max(0, count - 1)
          : Math.max(1, count - 1),
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
    throw new HttpsError('internal', 'Could not issue a room token.', { cause: String(error) });
  }
});


exports.updateRoomCapacity = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
  const uid = request.auth.uid;
  const { roomId, capacity } = request.data || {};
  if (typeof roomId !== 'string' || !roomId || roomId.length > 150 ||
      !Number.isInteger(capacity) || capacity < 2 || capacity > 12) {
    throw new HttpsError('invalid-argument', 'Invalid room capacity.');
  }

  const roomRef = db.collection('rooms').doc(roomId);
  await db.runTransaction(async (tx) => {
    const room = await tx.get(roomRef);
    if (!room.exists || room.data().status !== 'live') {
      throw new HttpsError('not-found', 'Room is not available.');
    }
    const data = room.data();
    if (data.ownerUid !== uid) {
      throw new HttpsError('permission-denied', 'Only the room creator can change capacity.');
    }
    if (data.roomType !== 'private' || data.isSystemRoom === true) {
      throw new HttpsError('failed-precondition', 'Only private room creators can change capacity.');
    }
    const count = Number(data.participantCount || 0);
    if (capacity < count) {
      throw new HttpsError('failed-precondition', 'Capacity cannot be lower than current occupancy.');
    }
    tx.update(roomRef, {
      capacity,
      updatedAt: FieldValue.serverTimestamp(),
    });
  });

  // LiveKit rooms are created with a hard ceiling of 12. The transactional
  // Firestore capacity above is the authoritative limit checked by joinLiveKitRoom.


  return { roomId, capacity };
});

exports.setRoomParticipantCameraPermission = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
  const actorUid = request.auth.uid;
  const { roomId, targetUid, allowed } = request.data || {};
  if (typeof roomId !== 'string' || !roomId || roomId.length > 150 ||
      typeof targetUid !== 'string' || !targetUid || targetUid.length > 128 ||
      typeof allowed !== 'boolean') {
    throw new HttpsError('invalid-argument', 'Geçersiz kamera izni isteği.');
  }
  const roomRef = db.collection('rooms').doc(roomId);
  const actorRef = roomRef.collection('participants').doc(actorUid);
  const targetRef = roomRef.collection('participants').doc(targetUid);
  await db.runTransaction(async (tx) => {
    const [room, actor, target] = await Promise.all([
      tx.get(roomRef), tx.get(actorRef), tx.get(targetRef),
    ]);
    if (!room.exists || room.data().status !== 'live' || !actor.exists || !target.exists) {
      throw new HttpsError('not-found', 'Oda veya katılımcı bulunamadı.');
    }
    const roomData = room.data();
    const actorData = actor.data();
    const targetData = target.data();
    const isOwner = roomData.ownerUid === actorUid;
    const isModerator = actorData.isModerator === true || actorData.isAdmin === true;
    if (!isOwner && !isModerator) {
      throw new HttpsError('permission-denied', 'Kamera iznini yalnızca oda sahibi veya moderatör verebilir.');
    }
    if (targetUid === actorUid && (!isOwner || !allowed)) {
      throw new HttpsError('permission-denied', 'Yalnızca oda sahibi kendi kamera iznini açabilir.');
    }
    if (!isOwner && (targetData.isAdmin === true || targetData.isModerator === true)) {
      throw new HttpsError('permission-denied', 'Moderatörler diğer moderatörlerin kamera izinlerini değiştiremez.');
    }
    tx.update(targetRef, {
      cameraAllowed: allowed,
      ...(allowed ? {} : { cameraEnabled: false }),
      cameraPermissionUpdatedAt: FieldValue.serverTimestamp(),
    });
  });
  return { roomId, targetUid, allowed };
});

exports.updatePrivateRoomSettings = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
  const uid = request.auth.uid;
  const { roomId, name, description = '', roomColor, videoChat } = request.data || {};
  if (typeof roomId !== 'string' || !roomId || roomId.length > 150 ||
      typeof name !== 'string' || !name.trim() || name.trim().length > 50 ||
      typeof description !== 'string' || description.length > 240 ||
      typeof roomColor !== 'string' || !/^[0-9A-Fa-f]{6}$/.test(roomColor) ||
      typeof videoChat !== 'boolean') {
    throw new HttpsError('invalid-argument', 'Geçersiz özel oda ayarları.');
  }
  const roomRef = db.collection('rooms').doc(roomId);
  await db.runTransaction(async (tx) => {
    const room = await tx.get(roomRef);
    if (!room.exists || room.data().status !== 'live' ||
        room.data().roomType !== 'private' || room.data().isSystemRoom === true) {
      throw new HttpsError('not-found', 'Aktif özel oda bulunamadı.');
    }
    if (room.data().ownerUid !== uid) {
      throw new HttpsError('permission-denied', 'Oda ayarlarını yalnızca oda sahibi değiştirebilir.');
    }
    const participants = !videoChat
      ? await tx.get(roomRef.collection('participants'))
      : null;
    tx.update(roomRef, {
      name: name.trim(),
      description: description.trim(),
      roomColor: roomColor.toUpperCase(),
      videoChat,
      updatedAt: FieldValue.serverTimestamp(),
    });
    if (participants) {
      participants.docs.forEach((participant) => {
        if (participant.data().cameraEnabled === true) {
          tx.update(participant.ref, {
            cameraEnabled: false,
            cameraUpdatedAt: FieldValue.serverTimestamp(),
          });
        }
      });
    }
  });
  return { updated: true };
});

exports.boostPrivateRoom = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
  const uid = request.auth.uid;
  const roomId = request.data?.roomId;
  if (typeof roomId !== 'string' || !roomId || roomId.length > 150) {
    throw new HttpsError('invalid-argument', 'Geçersiz oda kimliği.');
  }
  const roomRef = db.collection('rooms').doc(roomId);
  const profileRef = db.collection('users').doc(uid);
  const ledgerRef = db.collection('crystalTransactions').doc();
  const cost = 10;
  let boostUntil;
  await db.runTransaction(async (tx) => {
    const [room, profile] = await Promise.all([tx.get(roomRef), tx.get(profileRef)]);
    if (!room.exists || room.data().status !== 'live' ||
        room.data().roomType !== 'private' || room.data().isSystemRoom === true) {
      throw new HttpsError('not-found', 'Aktif özel oda bulunamadı.');
    }
    if (room.data().ownerUid !== uid) {
      throw new HttpsError('permission-denied', 'Odayı yalnızca sahibi öne çıkarabilir.');
    }
    if (!profile.exists) throw new HttpsError('failed-precondition', 'Kullanıcı profili bulunamadı.');
    const balance = Number(profile.data().crystalBalance || 0);
    if (!Number.isSafeInteger(balance) || balance < cost) {
      throw new HttpsError('failed-precondition', 'Odayı öne çıkarmak için 10 Kristal gerekiyor.');
    }
    const now = Date.now();
    const oldExpiry = room.data().boostExpiresAt?.toMillis?.() || 0;
    boostUntil = Timestamp.fromMillis(Math.max(now, oldExpiry) + 24 * 60 * 60 * 1000);
    tx.update(profileRef, {
      crystalBalance: balance - cost,
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.update(roomRef, {
      boostCount: Number(room.data().boostCount || 0) + 1,
      boostExpiresAt: boostUntil,
      boostedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.create(ledgerRef, {
      uid, roomId, type: 'private_room_boost', amount: -cost,
      balanceAfter: balance - cost, createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { boosted: true, crystalsSpent: cost, boostExpiresAt: boostUntil.toMillis() };
});



exports.deleteLiveKitRoom = onCall({
  secrets: [livekitUrlSecret, livekitApiKeySecret, livekitApiSecretSecret],
}, async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in required.');
  const uid = request.auth.uid;
  const { roomId } = request.data || {};
  if (typeof roomId !== 'string' || !roomId || roomId.length > 150) {
    throw new HttpsError('invalid-argument', 'Invalid room id.');
  }
  const roomRef = db.collection('rooms').doc(roomId);
  const room = await roomRef.get();
  if (!room.exists) return { deleted: true };
  if (room.data().ownerUid !== uid) {
    throw new HttpsError('permission-denied', 'Only the room owner can end it.');
  }
  const { roomService } = livekitClients();
  await roomService.deleteRoom(roomId);
  const participants = await roomRef.collection('participants').get();
  const batch = db.batch();
  participants.docs.forEach((doc) => batch.delete(doc.ref));
  batch.delete(roomRef);
  await batch.commit();
  return { deleted: true };
});

// Firebase-first social, content, economy and membership endpoints.
Object.assign(exports, require('./social_backend'));


// Gold mini-games: all wagers, outcomes and payouts are server-authoritative.
exports.playGoldWheel = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Giriş yapmalısın.');
  const uid = request.auth.uid;
  const profileRef = db.collection('users').doc(uid);
  const transactionRef = db.collection('goldTransactions').doc();
  const { betColor, betAmount = 1 } = request.data || {};
  if (!Number.isInteger(betColor) || betColor < 0 || betColor > 8 ||
      !Number.isInteger(betAmount) || betAmount < 1 || betAmount > 100) {
    throw new HttpsError('invalid-argument', 'Renk ve bahis miktarı geçersiz.');
  }
  const multipliers = [10, 7, 7, 15, 6, 9, 8, 5, 3];
  const resultIndex = crypto.randomInt(0, multipliers.length);
  const multiplier = multipliers[resultIndex];
  const won = resultIndex === betColor;
  const rewardGold = won ? betAmount * multiplier : 0;
  const result = await db.runTransaction(async (tx) => {
    const profile = await tx.get(profileRef);
    if (!profile.exists) throw new HttpsError('failed-precondition', 'Kullanıcı profili bulunamadı.');
    const balance = Number(profile.data().goldBalance || 0);
    if (!Number.isSafeInteger(balance) || balance < betAmount) {
      throw new HttpsError('failed-precondition', 'Yetersiz Altın bakiyesi.');
    }
    const nextBalance = balance - betAmount + rewardGold;
    tx.update(profileRef, { goldBalance: nextBalance, updatedAt: FieldValue.serverTimestamp() });
    tx.create(transactionRef, {
      uid, type: 'gold_wheel', amount: rewardGold - betAmount,
      wager: betAmount, betColor, resultIndex, multiplier, won,
      balanceAfter: nextBalance, createdAt: FieldValue.serverTimestamp(),
    });
    return { rewardGold, multiplier, won, resultIndex, betAmount, balanceAfter: nextBalance };
  });
  return result;
});

exports.startGoldMinesGame = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Giriş yapmalısın.');
  const uid = request.auth.uid;
  const profileRef = db.collection('users').doc(uid);
  const sessionRef = db.collection('goldMinesGames').doc();
  const mines = [];
  while (mines.length < 2) {
    const cell = crypto.randomInt(0, 9);
    if (!mines.includes(cell)) mines.push(cell);
  }
  await db.runTransaction(async (tx) => {
    const profile = await tx.get(profileRef);
    if (!profile.exists) throw new HttpsError('failed-precondition', 'Kullanıcı profili bulunamadı.');
    const balance = Number(profile.data().goldBalance || 0);
    if (!Number.isSafeInteger(balance) || balance < 1) {
      throw new HttpsError('failed-precondition', 'Oyuna başlamak için en az 1 Altın gerekiyor.');
    }
    tx.update(profileRef, { goldBalance: balance - 1, updatedAt: FieldValue.serverTimestamp() });
    tx.create(sessionRef, {
      uid, mines, opened: [], status: 'active', wager: 1,
      createdAt: FieldValue.serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 15 * 60 * 1000),
    });
    tx.create(db.collection('goldTransactions').doc(), {
      uid, type: 'gold_mines_entry', amount: -1, balanceAfter: balance - 1,
      gameId: sessionRef.id, createdAt: FieldValue.serverTimestamp(),
    });
  });
  return { sessionId: sessionRef.id };
});

exports.revealGoldMinesCell = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Giriş yapmalısın.');
  const uid = request.auth.uid;
  const { sessionId, index } = request.data || {};
  if (typeof sessionId !== 'string' || !sessionId || !Number.isInteger(index) || index < 0 || index > 8) {
    throw new HttpsError('invalid-argument', 'Geçersiz oyun hamlesi.');
  }
  const sessionRef = db.collection('goldMinesGames').doc(sessionId);
  return db.runTransaction(async (tx) => {
    const session = await tx.get(sessionRef);
    if (!session.exists || session.data().uid !== uid) throw new HttpsError('not-found', 'Oyun bulunamadı.');
    const data = session.data();
    if (data.status !== 'active' || data.expiresAt?.toMillis?.() < Date.now()) {
      throw new HttpsError('failed-precondition', 'Bu oyun artık aktif değil.');
    }
    const opened = Array.isArray(data.opened) ? data.opened : [];
    if (opened.includes(index)) throw new HttpsError('already-exists', 'Bu kutu zaten açıldı.');
    const lost = data.mines.includes(index);
    const nextOpened = [...opened, index];
    tx.update(sessionRef, {
      opened: nextOpened,
      status: lost ? 'lost' : (nextOpened.length === 7 ? 'won' : 'active'),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { lost, openedCount: nextOpened.length, finished: lost || nextOpened.length === 7 };
  });
});

exports.cashOutGoldMinesGame = onCall(async (request) => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Giriş yapmalısın.');
  const uid = request.auth.uid;
  const { sessionId } = request.data || {};
  if (typeof sessionId !== 'string' || !sessionId) throw new HttpsError('invalid-argument', 'Geçersiz oyun oturumu.');
  const sessionRef = db.collection('goldMinesGames').doc(sessionId);
  const profileRef = db.collection('users').doc(uid);
  const transactionRef = db.collection('goldTransactions').doc();
  const payouts = [0, 1, 1, 2, 3, 5, 8, 12];
  return db.runTransaction(async (tx) => {
    const [session, profile] = await Promise.all([tx.get(sessionRef), tx.get(profileRef)]);
    if (!session.exists || session.data().uid !== uid) throw new HttpsError('not-found', 'Oyun bulunamadı.');
    if (!profile.exists) throw new HttpsError('failed-precondition', 'Kullanıcı profili bulunamadı.');
    const data = session.data();
    if (data.status !== 'active' || data.expiresAt?.toMillis?.() < Date.now()) {
      throw new HttpsError('failed-precondition', 'Ödül tahsil edilemiyor.');
    }
    const openedCount = Array.isArray(data.opened) ? data.opened.length : 0;
    if (openedCount < 1 || openedCount > 7) throw new HttpsError('failed-precondition', 'Önce güvenli bir kutu açmalısın.');
    const rewardGold = payouts[openedCount] || 0;
    const balance = Number(profile.data().goldBalance || 0);
    const nextBalance = balance + rewardGold;
    tx.update(profileRef, { goldBalance: nextBalance, updatedAt: FieldValue.serverTimestamp() });
    tx.update(sessionRef, { status: 'cashed_out', rewardGold, updatedAt: FieldValue.serverTimestamp() });
    tx.create(transactionRef, {
      uid, type: 'gold_mines_payout', amount: rewardGold,
      balanceAfter: nextBalance, gameId: sessionId,
      createdAt: FieldValue.serverTimestamp(),
    });
    return { rewardGold, balanceAfter: nextBalance };
  });
});
