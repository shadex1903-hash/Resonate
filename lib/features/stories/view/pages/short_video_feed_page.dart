import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import 'package:resonate/core/providers/firebase_providers.dart';
import 'package:resonate/features/stories/data/services/media_picker_service.dart';
import 'package:resonate/features/profile/view/pages/profile_page.dart';
import 'package:resonate/shared/model/resonate_user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _navy = Color(0xFF071326);
const _gold = Color(0xFFFFC24A);
const _cyan = Color(0xFF6CEBFF);

class ShortVideoFeedPage extends ConsumerStatefulWidget {
  const ShortVideoFeedPage({super.key});

  @override
  ConsumerState<ShortVideoFeedPage> createState() => _ShortVideoFeedPageState();
}

class _ShortVideoFeedPageState extends ConsumerState<ShortVideoFeedPage> {
  final PageController _pageController = PageController();
  VideoPlayerController? _videoController;
  int _activeIndex = 0;
  String? _activePostId;
  bool _loadingVideo = false;
  int _videoLoadGeneration = 0;
  bool _uploading = false;
  String? _videoError;
  bool _muted = false;
  final Set<String> _savedPostIds = <String>{};

  @override
  void dispose() {
    _videoLoadGeneration++;
    _pageController.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  Future<void> _loadVideo(String postId, String url) async {
    if (_activePostId == postId) return;
    final requestGeneration = ++_videoLoadGeneration;
    _loadingVideo = true;
    final old = _videoController;
    _videoController = null;
    _activePostId = postId;
    await old?.dispose();
    if (!mounted) return;
    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    try {
      await controller.initialize();
      if (!mounted || requestGeneration != _videoLoadGeneration || _activePostId != postId) {
        await controller.dispose();
        return;
      }
      await controller.setLooping(true);
      await controller.setVolume(_muted ? 0 : 1);
      await controller.play();
      if (!mounted || requestGeneration != _videoLoadGeneration || _activePostId != postId) {
        await controller.dispose();
        return;
      }
      setState(() { _videoController = controller; _videoError = null; });
      try {
        await ref.read(firebaseFunctionsProvider).httpsCallable('recordShortVideoView').call({'postId': postId});
      } catch (_) {
        // Playback must not depend on analytics being deployed or reachable.
      }
    } catch (error) {
      await controller.dispose();
      if (mounted && requestGeneration == _videoLoadGeneration && _activePostId == postId) {
        setState(() => _videoError = 'Bu video şu anda oynatılamıyor. Daha sonra tekrar dene.');
      }
    } finally {
      if (requestGeneration == _videoLoadGeneration) {
        _loadingVideo = false;
        if (mounted) setState(() {});
      }
    }
  }

  Future<void> _pickAndPublishVideo() async {
    final picked = await ref.read(mediaPickerServiceProvider).pickVideo(maxDuration: const Duration(seconds: 180));
    if (picked == null || !mounted) return;
    final caption = TextEditingController();
    final shouldPublish = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true, backgroundColor: Colors.white,
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 22, 20, MediaQuery.of(context).viewInsets.bottom + 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Yeni video paylaş', style: TextStyle(color: Color(0xFF17324A), fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          TextField(controller: caption, maxLength: 500, maxLines: 3, style: const TextStyle(color: Color(0xFF17324A)), decoration: const InputDecoration(hintText: 'Açıklama ekle...', hintStyle: TextStyle(color: Color(0xFF8A9AAA)), enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFFDCEAF3))))),
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Videoyu paylaş'))),
        ]),
      ),
    );
    if (shouldPublish != true) { caption.dispose(); return; }
    setState(() => _uploading = true);
    try {
      final uid = ref.read(firebaseAuthProvider).currentUser!.uid;
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      final file = File(picked.path);
      final ext = picked.path.split('.').last.toLowerCase();
      if (!const ['mp4', 'mov'].contains(ext)) {
        throw StateError('Yalnızca MP4 veya MOV video yükleyebilirsin.');
      }
      final fileSize = await file.length();
      if (fileSize <= 0 || fileSize >= 200 * 1024 * 1024) {
        throw StateError('Video boş olamaz ve 200 MB sınırını aşamaz.');
      }
      final refStorage = ref.read(firebaseStorageProvider).ref('shortVideos/$uid/$id.$ext');
      final uploaded = await refStorage.putFile(file, SettableMetadata(contentType: ext == 'mov' ? 'video/quicktime' : 'video/mp4'));
      // Read the URL from the completed upload snapshot, not a stale reference.
      final metadata = await uploaded.ref.getMetadata();
      if ((metadata.size ?? 0) <= 0) throw StateError('Yüklenen video boş görünüyor.');
      final url = await uploaded.ref.getDownloadURL();
      await ref.read(firebaseFunctionsProvider).httpsCallable('publishShortVideo').call({'postId': id, 'mediaUrl': url, 'caption': caption.text.trim()});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Videon paylaşıldı.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Video paylaşılamadı: $e')));
    } finally {
      caption.dispose();
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _toggleSave(String postId) async {
    try {
      final result = await ref.read(firebaseFunctionsProvider).httpsCallable('toggleShortVideoSave').call({'postId': postId});
      final saved = result.data is Map && result.data['saved'] == true;
      if (!mounted) return;
      setState(() { if (saved) { _savedPostIds.add(postId); } else { _savedPostIds.remove(postId); } });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(saved ? 'Video kaydedildi.' : 'Kayıtlı videolardan çıkarıldı.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Video kaydedilemedi: $e')));
    }
  }

  Future<void> _reportVideo(String postId) async {
    const reasons = <String, String>{
      'spam': 'Spam veya yanıltıcı içerik',
      'harassment': 'Taciz veya zorbalık',
      'nudity': 'Çıplaklık veya cinsel içerik',
      'violence': 'Şiddet veya tehlikeli davranış',
      'scam': 'Dolandırıcılık veya sahtecilik',
      'other': 'Diğer',
    };
    final reason = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Text('Videoyu şikâyet et', style: TextStyle(
                color: Color(0xFF17324A), fontSize: 18, fontWeight: FontWeight.w800,
              )),
            ),
            for (final entry in reasons.entries)
              ListTile(
                leading: const Icon(Icons.flag_outlined, color: _gold),
                title: Text(entry.value, style: const TextStyle(color: Color(0xFF17324A))),
                onTap: () => Navigator.pop(sheetContext, entry.key),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (reason == null || !mounted) return;
    try {
      await ref.read(firebaseFunctionsProvider)
          .httpsCallable('reportShortVideo').call({
        'postId': postId,
        'reason': reason,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Şikâyetin alındı. İnceleme ekibimize iletildi.')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      final message = e.toString().contains('already-exists')
          ? 'Bu videoyu daha önce şikâyet ettin.'
          : 'Şikâyet gönderilemedi. Lütfen tekrar dene.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _openCreator(Map<String, dynamic> data) {
    final uid = data['uid'] as String? ?? '';
    if (uid.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ProfilePage(
      isCreatorProfile: true,
      creator: ResonateUser(uid: uid, name: data['authorName'] as String? ?? 'ALPHA kullanıcısı',
        userName: data['username'] as String?, profileImageUrl: data['avatarUrl'] as String?),
    )));
  }

  Future<void> _openComments(String postId) async {
    final controller = TextEditingController();
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, backgroundColor: Colors.white,
      builder: (sheetContext) => SafeArea(child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(sheetContext).viewInsets.bottom + 16),
        child: SizedBox(height: MediaQuery.of(sheetContext).size.height * .62,
          child: Column(children: [
            const Text('Yorumlar', style: TextStyle(color: Color(0xFF17324A), fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: ref.read(firestoreProvider).collection('videoPosts').doc(postId)
                .collection('comments').orderBy('createdAt', descending: true).limit(100).snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) return const Center(child: Text('Yorumlar yüklenemedi.', style: TextStyle(color: Color(0xFF718397))));
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator(color: _cyan));
                if (snapshot.data!.docs.isEmpty) return const Center(child: Text('Henüz yorum yok. İlk yorumu sen yaz!', style: TextStyle(color: Color(0xFF64798B))));
                return ListView(children: [for (final doc in snapshot.data!.docs) ListTile(
                  contentPadding: EdgeInsets.zero, leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                  title: Text(doc.data()['authorName'] as String? ?? 'Kullanıcı', style: const TextStyle(color: Color(0xFF17324A), fontWeight: FontWeight.w700)),
                  subtitle: Text(doc.data()['text'] as String? ?? '', style: const TextStyle(color: Color(0xFF64798B))),
                )]);
              },
            )),
            Row(children: [
              Expanded(child: TextField(controller: controller, maxLength: 300, style: const TextStyle(color: Color(0xFF17324A)),
                decoration: const InputDecoration(hintText: 'Yorumunu yaz...', hintStyle: TextStyle(color: Color(0xFF8A9AAA))))),
              IconButton(tooltip: 'Yorumu gönder', onPressed: () async {
                final value = controller.text.trim();
                if (value.isEmpty) return;
                try {
                  await ref.read(firebaseFunctionsProvider).httpsCallable('addShortVideoComment').call({'postId': postId, 'text': value});
                  controller.clear();
                } catch (e) {
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Yorum gönderilemedi: $e')));
                }
              }, icon: const Icon(Icons.send_rounded, color: _cyan)),
            ]),
          ]),
        ),
      )),
    );
    controller.dispose();
  }

  Future<void> _toggleLike(String postId) async {
    try {
      await ref.read(firebaseFunctionsProvider).httpsCallable('toggleShortVideoLike').call({'postId': postId});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Beğeni gönderilemedi: $e')));
    }
  }

  Future<void> _pickAndPublishStory() async {
    final choice = await showModalBottomSheet<String>(
      context: context, backgroundColor: Colors.white,
      builder: (context) => SafeArea(child: Wrap(children: [
        ListTile(leading: const Icon(Icons.photo, color: Color(0xFF079FE8)), title: const Text('Fotoğraf hikâyesi', style: TextStyle(color: Color(0xFF17324A))), onTap: () => Navigator.pop(context, 'image')),
        ListTile(leading: const Icon(Icons.videocam, color: Color(0xFFFF35B8)), title: const Text('Video hikâyesi', style: TextStyle(color: Color(0xFF17324A))), onTap: () => Navigator.pop(context, 'video')),
      ])),
    );
    if (choice == null) return;
    final picker = ref.read(mediaPickerServiceProvider);
    final picked = choice == 'video'
        ? await picker.pickVideo(maxDuration: const Duration(seconds: 60))
        : await picker.pickImage(imageQuality: 88, maxWidth: 1440);
    if (picked == null) return;
    setState(() => _uploading = true);
    try {
      final uid = ref.read(firebaseAuthProvider).currentUser!.uid;
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      final ext = picked.path.split('.').last.toLowerCase();
      final file = File(picked.path);
      final imageExtensions = const ['jpg', 'jpeg', 'png', 'webp'];
      final videoExtensions = const ['mp4', 'mov'];
      if (choice == 'video' ? !videoExtensions.contains(ext) : !imageExtensions.contains(ext)) {
        throw StateError(choice == 'video'
            ? 'Hikâye videosu MP4 veya MOV olmalı.'
            : 'Hikâye fotoğrafı JPG, PNG veya WEBP olmalı.');
      }
      final fileSize = await file.length();
      final maxBytes = choice == 'video' ? 50 * 1024 * 1024 : 15 * 1024 * 1024;
      if (fileSize <= 0 || fileSize >= maxBytes) {
        throw StateError(choice == 'video'
            ? 'Video hikâyesi 50 MB sınırını aşamaz.'
            : 'Fotoğraf hikâyesi 15 MB sınırını aşamaz.');
      }
      final contentType = switch (ext) {
        'mov' => 'video/quicktime',
        'mp4' => 'video/mp4',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => 'image/jpeg',
      };
      final storageRef = ref.read(firebaseStorageProvider).ref('socialStories/$uid/$id.$ext');
      final uploaded = await storageRef.putFile(file, SettableMetadata(contentType: contentType));
      final metadata = await uploaded.ref.getMetadata();
      if ((metadata.size ?? 0) <= 0) throw StateError('Yüklenen hikâye boş görünüyor.');
      final url = await uploaded.ref.getDownloadURL();
      await ref.read(firebaseFunctionsProvider).httpsCallable('publishSocialStory').call({'storyId': id, 'mediaUrl': url, 'mediaType': choice});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Hikâye paylaşılamadı: $e')));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = ref.watch(firestoreProvider);
    final uid = ref.watch(firebaseAuthProvider).currentUser?.uid;
    final videos = db.collection('videoPosts').where('status', isEqualTo: 'published').orderBy('createdAt', descending: true).limit(40).snapshots();
    final stories = db.collection('socialStories').where('expiresAt', isGreaterThan: Timestamp.now()).orderBy('expiresAt').snapshots();
    return Scaffold(
      backgroundColor: _navy,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(children: [
              const Text('ALPHA', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
              const SizedBox(width: 7),
              const Text('VİDEO', style: TextStyle(color: _cyan, fontSize: 14, fontWeight: FontWeight.w800)),
              const Spacer(),
              IconButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const _SavedVideosPage()),
                ),
                icon: const Icon(Icons.bookmark_outline_rounded, color: _gold, size: 25),
                tooltip: 'Kaydedilen videolar',
              ),
              IconButton(onPressed: _uploading ? null : _pickAndPublishVideo, icon: const Icon(Icons.add_box_outlined, color: Colors.white, size: 27), tooltip: 'Video paylaş'),
            ]),
          ),
          SizedBox(
            height: 104,
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: stories,
              builder: (context, snapshot) {
                final docs = snapshot.data?.docs ?? [];
                final byUser = <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
                for (final doc in docs) {
                  final owner = doc.data()['uid'] as String? ?? '';
                  byUser.putIfAbsent(owner, () => []).add(doc);
                }
                final ordered = byUser.entries.toList();
                ordered.sort((a, b) => a.key == uid ? -1 : b.key == uid ? 1 : 0);
                return ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    _StoryBubble(isOwn: true, label: 'Hikâyen', onTap: _pickAndPublishStory),
                    for (final entry in ordered.where((e) => e.key != uid))
                      _StoryBubble(
                        label: (entry.value.first.data()['username'] as String?)?.isNotEmpty == true
                            ? '@${entry.value.first.data()['username']}' : (entry.value.first.data()['authorName'] as String? ?? 'Kullanıcı'),
                        imageUrl: entry.value.first.data()['avatarUrl'] as String?,
                        onTap: () => _openStoryViewer(entry.value),
                      ),
                  ],
                );
              },
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: videos,
              builder: (context, snapshot) {
                if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off_rounded, color: _cyan, size: 44), const SizedBox(height: 12), const Text('Video akışı yüklenemedi', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 17)), const SizedBox(height: 8), Text('Bağlantı veya sunucu ayarlarını kontrol edip yeniden dene.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: .65))), const SizedBox(height: 14), OutlinedButton.icon(onPressed: () => setState(() {}), icon: const Icon(Icons.refresh), label: const Text('Yenile'))])));
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator(color: _cyan));
                final docs = snapshot.data!.docs;
                if (docs.isEmpty) return _emptyFeed();
                final safeIndex = _activeIndex.clamp(0, docs.length - 1).toInt();
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || safeIndex >= docs.length) return;
                  final data = docs[safeIndex].data();
                  final url = data['mediaUrl'] as String? ?? '';
                  if (url.isNotEmpty) _loadVideo(docs[safeIndex].id, url);
                });
                return PageView.builder(
                  controller: _pageController,
                  scrollDirection: Axis.vertical,
                  itemCount: docs.length,
                  onPageChanged: (index) {
                    _videoLoadGeneration++;
                    _loadingVideo = false;
                    final previousController = _videoController;
                    _videoController = null;
                    setState(() { _activeIndex = index; _activePostId = null; _videoError = null; });
                    previousController?.pause();
                    previousController?.dispose();
                  },
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = doc.data();
                    final isActive = index == safeIndex && _activePostId == doc.id && _videoController?.value.isInitialized == true;
                    return _VideoPostCard(
                      data: data,
                      controller: isActive ? _videoController : null,
                      errorMessage: index == safeIndex ? _videoError : null,
                      onRetryVideo: () {
                        _activePostId = null;
                        _videoError = null;
                        _loadVideo(doc.id, data['mediaUrl'] as String? ?? '');
                      },
                      muted: _muted,
                      onTogglePlayback: () {
                        final controller = _videoController;
                        if (controller == null) return;
                        final wasPlaying = controller.value.isPlaying;
                        setState(() {});
                        if (wasPlaying) {
                          controller.pause();
                        } else {
                          controller.play();
                        }
                      },
                      onToggleMute: () {
                        setState(() => _muted = !_muted);
                        _videoController?.setVolume(_muted ? 0 : 1);
                      },
                      onLike: () => _toggleLike(doc.id),
                      onComments: () => _openComments(doc.id),
                      onSave: () => _toggleSave(doc.id),
                      onReport: () => _reportVideo(doc.id),
                      isSaved: _savedPostIds.contains(doc.id),
                      onOpenCreator: () => _openCreator(data),
                    );
                  },
                );
              },
            ),
          ),
          if (_loadingVideo)
            const Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: CircularProgressIndicator(color: _cyan),
                ),
              ),
            ),
          if (_uploading) const LinearProgressIndicator(color: _gold, backgroundColor: _navy, minHeight: 2),
        ]),
      ),
    );
  }

  Widget _emptyFeed() => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.play_circle_outline_rounded, color: _cyan, size: 58),
        const SizedBox(height: 14),
        const Text('Video akışı seni bekliyor', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        const Text('İlk kısa videonu paylaş; topluluk akışında yerini alsın.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF718397))),
        const SizedBox(height: 18),
        FilledButton.icon(onPressed: _pickAndPublishVideo, icon: const Icon(Icons.add), label: const Text('İlk videonu paylaş')),
      ]),
    ),
  );

  void _openStoryViewer(List<QueryDocumentSnapshot<Map<String, dynamic>>> items) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (context) => _StoryViewer(items: items),
    );
  }
}

