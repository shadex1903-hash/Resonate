import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:resonate/features/achievements/view/widgets/badge_mark.dart';
import 'package:resonate/features/activity_status/model/activity_status_colors.dart';
import 'package:resonate/features/theme/viewmodel/theme_notifier.dart';
import 'package:resonate/shared/widgets/speaking_avatar.dart';
import 'package:resonate/features/profile/view/widgets/alpha_avatar.dart';
import 'package:resonate/utils/ui_sizes.dart';


String resolveAvatarUrl(WidgetRef ref, String? url) => (url ?? '').isEmpty
    ? ref.watch(userProfileImagePlaceholderUrlProvider)
    : url!;


class SessionParticipantCard extends ConsumerWidget {
  const SessionParticipantCard({
    super.key,
    required this.uid,
    required this.name,
    required this.role,
    this.avatarUrl,
    this.featured = false,
    this.isMicOn,
    this.handRaised = false,
    this.giftEmoji,
    this.giftName,
    this.giftSenderName,
    this.speakerExpiresAt,
    this.privateRoomDesign = false,
    this.likesCount = 0,
    this.onLike,
    this.videoView,
  });

  final String uid;

  final String name;

  final String role;

  final String? avatarUrl;

  final bool featured;

  final bool? isMicOn;

  final bool handRaised;

  final String? giftEmoji;
  final String? giftName;
  final String? giftSenderName;

  final DateTime? speakerExpiresAt;
  final bool privateRoomDesign;
  final int likesCount;
  final VoidCallback? onLike;
  final Widget? videoView;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = resolveAvatarUrl(ref, avatarUrl);
    final avatarId = ref.watch(userAvatarIdProvider(uid)).value;
    final card = privateRoomDesign && !featured
        ? _privateRoomTile(context, url, avatarId)
        : featured
            ? _featured(context, url, avatarId)
            : _tile(context, url, avatarId);
    if (giftEmoji == null || giftEmoji!.isEmpty) return card;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        card,
        Positioned(
          right: 6,
          top: 4,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            transitionBuilder: (child, animation) => ScaleTransition(
              scale: CurvedAnimation(parent: animation, curve: Curves.elasticOut),
              child: child,
            ),
            child: DecoratedBox(
              key: ValueKey('${giftEmoji}_${giftName}_${giftSenderName}'),
              decoration: BoxDecoration(
                color: const Color(0xFF21162F).withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFFFD36A), width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFFFFC857).withValues(alpha: 0.28),
                    blurRadius: 12,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(giftEmoji!, style: const TextStyle(fontSize: 23)),
                    if ((giftName ?? '').isNotEmpty) ...[
                      const SizedBox(width: 5),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 88),
                        child: Text(
                          giftName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFFFE7A8),
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }


