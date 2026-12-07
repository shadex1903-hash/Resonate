import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/auth/data/current_user.dart';

class DirectFriendChatPage extends ConsumerStatefulWidget {
  const DirectFriendChatPage({
    required this.friendUid,
    required this.friendName,
    required this.friendPhotoUrl,
    super.key,
  });

  final String friendUid;
  final String friendName;
  final String friendPhotoUrl;

  @override
  ConsumerState<DirectFriendChatPage> createState() => _DirectFriendChatPageState();
}

class _DirectFriendChatPageState extends ConsumerState<DirectFriendChatPage> {
  final TextEditingController _messageController = TextEditingController();
  String? _chatId;
  bool _preparing = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _prepareConversation());
  }

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _prepareConversation() async {
    try {
      final uid = ref.read(requireUserProvider).uid;
      if (uid == widget.friendUid) throw StateError('Kendinle mesajlaşamazsın.');
      final participants = [uid, widget.friendUid]..sort();
      final chatId = participants[0] + '_' + participants[1];
      final firestore = ref.read(firestoreProvider);
      final chatRef = firestore.collection('friendChats').doc(chatId);
      await firestore.runTransaction((transaction) async {
        final existing = await transaction.get(chatRef);
        if (!existing.exists) {
          transaction.set(chatRef, {
            'participants': participants,
            'createdAt': FieldValue.serverTimestamp(),
            'updatedAt': FieldValue.serverTimestamp(),
          });
        } else {
          final stored = (existing.data()?['participants'] as List<dynamic>? ?? []).cast<String>();
          if (!stored.toSet().containsAll(participants)) {
            throw StateError('Sohbet katılımcıları doğrulanamadı.');
          }
        }
      });
      if (!mounted) return;
      setState(() { _chatId = chatId; _preparing = false; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _preparing = false; _error = error.toString(); });
    }
  }

  Future<void> _openStickerPicker() async {
    const stickers = <String>[
      '😂', '😍', '🥰', '😘', '❤️', '🔥',
      '👏', '🎉', '🥳', '😎', '🤗', '😭',
      '🤣', '💯', '👍', '👎', '🙏', '✨',
      '🌹', '🎁', '💎', '🫶', '😴', '🤔',
    ];
    final sticker = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Çıkartmalar', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: stickers.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 6,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemBuilder: (context, index) => InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.pop(sheetContext, stickers[index]),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Center(child: Text(stickers[index], style: const TextStyle(fontSize: 27))),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (sticker == null || !mounted) return;
    _messageController.text = sticker;
    await _sendMessage();
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    final chatId = _chatId;
    if (text.isEmpty || chatId == null || _sending) return;
    if (text.length > 2000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mesaj en fazla 2000 karakter olabilir.')),
      );
      return;
    }
    setState(() => _sending = true);
    try {
      final uid = ref.read(requireUserProvider).uid;
      final firestore = ref.read(firestoreProvider);
      final chatRef = firestore.collection('friendChats').doc(chatId);
      final batch = firestore.batch();
      batch.set(chatRef.collection('messages').doc(), {
        'senderUid': uid,
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
      });
      batch.update(chatRef, {
        'lastMessage': text,
        'lastSenderUid': uid,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await batch.commit();
      _messageController.clear();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Mesaj gönderilemedi: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(requireUserProvider).uid;
    final theme = Theme.of(context);
    final chatId = _chatId;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Row(children: [
          CircleAvatar(
            radius: 18,
            backgroundImage: widget.friendPhotoUrl.isEmpty ? null : NetworkImage(widget.friendPhotoUrl),
            child: widget.friendPhotoUrl.isEmpty ? const Icon(Icons.person_rounded) : null,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(widget.friendName, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]),
      ),
      body: Column(children: [
        Expanded(
          child: _preparing
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          'Sohbet açılamadı. Arkadaşlığınızı ve bağlantınızı kontrol edin.\n$_error',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                      stream: ref.read(firestoreProvider)
                          .collection('friendChats').doc(chatId)
                          .collection('messages')
                          .orderBy('createdAt', descending: true)
                          .limit(100)
                          .snapshots(),
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return const Center(child: Text('Mesajlar yüklenemedi.'));
                        }
                        if (!snapshot.hasData) {
                          return const Center(child: CircularProgressIndicator());
                        }
                        final messages = snapshot.data!.docs;
                        if (messages.isEmpty) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Icon(Icons.chat_bubble_outline_rounded, size: 48, color: theme.colorScheme.primary),
                                const SizedBox(height: 12),
                                Text('Henüz mesaj yok', style: theme.textTheme.titleMedium),
                                const SizedBox(height: 6),
                                const Text('Sohbeti başlatmak için ilk mesajını gönder.', textAlign: TextAlign.center),
                              ]),
                            ),
                          );
                        }
                        return ListView.builder(
                          reverse: true,
                          padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
                          itemCount: messages.length,
                          itemBuilder: (context, index) {
                            final data = messages[index].data();
                            final mine = data['senderUid'] == uid;
                            return Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: mine ? theme.colorScheme.primary : theme.colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(18),
                                    topRight: const Radius.circular(18),
                                    bottomLeft: Radius.circular(mine ? 18 : 4),
                                    bottomRight: Radius.circular(mine ? 4 : 18),
                                  ),
                                ),
                                child: Text(
                                  data['text'] as String? ?? '',
                                  style: TextStyle(
                                    color: mine ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface,
                                                                        fontSize: (data['text'] as String? ?? '').runes.length <= 4 &&
                                            (data['text'] as String? ?? '').runes.every((rune) => rune > 0x2000)
                                        ? 34
                                        : 14,
                              ),
                            );
                          },
                        );
                      },
                    ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(children: [
              IconButton(
                tooltip: 'Çıkartma gönder',
                onPressed: _preparing || _error != null || _sending
                    ? null
                    : _openStickerPicker,
                icon: const Icon(Icons.emoji_emotions_outlined),
              ),
              Expanded(
                child: TextField(
                  controller: _messageController,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => _sendMessage(),
                  decoration: InputDecoration(
                    hintText: 'Mesaj yaz...',
                    counterText: '',
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _preparing || _error != null || _sending ? null : _sendMessage,
                icon: _sending
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_rounded),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
, unicode: true)
                                            .hasMatch(data['text'] as String? ?? '') &&
                                        (data['text'] as String? ?? '').runes.length <= 4
                                        ? 34
                                        : 14,
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(children: [
              IconButton(
                tooltip: 'Çıkartma gönder',
                onPressed: _preparing || _error != null || _sending
                    ? null
                    : _openStickerPicker,
                icon: const Icon(Icons.emoji_emotions_outlined),
              ),
              Expanded(
                child: TextField(
                  controller: _messageController,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: (_) => _sendMessage(),
                  decoration: InputDecoration(
                    hintText: 'Mesaj yaz...',
                    counterText: '',
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _preparing || _error != null || _sending ? null : _sendMessage,
                icon: _sending
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_rounded),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
