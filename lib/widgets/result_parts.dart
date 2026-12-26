import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../theme.dart';
import 'animated_counter.dart';
import 'confetti_rain.dart';
import 'flame_badge.dart';
import 'post_match_words_sheet.dart';
import 'primary_button.dart';
import 'wb_card.dart';
import 'wb_header.dart';
import 'wb_tiles.dart';
import 'whole_words.dart';

// The pieces of the four screens a duel ends on: won and lost, alone and in a
// pair.

/// The cards in the middle and the ways off along the bottom. The cards scroll
/// on a phone too short to hold them; the buttons never leave the screen.
class ResultLayout extends StatelessWidget {
  const ResultLayout({super.key, required this.cards, required this.actions, this.confetti = false});

  final List<Widget> cards;
  final List<Widget> actions;
  final bool confetti;

  static List<Widget> _spaced(List<Widget> children, double gap) => [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) SizedBox(height: gap),
          child,
        ],
      ];

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Column(
          children: [
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _spaced(cards, 12),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: Column(children: _spaced(actions, 10)),
            ),
          ],
        ),
        // Over the cards rather than under them: the big one is solid, and
        // would hide most of the rain.
        if (confetti) Positioned.fill(child: ConfettiRain()),
      ],
    );
  }
}

/// The card that says how the duel went: a picture, a line, and what it did to
/// the rating.
class ResultHero extends StatelessWidget {
  const ResultHero({
    super.key,
    required this.tone,
    required this.icon,
    required this.iconTone,
    required this.label,
    required this.title,
    required this.delta,
    required this.ratingBefore,
    required this.ratingAfter,
    this.rated = true,
    this.practice = false,
  });

  final WBTone tone;
  final IconData icon;
  final WBTone iconTone;
  final String label;
  final String title;
  final int delta;
  final int ratingBefore;
  final int ratingAfter;

  /// An unrated duel says so on the plate: "+0" there would look like a bug.
  final bool rated;

  /// Whether it was unrated because it was played against the bot.
  final bool practice;

  @override
  Widget build(BuildContext context) {
    final number = WBText.mono(size: 46, weight: FontWeight.w700, color: tone.onWhite, height: 1.05);

    return WBCard(
      tone: tone,
      solid: true,
      radius: 28,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      child: Column(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: reducedMotion(context) ? 1 : 0, end: 1),
            duration: const Duration(milliseconds: 800),
            curve: Curves.elasticOut,
            builder: (context, t, child) => Transform.scale(scale: t, child: child),
            child: Transform.rotate(
              angle: -.07,
              child: WBIconTile(icon: icon, tone: iconTone, size: 92),
            ),
          ),
          const SizedBox(height: 18),
          Text(label, style: WBText.caps(size: 14, color: tone.ink)),
          const SizedBox(height: 5),
          Text(
            title,
            textAlign: TextAlign.center,
            style: WBText.title(size: 33, color: tone.ink),
          ),
          const SizedBox(height: 16),
          Container(
            constraints: const BoxConstraints(minWidth: 190),
            padding: const EdgeInsets.fromLTRB(22, 11, 22, 11),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
            child: Column(
              children: [
                rated
                    ? AnimatedCounter(
                        value: delta,
                        prefix: delta > 0 ? '+' : '',
                        style: number,
                        duration: const Duration(milliseconds: 900),
                      )
                    : Text('—', style: number),
                const SizedBox(height: 2),
                Text(
                  rated
                      ? '$ratingBefore → $ratingAfter'
                      : "${practice ? 'Mashq jangi' : 'Reytingsiz jang'} · reyting o'zgarmadi",
                  textAlign: TextAlign.center,
                  // On the plate's own white, whichever palette is behind it.
                  style: (rated ? WBText.mono : WBText.grotesk)(
                    size: 14.5,
                    weight: FontWeight.w600,
                    color: WBTone.silver.onWhite,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// How the player did, in three numbers.
class ResultStats extends StatelessWidget {
  const ResultStats({super.key, required this.words, required this.average, required this.newWords});

  final int words;
  final String average;
  final int newWords;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _ResultStat(tone: WBTone.blue, number: words, label: "so'z")),
          const SizedBox(width: 10),
          Expanded(child: _ResultStat(tone: WBTone.purple, text: average, label: "o'rtacha")),
          const SizedBox(width: 10),
          Expanded(child: _ResultStat(tone: WBTone.teal, number: newWords, label: "yangi so'z")),
        ],
      ),
    );
  }
}

class _ResultStat extends StatelessWidget {
  const _ResultStat({required this.tone, this.number, this.text, required this.label});

  final WBTone tone;

  /// Counts up from nothing; [text] is shown as it is.
  final int? number;
  final String? text;
  final String label;

  @override
  Widget build(BuildContext context) {
    final style = WBText.mono(size: 23, weight: FontWeight.w700, color: tone.text, height: 1.15);
    return WBCard(
      tone: tone,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: number == null
                ? Text(text ?? '—', style: style)
                : AnimatedCounter(value: number!, style: style, duration: const Duration(milliseconds: 650)),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: WBText.grotesk(size: 13, weight: FontWeight.w600, color: WBColors.textA(.72)),
          ),
        ],
      ),
    );
  }
}