class _StoryBubble extends StatelessWidget {
  const _StoryBubble({required this.label, required this.onTap, this.imageUrl, this.isOwn = false});
  final String label;
  final String? imageUrl;
  final bool isOwn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: SizedBox(width: 76, child: Column(children: [
      Container(
        width: 64, height: 64, padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: isOwn ? [_cyan, _gold] : [const Color(0xFF6CEBFF), const Color(0xFFFF35B8), _gold])),
        child: Container(
          padding: const EdgeInsets.all(2), decoration: const BoxDecoration(color: _navy, shape: BoxShape.circle),
          child: ClipOval(child: imageUrl != null && imageUrl!.isNotEmpty
              ? Image.network(imageUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.person, color: Colors.white))
              : const Icon(Icons.person, color: Colors.white)),
        ),
      ),
      const SizedBox(height: 5),
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 10)),
    ])),
  );
}

class _VideoPostCard extends StatelessWidget {
  const _VideoPostCard({required this.data, required this.controller, required this.errorMessage, required this.onRetryVideo, required this.muted, required this.onTogglePlayback, required this.onToggleMute, required this.onLike, required this.onComments, required this.onSave, required this.onReport, required this.isSaved, required this.onOpenCreator});
  final Map<String, dynamic> data;
  final VideoPlayerController? controller;
  final String? errorMessage;
  final VoidCallback onRetryVideo;
  final bool muted;
  final VoidCallback onTogglePlayback, onToggleMute, onLike, onComments, onSave, onReport, onOpenCreator;
  final bool isSaved;

