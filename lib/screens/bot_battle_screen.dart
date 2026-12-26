import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import '../widgets/bot_difficulty_card.dart';
import '../widgets/primary_button.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_controls.dart';
import '../widgets/wb_header.dart';
import '../widgets/wb_tiles.dart';

export '../widgets/bot_difficulty_card.dart' show BotDifficultyTier;

/// "Bot bilan jang": the player picks how strong the bot is before the duel
/// starts, through tiered difficulty cards (Novice, Tactician, Master) or fine-tuning
/// via the rating slider, and optionally chooses a theme for the duel.
class BotBattleScreen extends StatelessWidget {
  const BotBattleScreen({
    super.key,
    required this.rating,
    required this.myRating,
    required this.themes,
    required this.theme,
    required this.onRatingChanged,
    required this.onThemeChanged,
    required this.onStart,
    required this.onBack,
  });

  /// The range the server clamps to — `DuelService.MIN_BOT_RATING` and
  /// `MAX_BOT_RATING`.
  static const minRating = 200.0;
  static const maxRating = 2000.0;
  static const step = 50.0;

  /// The bot's rating as it stands. Held by the caller.
  final int rating;

  /// This player's own rating.
  final int? myRating;

  /// The topics on offer, from `GET /api/themes`.
  final List<WordThemeDto> themes;

  /// The topic picked, by id, or null for the full dictionary.
  final String? theme;

  final ValueChanged<int> onRatingChanged;
  final ValueChanged<String?> onThemeChanged;
  final VoidCallback onStart;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tier = BotDifficultyTier.fromRating(rating);

    return Column(
      children: [
        WBScreenHeader(onBack: onBack, title: 'Bot bilan jang'),
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _botCard(tier),
                const SizedBox(height: 16),
                Text("QAYSI DARAJADA O'YNAYSIZ?", style: WBText.caps()),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final option in BotDifficultyTier.values) ...[
                      if (option != BotDifficultyTier.values.first) const SizedBox(width: 9),
                      BotDifficultyCard(
                        tier: option,
                        isSelected: option == tier,
                        onTap: () => onRatingChanged(option.defaultRating),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                _slider(tier),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final end in [minRating, maxRating])
                        Text(
                          '${end.round()}',
                          style: WBText.grotesk(
                            size: 12.5,
                            weight: FontWeight.w600,
                            color: WBColors.textA(.62),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _tierDescription(tier),
                if (themes.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  _themes(),
                ],
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: WBColors.border, width: 2)),
          ),
          child: WBButton(
            onTap: onStart,
            tone: WBTone.green,
            label: 'Jangni boshlash',
            height: 58,
            fontSize: 18,
          ),
        ),
      ],
    );
  }

  /// Who the duel will be against. The bot wears the colour of its strength.
  Widget _botCard(BotDifficultyTier tier) {
    final tone = WBTone.purple;
    return WBCard(
      tone: tone,
      solid: true,
      radius: 24,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          WBIconTile(icon: Icons.smart_toy_rounded, tone: tier.tone, size: 84),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('BOT REYTINGI', style: WBText.caps(color: tone.ink)),
                // On one line however large the type: a number broken in two
                // reads as another number.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$rating',
                    style: WBText.grotesk(
                      size: 48,
                      weight: FontWeight.w700,
                      color: tone.ink,
                      height: 1.1,
                      letterSpacing: -.02,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  myRating == null ? 'jang reytingsiz' : 'sizniki: $myRating · jang reytingsiz',
                  style: WBText.grotesk(size: 13.5, weight: FontWeight.w500, color: tone.ink),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tierDescription(BotDifficultyTier tier) {
    return WBCard(
      tone: tier.tone,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Icon(tier.icon, size: 20, color: tier.tone.text),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${tier.label}: ${tier.subtitle}',
              style: WBText.grotesk(size: 14, weight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  /// The topic row.
  Widget _themes() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('MAVZU', style: WBText.caps()),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _themeChip('Mavzusiz', theme == null, () => onThemeChanged(null)),
            for (final option in themes)
              _themeChip(option.name, theme == option.id, () => onThemeChanged(option.id)),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          "Mavzu tanlasangiz, siz ham, bot ham faqat o'sha mavzudagi "
          "so'zlarni o'ynaysiz.",
          style: WBText.grotesk(size: 13.5, height: 1.45, color: WBColors.textA(.62)),
        ),
      ],
    );
  }

  Widget _themeChip(String label, bool selected, VoidCallback onTap) =>
      WBChoiceChip(label: label, selected: selected, onTap: onTap, tone: WBTone.purple);

  Widget _slider(BotDifficultyTier tier) {
    return SliderTheme(
      data: wbSliderTheme(tier.tone),
      child: Slider(
        value: rating.toDouble().clamp(minRating, maxRating),
        min: minRating,
        max: maxRating,
        divisions: ((maxRating - minRating) / step).round(),
        onChanged: (value) => onRatingChanged(value.round()),
      ),
    );
  }
}