/// The streak after a win: a day longer, and what it takes to keep it.
class ResultStreakCard extends StatelessWidget {
  const ResultStreakCard({super.key, required this.days});

  final int days;

  @override
  Widget build(BuildContext context) {
    final tone = WBTone.orange;
    return WBCard(
      tone: tone,
      padding: const EdgeInsets.fromLTRB(16, 12, 18, 12),
      child: Row(
        children: [
          FlameIcon(width: 27, height: 36),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$days kunlik streak',
                  style: WBText.grotesk(size: 16.5, weight: FontWeight.w700, height: 1.25),
                ),
                Text(
                  "Ertaga ham o'yna — saqlanib qoladi",
                  style: WBText.grotesk(size: 13, height: 1.3, color: WBColors.textA(.72)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          AnimatedCounter(
            value: days,
            style: WBText.mono(size: 24, weight: FontWeight.w700, color: tone.text),
            duration: const Duration(milliseconds: 700),
          ),
        ],
      ),
    );
  }
}

/// The two things a lost duel leaves behind: the streak, which it does not cost,
/// and the letter to be ready for next time.
class ResultLessons extends StatelessWidget {
  const ResultLessons({super.key, required this.streakDays, required this.stuckLetter, required this.hints});

  final int streakDays;
  final String? stuckLetter;
  final List<String> hints;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        WBCard(
          tone: WBTone.orange,
          padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
          child: Row(
            children: [
              // The day already counted: the flame stands still.
              FlameIcon(width: 21, height: 28, animate: false),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Streak saqlandi · $streakDays kun',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 16, weight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              WBPill(label: 'OK', tone: WBTone.green, solid: true, icon: Icons.check_rounded, size: 13),
            ],
          ),
        ),
        const SizedBox(height: 12),
        WBCard(
          tone: WBTone.teal,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('SEN QOTIB QOLGAN HARF', style: WBText.caps(color: WBTone.teal.text)),
              const SizedBox(height: 10),
              Row(
                children: [
                  LetterTile(letter: stuckLetter ?? '?', tone: WBTone.teal, size: 50),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      hints.isEmpty
                          ? "Keyingi safar tayyor bo'l"
                          : "${hints.join(' · ')} — keyingi safar tayyor bo'l",
                      style: WBText.grotesk(size: 15, height: 1.4, weight: FontWeight.w500),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Biz" (the player and their partner) against "ular" (the two opponents) —
/// the one piece of framing a 2v2 result needs that a 1v1 one never did.
class ResultTeams extends StatelessWidget {
  const ResultTeams({super.key, required this.me, required this.result});

  final UserDto? me;
  final TeamFinishedDuel result;

  @override
  Widget build(BuildContext context) {
    // In the colours the four had on the board.
    Widget pair(String first, WBTone firstTone, String second, WBTone secondTone) => SizedBox(
          width: 74,
          height: 40,
          child: Stack(
            children: [
              Positioned(left: 34, child: WBAvatar(initial: second, tone: secondTone, size: 40)),
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: WBColors.bgSurface, width: 3, strokeAlign: BorderSide.strokeAlignOutside),
                ),
                child: WBAvatar(initial: first, tone: firstTone, size: 40),
              ),
            ],
          ),
        );

    final side = WBText.grotesk(size: 15, weight: FontWeight.w700, letterSpacing: .03);
    return WBCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          pair(me?.initial ?? '?', WBTone.blue, result.partner.initial, WBTone.teal),
          const SizedBox(width: 10),
          Text('BIZ', style: side),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: WholeWords(
                child: Text(
                  'vs',
                  textAlign: TextAlign.center,
                  style: WBText.grotesk(size: 15, weight: FontWeight.w600, color: WBColors.textA(.62)),
                ),
              ),
            ),
          ),
          Text('ULAR', style: side),
          const SizedBox(width: 10),
          pair(result.opponentOne.initial, WBTone.rose, result.opponentTwo.initial, WBTone.orange),
        ],
      ),
    );
  }
}

