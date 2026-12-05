import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resonate/features/achievements/data/repositories/achievements_repository.dart';
import 'package:resonate/features/achievements/model/achievement_badge.dart';
import 'package:resonate/features/achievements/model/badge_category.dart';
import 'package:resonate/features/achievements/model/user_stats.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late List<Map<String, dynamic>> calls;
  late AchievementsRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    calls = [];
    repo = AchievementsRepository(
      firestore: firestore,
      recordActivity: (payload) async {
        calls.add(payload);
        return {
          'stats': {'roomsHosted': 2, 'badges': ['welcomer']},
          'newBadges': ['welcomer'],
        };
      },
    );
  });

  test('loads stats from the signed-in user Firestore subcollection', () async {
    await firestore.collection('users').doc('u1')
        .collection('stats').doc('summary').set({
      'roomsHosted': 3,
      'roomsModerated': 1,
      'interactions': 42,
      'activeDays': 7,
      'currentStreak': 2,
      'longestStreak': 5,
      'badges': ['host-1'],
      'displayedBadges': ['host-1'],
      'avatarBadge': 'host-1',
    });

    final stats = await repo.loadStats('u1');
    expect(stats.roomsHosted, 3);
    expect(stats.interactions, 42);
    expect(stats.longestStreak, 5);
    expect(stats.badges, ['host-1']);
    expect(stats.avatarBadge, 'host-1');
  });

  test('returns empty stats when the user has no stats document', () async {
    expect(await repo.loadStats('ghost'), UserStats.empty);
  });

  test('loads Firestore catalogue and drops malformed badges', () async {
    await firestore.collection('achievementCatalogue').doc('host-1').set({
      'category': 'hosting',
      'metric': 'roomsHosted',
      'threshold': 5,
      'tier': 2,
    });
    await firestore.collection('achievementCatalogue').doc('broken').set({
      'category': 'not-a-category',
      'metric': 'roomsHosted',
      'threshold': 'five',
    });

    final badges = await repo.loadCatalogue();
    expect(badges, hasLength(1));
    expect(badges.single.id, 'host-1');
    expect(badges.single.category, BadgeCategory.hosting);
    expect(badges.single.metric, BadgeMetric.roomsHosted);
    expect(badges.single.threshold, 5);
    expect(badges.single.tier, 2);
  });

  test('uses bundled catalogue when Firestore catalogue is empty', () async {
    expect(await repo.loadCatalogue(), kDefaultBadges);
  });

  test('activity uses the Firebase callable and parses its response', () async {
    final result = await repo.recordActivity(interactions: 3);
    expect(calls, [{'action': 'activity', 'interactions': 3}]);
    expect(result.stats.roomsHosted, 2);
    expect(result.newBadges, ['welcomer']);
  });

  test('omits non-positive interaction counts', () async {
    await repo.recordActivity();
    expect(calls.single, {'action': 'activity'});
  });

  test('room credit uses Firebase callable', () async {
    await repo.recordRoomCredit('room-9');
    expect(calls.single, {'action': 'roomCredit', 'roomId': 'room-9'});
  });

  test('showcase changes use Firebase callable', () async {
    await repo.setShowcase(
      displayedBadges: ['host-1', 'mod-1'],
      avatarBadge: null,
    );
    expect(calls.single, {
      'action': 'display',
      'displayedBadges': ['host-1', 'mod-1'],
      'avatarBadge': null,
    });
  });

  test('malformed callable response safely returns empty defaults', () async {
    final malformed = AchievementsRepository(
      firestore: firestore,
      recordActivity: (_) async => {
        'stats': 'not-a-map',
        'newBadges': ['earned', 7, null],
      },
    );
    final result = await malformed.recordActivity();
    expect(result.stats, UserStats.empty);
    expect(result.newBadges, ['earned']);
  });
}