  String _compactCount(Object? raw) {
    final value = raw is num ? raw.toInt() : int.tryParse(raw?.toString() ?? '') ?? 0;
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)} Mn';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)} B';
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final name = data['authorName'] as String? ?? 'ALPHA kullanıcısı';
    final caption = data['caption'] as String? ?? '';
    return GestureDetector(
      onTap: onTogglePlayback,
      child: Stack(fit: StackFit.expand, children: [
        Container(color: Colors.black, child: controller != null && controller!.value.isInitialized
            ? FittedBox(fit: BoxFit.cover, child: SizedBox(width: controller!.value.size.width, height: controller!.value.size.height, child: VideoPlayer(controller!)))
            : errorMessage != null
                ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.play_disabled_rounded, color: Colors.white70, size: 42), const SizedBox(height: 10), Text(errorMessage!, style: const TextStyle(color: Colors.white70), textAlign: TextAlign.center), const SizedBox(height: 10), OutlinedButton(onPressed: onRetryVideo, child: const Text('Tekrar dene'))]))
                : const Center(child: CircularProgressIndicator(color: _cyan))),
        Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withOpacity(.18), Colors.transparent, Colors.black.withOpacity(.76)]))))),
        Positioned(right: 12, bottom: 28, child: Column(children: [
          _Action(icon: Icons.favorite_rounded, label: 'Beğen ${_compactCount(data['likeCount'])}', onTap: onLike, color: const Color(0xFFFF477E)),
          const SizedBox(height: 18),
          _Action(icon: Icons.mode_comment_outlined, label: 'Yorum ${_compactCount(data['commentCount'])}', onTap: onComments),
          const SizedBox(height: 18),
          _Action(icon: isSaved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, label: isSaved ? 'Kaydedildi' : 'Kaydet', onTap: onSave, color: isSaved ? _gold : Colors.white),
          const SizedBox(height: 18),
          _Action(icon: Icons.flag_outlined, label: 'Şikâyet et', onTap: onReport, color: Colors.white70),
          const SizedBox(height: 20),
          _Action(icon: muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, label: 'Ses', onTap: onToggleMute),
          const SizedBox(height: 20),
          _Action(
            icon: Icons.share_rounded,
            label: 'Bağlantıyı kopyala',
            onTap: () async {
              final url = data['mediaUrl'] as String? ?? '';
              if (url.isEmpty) return;
              final messenger = ScaffoldMessenger.of(context);
              await Clipboard.setData(ClipboardData(text: url));
              messenger.showSnackBar(const SnackBar(content: Text('Video bağlantısı kopyalandı.')));
            },
          ),
        ])),
        Positioned(left: 16, right: 84, bottom: 28, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          InkWell(onTap: onOpenCreator, child: Text(name, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800))),
          if (caption.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 7), child: Text(caption, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14))),
          const SizedBox(height: 8),
          Row(children: [
            const Icon(Icons.graphic_eq, color: _cyan, size: 15),
            const SizedBox(width: 5),
            const Text('ALPHA kısa video', style: TextStyle(color: Colors.white70, fontSize: 11)),
            const SizedBox(width: 10),
            const Icon(Icons.visibility_outlined, color: Colors.white70, size: 14),
            const SizedBox(width: 4),
            Text(_compactCount(data['viewCount']), style: const TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ])),
        if (controller != null && !controller!.value.isPlaying)
          const Center(child: Icon(Icons.play_arrow_rounded, color: Colors.white70, size: 64)),
      ]),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap, this.color = Colors.white});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;
  @override
  Widget build(BuildContext context) => InkWell(onTap: onTap, child: Column(children: [
    Icon(icon, color: color, size: 31),
    const SizedBox(height: 4),
    Text(label, style: const TextStyle(color: Colors.white, fontSize: 10)),
  ]));
}

