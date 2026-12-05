import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/interests/model/interest.dart';
import 'package:resonate/shared/model/resonate_user.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/interests_repository.g.dart';

@Riverpod(keepAlive: true)
InterestsRepository interestsRepository(Ref ref) =>
    InterestsRepository(firestore: ref.watch(firestoreProvider));

class InterestsRepository {
  InterestsRepository({required FirebaseFirestore firestore})
      : _firestore = firestore;

  final FirebaseFirestore _firestore;
  static const int matchPageSize = 25;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  Future<List<Interest>> loadInterests(String uid) async {
    final snapshot = await _users.doc(uid).get();
    return Interest.fromWireList(snapshot.data()?['interests']);
  }

  Future<void> setInterests({
    required String uid,
    required List<Interest> interests,
  }) async {
    await _users.doc(uid).set({
      'interests': Interest.toWireList(interests),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<List<ResonateUser>> usersWithInterests(
    Set<Interest> interests, {
    String? excludeUid,
    int limit = matchPageSize,
  }) async {
    if (interests.isEmpty) return const [];
    final query = _users
        .where('interests', arrayContainsAny: Interest.toWireList(interests))
        .limit(limit);
    final result = await query.get();
    return result.docs
        .where((doc) => doc.id != excludeUid)
        .map((doc) => ResonateUser.fromRow(doc.data(), doc.id))
        .toList();
  }
}
