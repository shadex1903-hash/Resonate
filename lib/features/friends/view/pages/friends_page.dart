import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/features/activity_status/view/widgets/activity_dot.dart';
import 'package:resonate/features/friends/model/friends_model.dart';
import 'package:resonate/features/friends/model/start_call_outcome.dart';
import 'package:resonate/features/auth/data/current_user.dart';
import 'package:resonate/features/friends/view/pages/direct_friend_chat_page.dart';
import 'package:resonate/features/friends/view/pages/direct_messages_page.dart';
import 'package:resonate/features/friends/view/widgets/friend_list_tile.dart';
import 'package:resonate/features/friends/view/widgets/friends_empty_view.dart';
import 'package:resonate/features/friends/viewmodel/friends_list_notifier.dart';
import 'package:resonate/l10n/app_localizations.dart';
import 'package:resonate/shared/widgets/snackbar.dart';
import 'package:resonate/utils/enums/log_type.dart';

Stream<QuerySnapshot<Map<String, dynamic>>>? _pinnedFriendsStream(String uid) {
  try {
    return FirebaseFirestore.instance
        .collection('users').doc(uid)
        .collection('pinnedFriends').snapshots();
  } catch (_) {
    return null;
  }
}

class FriendsPage extends ConsumerStatefulWidget {
  const FriendsPage({super.key});

  @override
  ConsumerState<FriendsPage> createState() => _FriendsPageState();
}

class _FriendsPageState extends ConsumerState<FriendsPage> {
  final TextEditingController _searchController = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _otherUid(FriendsModel friend, String uid) =>
      friend.senderId == uid ? friend.recieverId : friend.senderId;

  String _otherName(FriendsModel friend, String uid) =>
      friend.senderId == uid ? friend.recieverName : friend.senderName;

  String _otherUsername(FriendsModel friend, String uid) =>
      friend.senderId == uid ? friend.recieverUsername : friend.senderUsername;

  Future<void> _togglePinned(String uid, String friendUid, bool pinned) async {
    final reference = FirebaseFirestore.instance
        .collection('users').doc(uid)
        .collection('pinnedFriends').doc(friendUid);
    try {
      if (pinned) {
        await reference.delete();
      } else {
        await reference.set({
          'friendUid': friendUid,
          'pinnedAt': FieldValue.serverTimestamp(),
        });
      }
    } catch (error) {
      if (mounted) {
        customSnackbar('Arkadaş sabitlenemedi', error.toString(), LogType.error);
      }
    }
  }

  Future<void> _call(
    WidgetRef ref,
    FriendsModel friend,
    AppLocalizations l10n,
  ) async {
    final notifier = ref.read(friendsListProvider.notifier);
    final otherName = notifier.otherNameOf(friend);
    final outcome = await notifier.startCall(friend);
    switch (outcome) {
      case StartCallStarted():
        break;
      case StartCallBlocked(:final status):
        customSnackbar(
          l10n.callBlocked,
          status.callBlockedMessage(l10n, otherName),
          LogType.info,
        );
      case StartCallFailed(:final message):
        customSnackbar(l10n.error, message, LogType.error);
    }
  }

  void _openChat(BuildContext context, WidgetRef ref, FriendsModel friend) {
    final uid = ref.read(requireUserProvider).uid;
    final isSender = friend.senderId == uid;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => DirectFriendChatPage(
        friendUid: isSender ? friend.recieverId : friend.senderId,
        friendName: isSender ? friend.recieverName : friend.senderName,
        friendPhotoUrl: isSender
            ? friend.recieverProfileImgUrl
            : friend.senderProfileImgUrl,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(friendsListProvider);
    final uid = ref.watch(requireUserProvider).uid;
    final pinnedStream = _pinnedFriendsStream(uid);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.friends),
        actions: [
          IconButton(
            tooltip: 'Mesajlar',
            icon: const Icon(Icons.mark_unread_chat_alt_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const DirectMessagesPage(),
              ),
            ),
          ),
        ],
      ),
      body: state.rows.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const FriendsEmptyView(isRequestsScreen: false),
        data: (friends) {
          if (friends.isEmpty) {
            return const FriendsEmptyView(isRequestsScreen: false);
          }
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: pinnedStream,
            builder: (context, pinnedSnapshot) {
              final pinnedIds = pinnedSnapshot.data?.docs
                      .map((doc) => doc.id).toSet() ??
                  <String>{};
              final filtered = friends.where((friend) {
                final name = _otherName(friend, uid).toLowerCase();
                final username = _otherUsername(friend, uid).toLowerCase();
                final friendUid = _otherUid(friend, uid).toLowerCase();
                final query = _search.trim().toLowerCase();
                return query.isEmpty ||
                    name.contains(query) ||
                    username.contains(query) ||
                    friendUid.contains(query);
              }).toList()
                ..sort((a, b) {
                  final aPinned = pinnedIds.contains(_otherUid(a, uid));
                  final bPinned = pinnedIds.contains(_otherUid(b, uid));
                  if (aPinned != bPinned) return aPinned ? -1 : 1;
                  return _otherName(a, uid).toLowerCase()
                      .compareTo(_otherName(b, uid).toLowerCase());
                });

              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: TextField(
                      controller: _searchController,
                      onChanged: (value) => setState(() => _search = value),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Arkadaş adı veya kullanıcı ID ara',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _search.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Aramayı temizle',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _search = '');
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  if (pinnedIds.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                      child: Row(
                        children: [
                          const Icon(Icons.push_pin_rounded, size: 15, color: Color(0xFFFFD36A)),
                          const SizedBox(width: 6),
                          Text(
                            'Sabitlenen arkadaşlar listenin üstünde',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              friends.isEmpty
                                  ? 'Henüz arkadaşın yok.'
                                  : 'Aramana uygun arkadaş bulunamadı.',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          )
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                              final friend = filtered[index];
                              final friendUid = _otherUid(friend, uid);
                              final isPinned = pinnedIds.contains(friendUid);
                              return Container(
                                margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    begin: Alignment.centerLeft,
                                    end: Alignment.centerRight,
                                    colors: [Color(0xFF171F43), Color(0xFF101633)],
                                  ),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: isPinned ? const Color(0xFFFFD36A) : const Color(0xFF293565),
                                    width: isPinned ? 1.2 : 0.8,
                                  ),
                                ),
                                child: FriendListTile(
                                  friendModel: friend,
                                  isRequest: false,
                                  isProcessing: state.isBusy(friend.docId),
                                  isPinned: isPinned,
                                  onTogglePin: () => _togglePinned(uid, friendUid, isPinned),
                                  onCall: () => _call(ref, friend, l10n),
                                  onMessage: () => _openChat(context, ref, friend),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
