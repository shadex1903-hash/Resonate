import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/utils/enums/activity_status.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/activity_status_repository.g.dart';

@Riverpod(keepAlive: true)
ActivityStatusRepository activityStatusRepository(Ref ref) =>
    ActivityStatusRepository(firestore: ref.watch(firestoreProvider));

class ActivityStatusRepository {
  ActivityStatusRepository({required FirebaseFirestore firestore})
    : _firestore = firestore;

  final FirebaseFirestore _firestore;
  static const _pageSize = 30;

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  Future<ActivityStatus?> loadStatus(String uid) async {
    final user = await _users.doc(uid).get();
    return ActivityStatus.fromWire(user.data()?['activityStatus'] as String?);
  }

  Future<Map<String, ActivityStatus>> loadStatuses(Set<String> uids) async {
    if (uids.isEmpty) return const {};
    final ids = uids.toList();
    final statuses = <String, ActivityStatus>{};
    for (var i = 0; i < ids.length; i += _pageSize) {
      final end = i + _pageSize > ids.length ? ids.length : i + _pageSize;
      final chunk = ids.sublist(i, end);
      final result = await _users
          .where(FieldPath.documentId, whereIn: chunk)
          .get();
      for (final doc in result.docs) {
        final status = ActivityStatus.fromWire(
          doc.data()['activityStatus'] as String?,
        );
        if (status != null) statuses[doc.id] = status;
      }
    }
    return statuses;
  }

  Future<void> setStatus({
    required String uid,
    required ActivityStatus status,
  }) async {
    await _users.doc(uid).set({
      'uid': uid,
      'activityStatus': status.wire,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Stream<({String uid, ActivityStatus status})> activityStatusStream() async* {
    await for (final snapshot in _users.snapshots()) {
      for (final change in snapshot.docChanges) {
        if (change.type == DocumentChangeType.removed) continue;
        final data = change.doc.data();
        if (data == null) continue;
        final status = ActivityStatus.fromWire(
          data['activityStatus'] as String?,
        );
        if (status != null) {
          yield (uid: change.doc.id, status: status);
        }
      }
    }
  }
}
