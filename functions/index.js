const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue } = require('firebase-admin/firestore');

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
