import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/friends/view/pages/direct_friend_chat_page.dart';
import 'package:resonate/features/friends/view/pages/friends_page.dart';

class DirectMessagesPage extends ConsumerWidget {
  const DirectMessagesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(requireUserProvider).uid;
    final firestore = ref.watch(firestoreProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mesajlar'),
        actions: [
          IconButton(
            tooltip: 'Arkadaşlar',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const FriendsPage()),
            ),
            icon: const Icon(Icons.people_alt_rounded),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: firestore.collection('friendRequests').where('users', arrayContains: uid).where('status', isEqualTo: 'accepted').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Center(child: Text('Sohbetler yüklenemedi.'));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final friendships = snapshot.data!.docs;
          if (friendships.isEmpty) return Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.forum_outlined, size: 52, color: theme.colorScheme.primary), const SizedBox(height: 12), Text('Henüz sohbetin yok', style: theme.textTheme.titleMedium), const SizedBox(height: 6), const Text('Arkadaşlarınla mesajlaşmaya başladığında sohbetlerin burada görünecek.', textAlign: TextAlign.center)])));
          return ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: friendships.length,
            separatorBuilder: (_, _) => const Divider(height: 1, indent: 76),
            itemBuilder: (context, index) {
              final friendship = friendships[index];
              final data = friendship.data();
              final sender = data['senderId'] == uid;
              final friendUid = sender ? data['recieverId'] as String? : data['senderId'] as String?;
              final friendName = (sender ? data['recieverName'] : data['senderName']) as String? ?? 'Arkadaş';
              final photoUrl = (sender ? data['recieverProfileImgUrl'] : data['senderProfileImgUrl']) as String? ?? '';
              if (friendUid == null || friendUid.isEmpty) return const ListTile(title: Text('Kullanıcı bilgisi bulunamadı'));
              return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: firestore.collection('friendChats').doc(friendship.id).snapshots(),
                builder: (context, chatSnapshot) {
                  final chat = chatSnapshot.data?.data() ?? const <String, dynamic>{};
                  final lastMessage = chat['lastMessage'] as String? ?? 'Sohbeti başlat';
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
                    leading: CircleAvatar(radius: 25, backgroundImage: photoUrl.isEmpty ? null : NetworkImage(photoUrl), child: photoUrl.isEmpty ? const Icon(Icons.person_rounded) : null),
                    title: Text(friendName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(lastMessage, maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DirectFriendChatPage(friendUid: friendUid, friendName: friendName, friendPhotoUrl: photoUrl))),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
