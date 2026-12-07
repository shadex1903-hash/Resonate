import 'package:flutter/material.dart';
import 'package:resonate/utils/ui_sizes.dart';

class SessionHeader extends StatelessWidget {
  const SessionHeader({
    super.key,
    required this.title,
    required this.description,
    this.tags = const [],
    this.centered = false,
  });
  final String title;
  final String description;

  final List<String> tags;

  // The call screens centre the header over the stage, rooms keep it left.
  final bool centered;

  @override
  Widget build(BuildContext context) {
    const mutedColor = Color(0xFFCBB9DC);
    final align = centered ? TextAlign.center : TextAlign.start;
    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          title,
          textAlign: align,
          style: TextStyle(
            fontSize: UiSizes.size_32,
            fontWeight: FontWeight.bold,
            height: 1.1,
            color: Colors.white,
          ),
        ),
        if (description.isNotEmpty) ...[
          SizedBox(height: UiSizes.height_7),
          Text(
            description,
            textAlign: align,
            style: TextStyle(color: mutedColor, fontSize: UiSizes.size_14),
          ),
        ],
        if (tags.isNotEmpty) ...[
          SizedBox(height: UiSizes.height_8),
          Wrap(
            alignment: centered ? WrapAlignment.center : WrapAlignment.start,
            spacing: UiSizes.width_6,
            runSpacing: UiSizes.height_5,
            children: [for (final tag in tags) _TagChip(label: tag)],
          ),
        ],
      ],
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: UiSizes.width_8,
        vertical: UiSizes.height_4,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF38204F),
        borderRadius: BorderRadius.circular(UiSizes.width_6),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: const Color(0xFFE4D7F0),
          fontSize: UiSizes.size_15,
        ),
      ),
    );
  }
}
