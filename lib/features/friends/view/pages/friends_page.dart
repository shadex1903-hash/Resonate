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

class FriendsPage extends ConsumerWidget {
  const FriendsPage({super.key});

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
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(friendsListProvider);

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
          return ListView.builder(
            itemCount: friends.length,
            itemBuilder: (context, index) {
              final friend = friends[index];
              return Container(
                margin: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                padding: const EdgeInsets.symmetric(vertical: 3),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xFF171F43), Color(0xFF101633)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: const Color(0xFF293565),
                    width: 0.8,
                  ),
                ),
                child: FriendListTile(
                  friendModel: friend,
                  isRequest: false,
                  isProcessing: state.isBusy(friend.docId),
                  onCall: () => _call(ref, friend, l10n),
                  onMessage: () => _openChat(context, ref, friend),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
