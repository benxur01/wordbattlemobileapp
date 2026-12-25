import 'package:flutter/material.dart';

import '../theme.dart';
import 'primary_button.dart';
import 'wb_card.dart';
import 'wb_tiles.dart';

/// Predefined bot difficulty tiers for quick selection in Word Battle.
enum BotDifficultyTier {
  novice,
  tactician,
  master;

  String get label => switch (this) {
        BotDifficultyTier.novice => 'Boshlovchi',
        BotDifficultyTier.tactician => 'Taktik',
        BotDifficultyTier.master => 'Usta',
      };

  String get englishLabel => switch (this) {
        BotDifficultyTier.novice => 'Novice',
        BotDifficultyTier.tactician => 'Tactician',
        BotDifficultyTier.master => 'Master',
      };

  String get subtitle => switch (this) {
        BotDifficultyTier.novice => 'Oddiy kundalik so\'zlar',
        BotDifficultyTier.tactician => 'O\'rtacha va chaqqon o\'yin',
        BotDifficultyTier.master => 'Keng va kamyob lug\'at',
      };

  int get defaultRating => switch (this) {
        BotDifficultyTier.novice => 600,
        BotDifficultyTier.tactician => 1200,
        BotDifficultyTier.master => 1800,
      };

  WBTone get tone => switch (this) {
        BotDifficultyTier.novice => WBTone.green,
        BotDifficultyTier.tactician => WBTone.blue,
        BotDifficultyTier.master => WBTone.yellow,
      };

  IconData get icon => switch (this) {
        BotDifficultyTier.novice => Icons.eco_rounded,
        BotDifficultyTier.tactician => Icons.bolt_rounded,
        BotDifficultyTier.master => Icons.workspace_premium_rounded,
      };

  /// Determines the active tier based on the current bot rating.
  static BotDifficultyTier fromRating(int rating) {
    if (rating < 900) return BotDifficultyTier.novice;
    if (rating < 1500) return BotDifficultyTier.tactician;
    return BotDifficultyTier.master;
  }
}

/// One of the three strengths to play against, and the rating it stands for.
class BotDifficultyCard extends StatelessWidget {
  const BotDifficultyCard({
    super.key,
    required this.tier,
    required this.isSelected,
    required this.onTap,
  });

  final BotDifficultyTier tier;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = tier.tone;
    final edge = isSelected ? tone.edge : WBColors.border;

    return Expanded(
      child: Semantics(
        selected: isSelected,
        child: Pressable.builder(
          onTap: onTap,
          builder: (context, pressed, hovered) => ChunkyFace(
            face: isSelected ? tone.tint : WBColors.bgSurface,
            border: edge,
            lip: edge,
            pressed: pressed,
            radius: 18,
            depth: 3,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 13, 8, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  WBIconTile(icon: tier.icon, tone: tone, size: 46),
                  const SizedBox(height: 9),
                  Text(
                    tier.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: WBText.grotesk(
                      size: 14.5,
                      weight: FontWeight.w700,
                      color: isSelected ? tone.text : WBColors.text,
                    ),
                  ),
                  const SizedBox(height: 5),
                  WBPill(
                    label: '${tier.defaultRating}',
                    tone: isSelected ? tone : null,
                    solid: isSelected,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