class _StoryViewer extends ConsumerStatefulWidget {
  const _StoryViewer({required this.items});
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> items;
  @override
  ConsumerState<_StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends ConsumerState<_StoryViewer> {
  int _index = 0;
  VideoPlayerController? _controller;

  @override
  void initState() {
    super.initState();
    _loadCurrent();
  }

  Future<void> _loadCurrent() async {
    await _controller?.dispose();
    _controller = null;
    if (!mounted || _index >= widget.items.length) return;
    final data = widget.items[_index].data();
    try {
      await ref.read(firebaseFunctionsProvider).httpsCallable('recordSocialStoryView').call({'storyId': widget.items[_index].id});
    } catch (_) {
      // Story playback remains available if view tracking is temporarily unavailable.
    }
    if (data['mediaType'] == 'video') {
      final controller = VideoPlayerController.networkUrl(Uri.parse(data['mediaUrl'] as String));
      try {
        await controller.initialize();
        await controller.setLooping(true);
        await controller.play();
        if (!mounted) { await controller.dispose(); return; }
        setState(() => _controller = controller);
      } catch (_) { await controller.dispose(); }
    }
  }

  void _next() {
    if (_index + 1 >= widget.items.length) { Navigator.pop(context); return; }
    setState(() => _index++);
    _loadCurrent();
  }

  void _previous() {
    if (_index == 0) return;
    setState(() => _index--);
    _loadCurrent();
  }

  @override
  void dispose() { _controller?.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final data = widget.items[_index].data();
    final url = data['mediaUrl'] as String? ?? '';
    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Stack(fit: StackFit.expand, children: [
        if (data['mediaType'] == 'video')
          if (_controller?.value.isInitialized == true)
            Center(child: AspectRatio(aspectRatio: _controller!.value.aspectRatio, child: VideoPlayer(_controller!)))
          else const Center(child: CircularProgressIndicator(color: Colors.white))
        else Image.network(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image, color: Colors.white))),
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.only(top: 72, bottom: 64),
            child: Row(children: [
              Expanded(child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: _previous)),
              Expanded(child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: _next)),
            ]),
          ),
        ),
        Positioned(
          top: MediaQuery.of(context).padding.top + 8,
          left: 12,
          right: 12,
          child: Column(children: [
            Row(children: [
              for (var i = 0; i < widget.items.length; i++) ...[
                Expanded(child: Container(height: 3, decoration: BoxDecoration(
                  color: i <= _index ? Colors.white : Colors.white38,
                  borderRadius: BorderRadius.circular(4),
                ))),
                if (i != widget.items.length - 1) const SizedBox(width: 4),
              ],
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Text(data['authorName'] as String? ?? 'Hikâye', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
            ]),
          ]),
        ),
        Positioned(bottom: 24, left: 18, child: Text(data['caption'] as String? ?? '', style: const TextStyle(color: Colors.white))),
        const Positioned(bottom: 8, left: 0, right: 0, child: Text('Önceki için sola, sonraki için sağa dokun', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 11))),
      ]),
    );
  }
}


