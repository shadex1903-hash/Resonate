import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/achievements/model/achievement_badge.dart';
import 'package:resonate/features/achievements/model/user_stats.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/achievements_repository.g.dart';

typedef ActivityResult = ({UserStats stats, List<String> newBadges});
typedef RecordActivity = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> payload,
);

@Riverpod(keepAlive: true)
AchievementsRepository achievementsRepository(Ref ref) =>
    AchievementsRepository(
      firestore: ref.watch(firestoreProvider),
      recordActivity: (payload) async {
        final callable = FirebaseFunctions.instance.httpsCallable(
          'recordAchievementActivity',
        );
        final result = await callable.call<Map<String, dynamic>>(payload);
        return result.data;
      },
    );

/// Achievement reads are Firestore-backed. Mutations that award evidence or
/// badges are callable-only so a modified client cannot mint achievements.
class AchievementsRepository {
  AchievementsRepository({
    required FirebaseFirestore firestore,
    required RecordActivity recordActivity,
  }) : _firestore = firestore,
       _recordActivity = recordActivity;

  final FirebaseFirestore _firestore;
  final RecordActivity _recordActivity;

  DocumentReference<Map<String, dynamic>> _statsRef(String uid) =>
      _firestore.collection('users').doc(uid).collection('stats').doc('summary');

  Future<UserStats> loadStats(String uid) async {
    try {
      final snapshot = await _statsRef(uid).get();
      return snapshot.exists
          ? UserStats.fromMap(snapshot.data() ?? const {})
          : UserStats.empty;
    } catch (_) {
      return UserStats.empty;
    }
  }

  Future<List<AchievementBadge>> loadCatalogue() async {
    try {
      final result = await _firestore
          .collection('achievementCatalogue')
          .orderBy('tier')
          .limit(100)
          .get();
      final badges = result.docs
          .map((doc) => AchievementBadge.fromMap({
                'badgeId': doc.id,
                ...doc.data(),
              }))
          .nonNulls
          .toList();
      return badges.isEmpty ? kDefaultBadges : badges;
    } catch (_) {
      return kDefaultBadges;
    }
  }

  Future<ActivityResult> recordActivity({int interactions = 0}) =>
      _record({
        'action': 'activity',
        if (interactions > 0) 'interactions': interactions,
      });

  Future<ActivityResult> recordRoomCredit(String roomId) =>
      _record({'action': 'roomCredit', 'roomId': roomId});

  Future<ActivityResult> setShowcase({
    required List<String> displayedBadges,
    required String? avatarBadge,
  }) =>
      _record({
        'action': 'display',
        'displayedBadges': displayedBadges,
        'avatarBadge': avatarBadge,
      });

  Future<ActivityResult> _record(Map<String, dynamic> payload) async {
    final response = await _recordActivity(payload);
    final stats = response['stats'];
    return (
      stats: stats is Map<String, dynamic>
          ? UserStats.fromMap(stats)
          : UserStats.empty,
      newBadges: (response['newBadges'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
    );
  }
}