  Widget _privateRoomTile(BuildContext context, String avatarUrl, String? avatarId) {
    final scheme = Theme.of(context).colorScheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (videoView != null)
            videoView!
          else if (avatarId != null)
            Container(
              color: const Color(0xFF0A8FD8),
              alignment: Alignment.center,
              child: AlphaAvatar(avatarId: avatarId, size: 150),
            )
          else
            Image.network(
              avatarUrl,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                color: scheme.surfaceContainerHighest,
                child: Icon(Icons.person, size: 64, color: scheme.onSurfaceVariant),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.black.withValues(alpha: 0.35), Colors.transparent, Colors.black.withValues(alpha: 0.78)],
                stops: const [0, 0.42, 1],
              ),
            ),
          ),
          Positioned(
            top: 9, right: 9,
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              child: const Icon(Icons.more_horiz, color: Colors.black, size: 22),
            ),
          ),
          Positioned(
            right: 9,
            bottom: 78,
            child: Material(
              color: Colors.black.withValues(alpha: 0.62),
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                onTap: onLike,
                borderRadius: BorderRadius.circular(18),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.favorite, color: Color(0xFFFF526F), size: 16),
                    const SizedBox(width: 4),
                    Text('$likesCount', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ),
          ),
          Positioned(
            left: 10, bottom: 10, right: 10,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 7),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  decoration: BoxDecoration(color: const Color(0xFFE91E78).withValues(alpha: 0.92), borderRadius: BorderRadius.circular(18)),
                  child: Text(role, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
                ),
              ],
            ),
          ),
          Positioned(left: 9, top: 9, child: BadgeMark(uid: uid, size: 25)),
          if (speakerExpiresAt != null)
            Positioned(right: 9, top: 43, child: _CountdownBadge(expiresAt: speakerExpiresAt!)),
          if (isMicOn != null)
            Positioned(
              left: 9,
              bottom: 58,
              child: CircleAvatar(
                radius: 13,
                backgroundColor: isMicOn! ? ActivityStatusColors.of(context).online : Theme.of(context).colorScheme.error,
                child: Icon(isMicOn! ? Icons.mic : Icons.mic_off, size: 15, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }

  Widget _featured(BuildContext context, String avatarUrl, String? avatarId) {
    return _Card(
      padding: EdgeInsets.symmetric(
        horizontal: UiSizes.width_25,
        vertical: UiSizes.height_26,
      ),
      child: Row(
        children: [
          _avatar(
            context,
            avatarUrl,
            avatarId: avatarId,
            radius: UiSizes.size_65,
            badgeSize: UiSizes.size_30,
            speakerExpiresAt: speakerExpiresAt,
          ),
          SizedBox(width: UiSizes.width_16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name.split(' ').first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: UiSizes.size_30,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  role,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: UiSizes.size_20,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, String avatarUrl, String? avatarId) {
    return _Card(
      padding: EdgeInsets.symmetric(
        vertical: UiSizes.height_15,
        horizontal: UiSizes.width_4,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _avatar(
            context,
            avatarUrl,
            avatarId: avatarId,
            radius: UiSizes.size_26,
            badgeSize: UiSizes.size_18,
            speakerExpiresAt: speakerExpiresAt,
          ),
          SizedBox(height: UiSizes.height_8),
          Text(
            name.split(' ').first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: UiSizes.size_18,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            role,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: UiSizes.size_15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _avatar(
    BuildContext context,
    String avatarUrl, {
    String? avatarId,
    required double radius,
    required double badgeSize,
    DateTime? speakerExpiresAt,
  }) {
    // A field cannot be promoted, and the dot is drawn only when it is set.
    final micOn = isMicOn;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SpeakingAvatar(
          uid: uid,
          radius: radius,
          child: CircleAvatar(
            radius: radius,
            backgroundColor: Theme.of(context).colorScheme.primary,
            child: avatarId != null
                ? AlphaAvatar(avatarId: avatarId, size: (radius - UiSizes.width_2) * 2)
                : CircleAvatar(
                    radius: radius - UiSizes.width_2,
                    backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
                    foregroundImage: NetworkImage(avatarUrl),
                  ),
          ),
        ),
        Positioned(
          left: 0,
          bottom: 0,
          child: BadgeMark(uid: uid, size: badgeSize),
        ),
        if (micOn != null)
          Positioned(
            right: 0,
            bottom: 0,
            child: _MicDot(isMicOn: micOn, size: badgeSize),
          ),
        if (speakerExpiresAt != null)
          Positioned(
            right: 0,
            top: 0,
            child: _CountdownBadge(expiresAt: speakerExpiresAt),
          ),
        if (handRaised)
          Positioned(
            left: 0,
            top: 0,
            child: Icon(
              Icons.waving_hand_rounded,
              color: Theme.of(context).colorScheme.primary,
              size: badgeSize,
            ),
          ),
      ],
    );
  }
}

// Shared surface for both card shapes.
class _Card extends StatelessWidget {
  const _Card({required this.padding, required this.child});

  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondary,
        borderRadius: BorderRadius.circular(UiSizes.width_16),
        border: Border.all(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.14),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF071326).withValues(alpha: 0.07),
            blurRadius: UiSizes.width_14,
            offset: Offset(0, UiSizes.height_5),
          ),
        ],
      ),
      child: child,
    );
  }
}

// Mic state as a filled disc on the avatar
class _MicDot extends StatelessWidget {
  const _MicDot({required this.isMicOn, required this.size});

  final bool isMicOn;
  final double size;

  @override
  Widget build(BuildContext context) {
    final statusColors = ActivityStatusColors.of(context);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isMicOn
            ? statusColors.online
            : Theme.of(context).colorScheme.error,
        border: Border.all(
          color: Theme.of(context).colorScheme.secondary,
          width: UiSizes.width_1_5,
        ),
      ),
      child: Center(
        child: Icon(
          isMicOn ? Icons.mic : Icons.mic_off,
          size: size * 0.6,
          color: statusColors.onStatus,
        ),
      ),
    );
  }
}

class _CountdownBadge extends StatefulWidget {
  const _CountdownBadge({required this.expiresAt});
  final DateTime expiresAt;

  @override
  State<_CountdownBadge> createState() => _CountdownBadgeState();
}

class _CountdownBadgeState extends State<_CountdownBadge> {
  Timer? _timer;
  late DateTime _now;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void didUpdateWidget(covariant _CountdownBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expiresAt != widget.expiresAt) _now = DateTime.now();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final remaining = widget.expiresAt.difference(_now).inSeconds.clamp(0, 86400);
    final minutes = (remaining ~/ 60).toString().padLeft(2, '0');
    final seconds = (remaining % 60).toString().padLeft(2, '0');
    return DecoratedBox(
      decoration: BoxDecoration(
        color: remaining <= 30 ? Colors.red.shade700 : Colors.black87,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white70, width: 1),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        child: Text(
          '$minutes:$seconds',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 9,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