class _SavedVideosPage extends ConsumerWidget {
  const _SavedVideosPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final uid = ref.watch(firebaseAuthProvider).currentUser?.uid;
    final db = ref.watch(firestoreProvider);
    if (uid == null) {
      return const Scaffold(
        backgroundColor: _navy,
        body: Center(child: Text('Kaydedilen videolar için giriş yapmalısın.', style: TextStyle(color: Colors.white))),
      );
    }
    return Scaffold(
      backgroundColor: _navy,
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: const Text('Kaydedilen videolar'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: db.collection('users').doc(uid).collection('savedVideos')
            .orderBy('savedAt', descending: true).snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Kayıtlı videolar yüklenemedi.', style: TextStyle(color: Colors.white70)));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator(color: _cyan));
          }
          final saved = snapshot.data!.docs;
          if (saved.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.bookmark_border_rounded, color: _cyan, size: 56),
                  SizedBox(height: 12),
                  Text('Henüz kayıtlı video yok', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
                  SizedBox(height: 6),
                  Text('Video akışında yer işaretine dokunarak videoları burada saklayabilirsin.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)),
                ]),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(14),
            itemCount: saved.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final postId = saved[index].id;
              return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                future: db.collection('videoPosts').doc(postId).get(),
                builder: (context, postSnapshot) {
                  if (!postSnapshot.hasData) {
                    return const ListTile(
                      leading: SizedBox(width: 48, height: 48, child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: _cyan))),
                      title: Text('Video yükleniyor…', style: TextStyle(color: Colors.white70)),
                    );
                  }
                  final post = postSnapshot.data!;
                  if (!post.exists || post.data()?['status'] != 'published') {
                    return const SizedBox.shrink();
                  }
                  final data = post.data()!;
                  return Card(
                    color: const Color(0xFF142638),
                    child: ListTile(
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => _SavedVideoPlayerPage(
                          videoUrl: data['mediaUrl'] as String? ?? '',
                          caption: data['caption'] as String? ?? '',
                          author: data['authorName'] as String? ?? 'ALPHA kullanıcısı',
                        ),
                      )),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFEAF5FB),
                        child: Icon(Icons.play_arrow_rounded, color: _cyan),
                      ),
                      title: Text(
                        (data['caption'] as String? ?? '').trim().isEmpty
                            ? 'Açıklamasız video'
                            : data['caption'] as String,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(data['authorName'] as String? ?? 'ALPHA kullanıcısı', style: const TextStyle(color: Colors.white60)),
                      trailing: IconButton(
                        tooltip: 'Kaydedilenlerden çıkar',
                        icon: const Icon(Icons.bookmark_remove_outlined, color: _gold),
                        onPressed: () async {
                          try {
                            await ref.read(firebaseFunctionsProvider)
                                .httpsCallable('toggleShortVideoSave').call({'postId': postId});
                          } catch (_) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Video kayıtlardan çıkarılamadı.')),
                              );
                            }
                          }
                        },
                      ),
                    ),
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

