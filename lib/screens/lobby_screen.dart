import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/duel_models.dart';
import '../api/models.dart';
import '../api/tournament_models.dart';
import '../theme.dart';
import '../utils/match_format.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/flame_badge.dart';
import '../widgets/primary_button.dart';
import '../widgets/provisional_badge.dart';
import '../widgets/streak_milestone_tracker.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_tiles.dart';
import '../widgets/whole_words.dart';

/// The home screen: who is playing, the one big green card that starts a duel,
/// the week's streak, and a card for every other way to play.
///
/// Each way to play has a colour of its own, and keeps it on the screen it
/// opens: green for the duel, purple for the bot, blue for friends, teal for
/// practice, yellow for tournaments, orange for the streak.
class LobbyScreen extends StatelessWidget {
  const LobbyScreen({
    super.key,
    required this.user,
    required this.onlineCount,
    required this.friendRequestCount,
    required this.friendsOnlineCount,
    required this.incoming,
    required this.onStartMatch,
    required this.onBotBattle,
    required this.onFriends,
    required this.onPractice,
    required this.onIncoming,
    required this.onBoard,
    required this.onProfile,
    this.tournamentInvite,
    this.tournamentMatchReady,
    this.activeTournament,
    this.onOpenTournamentInvite,
    this.onStartTournamentMatch,
    this.onOpenTournamentBracket,
    this.onOpenTournamentsBrowse,
    this.teamPartner,
    this.onStartTeamQueue,
    this.onCancelTeam,
    this.incomingTeam,
    this.onIncomingTeam,
    this.previousTab,
  });

  /// Null only in the moment between login and the first `hello` frame.
  final UserDto? user;
  final int onlineCount;
  final int friendRequestCount;
  final int friendsOnlineCount;

  /// A live challenge from a friend, shown as a card under the ways to play.
  final PendingInvite? incoming;

  /// A tournament invite waiting for Accept/Decline.
  final TournamentInvite? tournamentInvite;

  /// This player's own tournament match, filled and waiting for "Boshlash".
  final TournamentMatchPrompt? tournamentMatchReady;

  /// A tournament being played right now — the opt-in spectator card, shown
  /// only when neither of the two above applies.
  final TournamentSummary? activeTournament;

  /// Which tab the previous screen highlighted, so the bar can animate.
  final WBTab? previousTab;
  final VoidCallback onStartMatch;

  /// The other way into a duel: a bot, at a strength the player picks.
  final VoidCallback onBotBattle;

  final VoidCallback onFriends;
  final VoidCallback onPractice;
  final VoidCallback onIncoming;
  final VoidCallback onBoard;
  final VoidCallback onProfile;
  final VoidCallback? onOpenTournamentInvite;
  final VoidCallback? onStartTournamentMatch;
  final VoidCallback? onOpenTournamentBracket;

  /// The lobby's own entry point into the full paginated tournament list.
  final VoidCallback? onOpenTournamentsBrowse;

  /// The friend this player has formed a 2v2 team with.
  final UserDto? teamPartner;
  final VoidCallback? onStartTeamQueue;
  final VoidCallback? onCancelTeam;