/// Opens the word-by-word breakdown of the duel.
class ResultWordsButton extends StatelessWidget {
  const ResultWordsButton({super.key, required this.words});

  final List<ChainWord> words;

  @override
  Widget build(BuildContext context) => WBButton.quiet(
        key: const ValueKey('post_match_words_button'),
        onTap: () {
          SoundEffects.instance.playTap();
          PostMatchWordsSheet.show(context, words: words);
        },
        tone: WBTone.blue,
        icon: Icons.format_list_bulleted_rounded,
        label: words.isNotEmpty ? "So'zlar tahlili (${words.length})" : "So'zlar tahlili",
        height: 50,
        fontSize: 15.5,
      );
}

/// The two ways off a won duel, side by side: the footer keeps the height it
/// would have with either of them alone.
class ResultWinActions extends StatelessWidget {
  const ResultWinActions({super.key, required this.onRematch, required this.onHome});

  final VoidCallback onRematch;
  final VoidCallback onHome;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: WBButton(
            onTap: () {
              SoundEffects.instance.playTap();
              onRematch();
            },
            tone: WBTone.green,
            label: "Yana o'ynash",
            height: 58,
            fontSize: 18,
          ),
        ),
        const SizedBox(width: 10),
        WBSquareButton(
          icon: Icons.home_rounded,
          iconSize: 26,
          size: 58,
          onTap: () {
            SoundEffects.instance.playTap();
            onHome();
          },
          semanticLabel: 'Bosh sahifa',
        ),
      ],
    );
  }
}

/// The ways off a lost duel: the rematch first, then the two that are not
/// another duel, side by side, so the way home costs the footer no extra height.
class ResultLoseActions extends StatelessWidget {
  const ResultLoseActions({
    super.key,
    required this.rematchLabel,
    required this.onRematch,
    required this.onHome,
    required this.onPractice,
  });

  final String rematchLabel;
  final VoidCallback onRematch;
  final VoidCallback onHome;
  final VoidCallback onPractice;

  @override
  Widget build(BuildContext context) {
    void Function() tapped(VoidCallback action) => () {
          SoundEffects.instance.playTap();
          action();
        };

    return Column(
      children: [
        WBButton(
          onTap: tapped(onRematch),
          tone: WBTone.green,
          label: rematchLabel,
          height: 58,
          fontSize: 18,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: WBButton.quiet(onTap: tapped(onHome), label: 'Bosh sahifaga', height: 52, fontSize: 15.5),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: WBButton.quiet(
                onTap: tapped(onPractice),
                tone: WBTone.teal,
                label: 'Mashq qilaman',
                height: 52,
                fontSize: 15.5,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