class _SavedVideoPlayerPage extends StatefulWidget {
  const _SavedVideoPlayerPage({
    required this.videoUrl,
    required this.caption,
    required this.author,
  });

  final String videoUrl;
  final String caption;
  final String author;

  @override
  State<_SavedVideoPlayerPage> createState() => _SavedVideoPlayerPageState();
}

class _SavedVideoPlayerPageState extends State<_SavedVideoPlayerPage> {
  VideoPlayerController? _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final controller = VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl));
    try {
      await controller.initialize();
      await controller.setLooping(true);
      await controller.play();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
    } catch (_) {
      await controller.dispose();
      if (mounted) setState(() => _error = 'Video şu anda oynatılamıyor.');
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: _navy,
      appBar: AppBar(
        backgroundColor: _navy,
        foregroundColor: Colors.white,
        title: Text(widget.author, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(
        child: _error != null
            ? Text(_error!, style: const TextStyle(color: Colors.white70))
            : controller == null
                ? const CircularProgressIndicator(color: _cyan)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AspectRatio(
                        aspectRatio: controller.value.aspectRatio > 0 ? controller.value.aspectRatio : 9 / 16,
                        child: VideoPlayer(controller),
                      ),
                      IconButton(
                        color: Colors.white,
                        iconSize: 38,
                        onPressed: () => setState(() {
                          controller.value.isPlaying ? controller.pause() : controller.play();
                        }),
                        icon: Icon(controller.value.isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(18),
                        child: Text(widget.caption, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                      ),
                    ],
                  ),
      ),
    );
  }
}