  /// A team-duel invite waiting for action.
  final PendingTeamInvite? incomingTeam;
  final VoidCallback? onIncomingTeam;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: ColoredBox(color: WBColors.bg),
        ),

        // Everything under the header scrolls, so no phone is too short for it.
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
          child: Column(
            children: [
              _buildHeader(context),
              const SizedBox(height: 6),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    children: [
                      const SizedBox(height: 6),
                      _buildHeroCard(),
                      const SizedBox(height: 12),
                      _buildStreakCard(context),
                      const SizedBox(height: 12),
                      _buildModeCards(),
                      if (incoming != null) ...[
                        const SizedBox(height: 12),
                        _buildIncomingInvite(),
                      ],
                      if (incomingTeam != null) ...[
                        const SizedBox(height: 12),
                        _buildIncomingTeamInvite(),
                      ],
                      if (teamPartner != null) ...[
                        const SizedBox(height: 12),
                        _TeamReadyBanner(
                          partner: teamPartner!,
                          onQueue: onStartTeamQueue,
                          onCancel: onCancelTeam,
                        ),
                      ],
                      if (tournamentInvite != null) ...[
                        const SizedBox(height: 12),
                        _TournamentInviteBanner(
                          invite: tournamentInvite!,
                          onTap: onOpenTournamentInvite,
                        ),
                      ] else if (tournamentMatchReady != null) ...[
                        const SizedBox(height: 12),
                        _TournamentReadyBanner(
                          prompt: tournamentMatchReady!,
                          onTap: onStartTournamentMatch,
                        ),
                      ] else if (activeTournament != null) ...[
                        const SizedBox(height: 12),
                        _TournamentDiscoveryBanner(
                          tournament: activeTournament!,
                          onTap: onOpenTournamentBracket,
                        ),
                      ],
                      const SizedBox(height: 12),
                      _TournamentsBrowseLink(onTap: onOpenTournamentsBrowse),
                      const SizedBox(height: BottomNav.height + 16),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),

        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: BottomNav(
            active: WBTab.home,
            previous: previousTab,
            friendRequestCount: friendRequestCount,
            onHome: () {},
            onFriends: onFriends,
            onBoard: onBoard,
            onProfile: onProfile,
          ),
        ),
      ],
    );
  }

  /// Who is playing, and the two numbers they come back for.
  Widget _buildHeader(BuildContext context) {
    final label = user?.label ?? '…';
    final initial = user?.initial ?? '?';
    final rating = user?.rating ?? 0;
    final streak = user?.streakDays ?? 0;
    final city = user?.city;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Pressable(
            onTap: onProfile,
            pressScale: 0.94,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                WBAvatar(initial: initial, tone: WBTone.blue, size: 46),
                Positioned(
                  right: -3,
                  bottom: -3,
                  child: Container(
                    width: 15,
                    height: 15,
                    decoration: BoxDecoration(
                      color: WBTone.green.fill,
                      shape: BoxShape.circle,
                      border: Border.all(color: WBColors.bg, width: 3),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: onProfile,
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.grotesk(size: 18, weight: FontWeight.w700, letterSpacing: -.01),
                  ),
                  const SizedBox(height: 1),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (city != null) ...[
                        Icon(Icons.location_on_rounded, size: 13, color: WBTone.rose.text),
                        const SizedBox(width: 3),
                      ],
                      Flexible(
                        child: Text(
                          city ?? 'Jangchi',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WBText.grotesk(
                            size: 12.5,
                            weight: FontWeight.w500,
                            color: WBColors.textA(.6),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          _StatChip(
            tone: WBTone.blue,
            icon: Container(
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                color: WBTone.blue.fill,
                borderRadius: BorderRadius.circular(2.5),
              ),
              transform: Matrix4.rotationZ(math.pi / 4),
              transformAlignment: Alignment.center,
            ),
            value: '$rating',
            trailing: (user?.provisional ?? false) ? ProvisionalBadge(size: 9) : null,
            onTap: onProfile,
          ),
          const SizedBox(width: 7),
          _StatChip(
            tone: WBTone.orange,
            icon: FlameIcon(
              width: 13,
              height: 16,
              tier: StreakFlameTier.fromDays(streak),
            ),
            value: '$streak',
            onTap: () => StreakMilestoneTracker.show(context, streakDays: streak),
          ),
        ],
      ),
    );
  }

  /// The way into a duel, and how many people are there to have it with.
  Widget _buildHeroCard() {
    final tone = WBTone.green;
    return WBCard(
      tone: tone,
      solid: true,
      radius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: tone.lip,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          'ONLAYN · $onlineCount',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WBText.grotesk(
                            size: 12,
                            weight: FontWeight.w700,
                            color: tone.ink,
                            letterSpacing: .03,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  '1v1 TEZKOR DUEL',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.caps(size: 12, color: tone.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    WholeWords(
                      child: Text(
                        "So'z jangiga kiring",
                        style: WBText.grotesk(
                          size: 28,
                          weight: FontWeight.w700,
                          color: tone.ink,
                          height: 1.06,
                          letterSpacing: -.025,
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      'Teng darajali raqib bilan jonli 15 soniyali navbat',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: WBText.grotesk(
                        size: 13.5,
                        weight: FontWeight.w500,
                        color: tone.ink,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              LetterPile.word(width: 116, height: 106),
            ],
          ),
          const SizedBox(height: 14),
          WBButton.white(
            onTap: onStartMatch,
            tone: tone,
            icon: Icons.bolt_rounded,
            label: 'JANG BOSHLASH',
            height: 58,
            fontSize: 18,
          ),
        ],
      ),
    );
  }

  /// How far into the week the streak has got.
  Widget _buildStreakCard(BuildContext context) {
    final streak = user?.streakDays ?? 0;
    final progressInTier = streak > 0 ? (streak % 7 == 0 ? 7 : streak % 7) : 0;

    return WBCard(
      onTap: () => StreakMilestoneTracker.show(context, streakDays: streak),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          WBIconTile(icon: Icons.local_fire_department_rounded, tone: WBTone.orange, size: 46),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '7 KUNLIK SERIYA',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WBText.caps(color: WBColors.textA(.7)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$progressInTier / 7 KUN',
                      style: WBText.grotesk(size: 13, weight: FontWeight.w700, color: WBTone.orange.text),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (var i = 0; i < 7; i++) ...[
                      if (i > 0) const SizedBox(width: 5),
                      Expanded(
                        child: Container(
                          height: 11,
                          decoration: BoxDecoration(
                            // The seventh day is the one that pays out.
                            color: i >= progressInTier
                                ? WBColors.border
                                : (i == 6 ? WBTone.yellow : WBTone.orange).fill,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(Icons.chevron_right_rounded, size: 24, color: WBColors.textA(.5)),
        ],
      ),
    );
  }

  /// The other ways to play: the bot across the full width, then friends and
  /// practice side by side.
  Widget _buildModeCards() {
    final bot = WBTone.purple;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        WBCard(
          tone: bot,
          onTap: onBotBattle,
          padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
          child: Row(
            children: [
              WBIconTile(icon: Icons.smart_toy_rounded, tone: bot, size: 52),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Bot bilan jang',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WBText.grotesk(size: 17.5, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'AI daraja · oson / qiyin',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WBText.grotesk(size: 13, weight: FontWeight.w500, color: WBColors.textA(.7)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _ActionTag(label: 'Tanlash', tone: bot),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _SplitModeCard(
                icon: Icons.people_alt_rounded,
                tone: WBTone.blue,
                title: "Do'stlar",
                subtitle: '$friendsOnlineCount onlayn',
                live: friendsOnlineCount > 0,
                onTap: onFriends,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _SplitModeCard(
                icon: Icons.menu_book_rounded,
                tone: WBTone.teal,
                title: 'Mashq',
                subtitle: 'Solo rejim',
                onTap: onPractice,
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// A friend asking for a duel right now.
  Widget _buildIncomingInvite() {
    return _LobbyBannerCard(
      onTap: onIncoming,
      tone: WBTone.green,
      leading: WBAvatar(initial: incoming!.user.initial, tone: WBTone.green),
      title: '${incoming!.user.label} seni chaqirmoqda',
      subtitle: "do'stlik jangi · javob ber",
      trailing: _ActionTag(label: "Ko'rish", tone: WBTone.green),
    );
  }

  /// A friend asking for a partner in a 2v2.
  Widget _buildIncomingTeamInvite() {
    return _LobbyBannerCard(
      onTap: onIncomingTeam,
      tone: WBTone.indigo,
      leading: WBAvatar(initial: incomingTeam!.user.initial, tone: WBTone.indigo),
      title: '${incomingTeam!.user.label} jamoaga taklif qilmoqda',
      subtitle: '2v2 jamoa taklifi · javob ber',
      trailing: _ActionTag(label: "Ko'rish", tone: WBTone.indigo),
    );
  }
}

/// One of the numbers in the header, with the thing it counts drawn beside it.
class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.tone,
    required this.icon,
    required this.value,
    this.trailing,
    required this.onTap,
  });
  final WBTone tone;
  final Widget icon;
  final String value;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      pressScale: 0.95,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: WBColors.bgSurface,
          border: Border.all(color: WBColors.border, width: 2),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(width: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: WBText.grotesk(size: 15, weight: FontWeight.w700, color: tone.text),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 5),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Half a row: a coloured tile with its name under it.
class _SplitModeCard extends StatelessWidget {
  const _SplitModeCard({
    required this.icon,
    required this.tone,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.live = false,
  });

  final IconData icon;
  final WBTone tone;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  /// Puts the green "someone is there" dot before [subtitle].
  final bool live;

  @override
  Widget build(BuildContext context) {
    return WBCard(
      tone: tone,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              WBIconTile(icon: icon, tone: tone, size: 48),
              Icon(Icons.chevron_right_rounded, size: 24, color: tone.text),
            ],
          ),
          const SizedBox(height: 11),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: WBText.grotesk(size: 17.5, weight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              if (live) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: WBTone.green.fill, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 13, weight: FontWeight.w500, color: WBColors.textA(.7)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Something that wants an answer, washed in the colour of what it is about.
class _LobbyBannerCard extends StatelessWidget {
  const _LobbyBannerCard({
    required this.tone,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.extraLine,
    this.deadline,
    this.onTap,
  });

  final WBTone tone;
  final Widget leading;
  final String title;
  final String subtitle;
  final String? extraLine;

  /// Until when what the card offers can be had.
  final String? deadline;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return WBCard(
      tone: tone,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WholeWords(
                  child: Text(
                    title,
                    // The name comes first and what they want second, so a single
                    // line would cut off the half that says why this card is here.
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.grotesk(size: 15, weight: FontWeight.w700, height: 1.2),
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 12.5, color: WBColors.textA(.7)),
                ),
                if (extraLine != null)
                  Text(
                    extraLine!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WBText.grotesk(size: 12.5, color: WBColors.textA(.7)),
                  ),
                if (deadline != null)
                  Text(
                    deadline!,
                    style: WBText.grotesk(size: 12.5, weight: FontWeight.w700, color: tone.text),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }
}

/// What tapping a card does, drawn as a small button. Not one itself — the
/// whole card is the target.
class _ActionTag extends StatelessWidget {
  const _ActionTag({required this.label, required this.tone});

  final String label;
  final WBTone tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
      decoration: BoxDecoration(
        color: tone.fill,
        borderRadius: BorderRadius.circular(12),
        border: Border(bottom: BorderSide(color: tone.lip, width: 3)),
      ),
      child: Text(
        label,
        style: WBText.grotesk(size: 13.5, weight: FontWeight.w700, color: tone.ink),
      ),
    );
  }
}

/// "You've formed a 2v2 team" banner.
class _TeamReadyBanner extends StatelessWidget {
  const _TeamReadyBanner({required this.partner, required this.onQueue, required this.onCancel});

  final UserDto partner;
  final VoidCallback? onQueue;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return _LobbyBannerCard(
      tone: WBTone.indigo,
      leading: WBAvatar(initial: partner.initial, tone: WBTone.indigo),
      title: '${partner.label} bilan jamoa tayyor',
      subtitle: '2v2 raqib jamoa qidirasiz',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          WBButton.quiet(
            onTap: onCancel,
            width: 40,
            height: 40,
            radius: 13,
            padding: EdgeInsets.zero,
            semanticLabel: 'Jamoani bekor qilish',
            child: const Icon(Icons.close_rounded, size: 18),
          ),
          const SizedBox(width: 7),
          WBButton(
            onTap: onQueue,
            tone: WBTone.indigo,
            label: 'Navbat',
            width: null,
            height: 40,
            radius: 13,
            fontSize: 14,
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
        ],
      ),
    );
  }
}

/// "You've been invited to a tournament" banner.
class _TournamentInviteBanner extends StatelessWidget {
  const _TournamentInviteBanner({required this.invite, required this.onTap});

  final TournamentInvite invite;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return _LobbyBannerCard(
      onTap: onTap,
      tone: WBTone.yellow,
      leading: WBIconTile(icon: Icons.emoji_events_rounded, tone: WBTone.yellow),
      title: invite.name,
      subtitle: invite.isTeam
          ? '2v2 turnir taklifi · ${invite.size} jamoa'
          : "turnir taklifi · ${invite.size} o'yinchi",
      trailing: _ActionTag(label: "Ko'rish", tone: WBTone.yellow),
    );
  }
}

/// "Your tournament match is ready" banner. Green rather than the tournaments'
/// yellow: this one starts a duel.
class _TournamentReadyBanner extends StatelessWidget {
  const _TournamentReadyBanner({required this.prompt, required this.onTap});

  final TournamentMatchPrompt prompt;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final opponent = prompt.opponent;
    final opponentPartner = prompt.opponentPartner;
    final partner = prompt.partner;
    final deadline = prompt.deadline;
    final opponentLabel = opponent == null
        ? null
        : opponentPartner == null
            ? opponent.label
            : '${opponent.label} + ${opponentPartner.label}';
    return _LobbyBannerCard(
      onTap: onTap,
      tone: WBTone.green,
      leading: WBAvatar(initial: opponent?.initial ?? '?', tone: WBTone.rose),
      title: opponentLabel == null ? 'Turnir jangi tayyor' : '$opponentLabel bilan turnir jangi tayyor',
      subtitle: '${prompt.tournamentName} · ${prompt.roundLabel}',
      extraLine: partner == null ? null : 'juftingiz: ${partner.label}',
      deadline: deadline == null ? null : MatchFormat.deadline(deadline),
      trailing: _ActionTag(label: 'Boshlash', tone: WBTone.green),
    );
  }
}

/// "A tournament is being played" spectator banner.
class _TournamentDiscoveryBanner extends StatelessWidget {
  const _TournamentDiscoveryBanner({required this.tournament, required this.onTap});

  final TournamentSummary tournament;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return WBCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(Icons.visibility_rounded, size: 20, color: WBTone.yellow.text),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${tournament.name} · jonli bracket',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: WBText.grotesk(size: 14, weight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            "Ko'rish",
            style: WBText.grotesk(size: 13.5, weight: FontWeight.w700, color: WBTone.yellow.text),
          ),
        ],
      ),
    );
  }
}

/// The way into the full list of tournaments.
class _TournamentsBrowseLink extends StatelessWidget {
  const _TournamentsBrowseLink({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tone = WBTone.yellow;
    return WBCard(
      tone: tone,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          WBIconTile(icon: Icons.emoji_events_rounded, tone: tone, size: 46),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Turnirlar',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 17.5, weight: FontWeight.w700),
                ),
                const SizedBox(height: 1),
                Text(
                  "Barchasini ko'rish",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 13, weight: FontWeight.w500, color: WBColors.textA(.7)),
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, size: 24, color: tone.text),
        ],
      ),
    );
  }
}
