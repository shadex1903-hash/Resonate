import 'package:flutter/material.dart';
import 'package:resonate/features/stories/model/story.dart';
import 'package:resonate/features/stories/view/pages/story_page.dart';
import 'package:resonate/utils/ui_sizes.dart';

class StoryCard extends StatelessWidget {
  const StoryCard({super.key, required this.story});
  final Story story;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => StoryPage(story: story)),
      ),
      child: Stack(
        clipBehavior: Clip.antiAlias,
        children: [
          Container(
            width: UiSizes.width_180,
            decoration: BoxDecoration(
              image: DecorationImage(
                image: NetworkImage(story.coverImageUrl),
                fit: BoxFit.cover,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: const Color(0xFF8A55FF),
                width: 1.2,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x553B16A8),
                  blurRadius: 18,
                  offset: Offset(0, 6),
                ),
              ],
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Color(0x00050719),
                    Color(0xCC050719),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: UiSizes.width_16,
            bottom: UiSizes.height_14,
            child: Text(
              '# ${story.title}',
              // Overlaid on the cover image
              style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: UiSizes.size_19,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
