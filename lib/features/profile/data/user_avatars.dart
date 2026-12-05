import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/user_avatars.g.dart';

@riverpod
Future<String?> userAvatarUrl(Ref ref, String uid) async {
  if (uid.isEmpty) return null;
  try {
    final snapshot = await ref
        .read(firestoreProvider)
        .collection('users')
        .doc(uid)
        .get();
    final data = snapshot.data();
    return data?['profileImageUrl'] as String? ??
        data?['photoUrl'] as String?;
  } catch (_) {
    return null;
  }
}

String bestAvatarUrl(WidgetRef ref, {required String uid, required String stored}) {
  final live = ref.watch(userAvatarUrlProvider(uid)).value;
  return (live == null || live.isEmpty) ? stored : live;
}
