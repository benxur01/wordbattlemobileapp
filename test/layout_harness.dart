import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:word_battle/api/duel_models.dart';
import 'package:word_battle/api/models.dart';
import 'package:word_battle/api/tournament_models.dart';
import 'package:word_battle/audio/sound_effects.dart';
import 'package:word_battle/models.dart';
import 'package:word_battle/theme.dart';
import 'package:word_battle/screens/blocked_users_screen.dart';
import 'package:word_battle/screens/board_screen.dart';
import 'package:word_battle/screens/bot_battle_screen.dart';
import 'package:word_battle/screens/duel_screen.dart';
import 'package:word_battle/screens/friends_screen.dart';
import 'package:word_battle/screens/history_screen.dart';
import 'package:word_battle/screens/incoming_screen.dart';
import 'package:word_battle/screens/invite_screen.dart';
import 'package:word_battle/screens/loading_screen.dart';
import 'package:word_battle/screens/lobby_screen.dart';
import 'package:word_battle/screens/lose_screen.dart';
import 'package:word_battle/screens/matchmaking_screen.dart';
import 'package:word_battle/screens/onboarding1_screen.dart';
import 'package:word_battle/screens/onboarding2_screen.dart';
import 'package:word_battle/screens/organize_tournament_manage_screen.dart';
import 'package:word_battle/screens/practice_screen.dart';
import 'package:word_battle/screens/profile_screen.dart';
import 'package:word_battle/screens/session_replaced_screen.dart';
import 'package:word_battle/screens/team_duel_screen.dart';
import 'package:word_battle/screens/team_incoming_screen.dart';
import 'package:word_battle/screens/team_invite_screen.dart';
import 'package:word_battle/screens/team_lose_screen.dart';
import 'package:word_battle/screens/team_queue_screen.dart';
import 'package:word_battle/screens/team_win_screen.dart';
import 'package:word_battle/screens/tournament_bracket_screen.dart';
import 'package:word_battle/screens/win_screen.dart';
import 'package:word_battle/widgets/app_canvas.dart';
import 'package:word_battle/widgets/terms_consent.dart';

/// The test phone: Infinix X6833B, 1080×2460 @480dpi → 360×784dp logical,
/// 36dp status bar. Every screen is pumped at that size, and again with the
/// keyboard open, so a RenderFlex overflow shows up here rather than as black
/// and yellow stripes on the device.
const phone = Size(360, 784);
const _statusBar = 36.0;
const keyboard = 320.0;

/// [screen] in the app's own frame, on a phone of [size] whose owner has set
/// their text to [textScale].
Widget canvas(Widget screen, {Size size = phone, double keyboardInset = 0, double textScale = 1}) {
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      padding: const EdgeInsets.only(top: _statusBar),
      viewPadding: const EdgeInsets.only(top: _statusBar),
      viewInsets: EdgeInsets.only(bottom: keyboardInset),
      textScaler: TextScaler.linear(textScale),
    ),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: WBTheme.isLight ? Brightness.light : Brightness.dark,
          scaffoldBackgroundColor: WBColors.bg,
        ),
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: AppCanvas(child: screen),
        ),
      ),
    ),
  );
}

// ---- fixtures shaped exactly like the server's JSON ----

UserDto _user(int id, String nickname, {int rating = 1284, String? city, int streak = 0}) => UserDto(
      id: id,
      nickname: nickname,
      displayName: nickname,
      initial: nickname.substring(0, 1).toUpperCase(),
      city: city,
      rating: rating,
      streakDays: streak,
    );

final _me = _user(1, 'jasur_07', city: 'Andijon', streak: 7);
final _opponent = _user(2, 'malika_x', rating: 1301, city: 'Toshkent');

/// The picker's topic row, shaped like `GET /api/themes`.
const _themes = [
  WordThemeDto(id: 'animals', name: 'Hayvonlar'),
  WordThemeDto(id: 'food', name: 'Ovqat'),
  WordThemeDto(id: 'nature', name: 'Tabiat'),
  WordThemeDto(id: 'sports', name: 'Sport'),
  WordThemeDto(id: 'technology', name: 'Texnologiya'),
  WordThemeDto(id: 'travel', name: 'Sayohat'),
  WordThemeDto(id: 'body', name: "Tana va sog'liq"),
  WordThemeDto(id: 'jobs', name: 'Kasblar'),
];

DuelView _duel({
  bool yourTurn = true,
  int timeLeftMs = 12000,
  bool thinking = false,
  String? theme,
  bool rated = true,
}) =>
    DuelView(
      duelId: 'duel-1',
      opponent: _opponent,
      rated: rated,
      theme: theme,
      chain: const [
        ChainWord(word: 'battle', mine: false, spentMs: 0),
        ChainWord(word: 'elephant', mine: true, spentMs: 2400),
        ChainWord(word: 'tomorrow', mine: false, spentMs: 1900),
      ],
      yourTurn: yourTurn,
      needLetter: 'W',
      substitutedFrom: null,
      substitutionReason: null,
      timeLeftMs: timeLeftMs,
      turnSeconds: 15,
      yourWords: 1,
      opponentWords: 1,
      opponentThinking: thinking,
    );

/// The chain has run into a rare letter, so the server handed over the one
/// before it and the screen has to say why. Paired with a rejection because
/// that is the tallest the input bar ever gets: note and error at once.
final _substitutedDuel = DuelView(
  duelId: 'duel-1',
  opponent: _opponent,
  rated: true,
  theme: null,
  chain: const [
    ChainWord(word: 'battle', mine: false, spentMs: 0),
    ChainWord(word: 'elephant', mine: true, spentMs: 2400),
    ChainWord(word: 'tomorrow', mine: false, spentMs: 1900),
    ChainWord(word: 'wax', mine: true, spentMs: 2100),
  ],
  yourTurn: false,
  needLetter: 'A',
  substitutedFrom: 'X',
  substitutionReason: 'rare_letter',
  timeLeftMs: 9000,
  turnSeconds: 15,
  yourWords: 2,
  opponentWords: 1,
  opponentThinking: true,
);

/// The bot practice, the only duel with power-ups on the board. Everything they
/// can put in the input bar at once: the four buttons with a charge already
/// spent, the words the hint offered, and the note for a letter the player
/// skipped themselves — under a clock longer than the turn, which is what added
/// time looks like.
final _botDuel = DuelView(
  duelId: 'duel-2',
  opponent: _user(-1, 'wordbot', rating: 900),
  rated: false,
  theme: null,
  chain: const [
    ChainWord(word: 'battle', mine: false, spentMs: 0),
    ChainWord(word: 'elephant', mine: true, spentMs: 2400),
    ChainWord(word: 'tomorrow', mine: false, spentMs: 1900),
  ],
  yourTurn: true,
  needLetter: 'W',
  substitutedFrom: 'O',
  substitutionReason: 'power_up',
  timeLeftMs: 21000,
  turnSeconds: 15,
  yourWords: 1,
  opponentWords: 2,
  opponentThinking: false,
);

const _win = FinishedDuel(
  duelId: 'duel-1',
  won: true,
  reason: 'words_limit',
  rated: true,
  delta: 24,
  ratingBefore: 1284,
  ratingAfter: 1308,
  chainLength: 9,
  yourWords: 5,
  averageMs: 2400,
  newWords: 3,
  streakDays: 8,
  stuckLetter: null,
  hints: [],
  opponentId: 2,
  opponentIsBot: false,
);

const _lose = FinishedDuel(
  duelId: 'duel-1',
  won: false,
  reason: 'timeout',
  rated: true,
  delta: -18,
  ratingBefore: 1284,
  ratingAfter: 1266,
  chainLength: 6,
  yourWords: 3,
  averageMs: 4100,
  newWords: 1,
  streakDays: 7,
  stuckLetter: 'Y',
  hints: ['yellow', 'yesterday', 'young'],
  opponentId: 2,
  opponentIsBot: false,
);

final _profile = ProfileDto(
  user: _me,
  globalRank: 247,
  battles: 128,
  wins: 91,
  winPercent: 71,
  longestChain: 24,
  wordsLearned: 412,
  streakDays: 7,
  weeklyDelta: 42,
  ratingHistory: [
    for (var i = 0; i < 10; i++) RatingPoint(DateTime(2026, 7, 1 + i * 3), 1200 + i * 9),
  ],
  badges: const [
    BadgeDto(code: 'first_battle', label: 'Ilk jang', unlocked: true, progress: 1, target: 1),
    BadgeDto(code: 'streak_7', label: '7 kun', unlocked: true, progress: 7, target: 7),
    BadgeDto(code: 'wins_50', label: "50 g'alaba", unlocked: true, progress: 50, target: 50),
    BadgeDto(code: 'chain_20', label: '20 zanjir', unlocked: true, progress: 24, target: 20),
    BadgeDto(code: 'rating_1500', label: '1500', unlocked: false, progress: 1284, target: 1500),
    BadgeDto(code: 'streak_30', label: '30 kun', unlocked: false, progress: 7, target: 30),
    BadgeDto(code: 'friend_top', label: "Do'st №1", unlocked: false, progress: 0, target: 1),
    BadgeDto(code: 'words_1000', label: "1000 so'z", unlocked: false, progress: 412, target: 1000),
  ],
);

final _board = LeaderboardDto(
  rows: [
    LeaderboardRow(rank: 1, user: _opponent, self: false),
    LeaderboardRow(rank: 2, user: _user(3, 'sardor.eng', rating: 1740, city: 'Samarqand'), self: false),
    LeaderboardRow(rank: 3, user: _user(4, 'nodira_w', rating: 1703, city: "Farg'ona"), self: false),
    LeaderboardRow(rank: 246, user: _user(5, 'aziza.m', rating: 1291, city: 'Andijon'), self: false),
    LeaderboardRow(rank: 247, user: _me, self: true),
  ],
  me: LeaderboardRow(rank: 247, user: _me, self: true),
);

final _friends = [
  FriendDto(user: _user(6, 'otabek_z', rating: 1188), online: true, inBattle: false),
  FriendDto(user: _user(7, 'aziza.m', rating: 1291), online: true, inBattle: true),
  FriendDto(
    user: _user(8, 'shahzod.b', rating: 1102),
    online: false,
    inBattle: false,
    lastSeenAt: DateTime.now().subtract(const Duration(hours: 2)),
  ),
];

final _requests = [
  FriendRequestDto(id: 1, user: _user(9, 'nodira_w', rating: 1703), mutualFriends: 2),
  FriendRequestDto(id: 2, user: _user(10, 'sardor.eng', rating: 1740), mutualFriends: 3),
];

final _invite = PendingInvite(inviteId: 'inv-1', user: _user(6, 'otabek_z', rating: 1188), secondsLeft: 12);

// ---- team-duel fixtures ----

final _partner = _user(20, 'sherik_a', rating: 1350, city: 'Buxoro');
final _oppOne = _user(21, 'raqib_bir', rating: 1290);
final _oppTwo = _user(22, 'raqib_ikki', rating: 1410);

TeamDuelView _teamDuel({bool yourTurn = true, int timeLeftMs = 12000, bool rated = true}) => TeamDuelView(
      duelId: 'team-duel-1',
      partner: _partner,
      opponentOne: _oppOne,
      opponentTwo: _oppTwo,
      rated: rated,
      seedWord: 'battle',
      chain: [
        TeamChainWord(word: 'elephant', playerId: _oppOne.id, mine: false, ally: false, spentMs: 1800),
        TeamChainWord(word: 'tomorrow', playerId: _me.id, mine: true, ally: false, spentMs: 2200),
        TeamChainWord(word: 'wildlife', playerId: _partner.id, mine: false, ally: true, spentMs: 1900),
      ],
      yourTurn: yourTurn,
      turnPlayerId: yourTurn ? _me.id : _oppTwo.id,
      needLetter: 'E',
      substitutedFrom: null,
      timeLeftMs: timeLeftMs,
      turnSeconds: 15,
      yourWords: 1,
      partnerWords: 1,
      opponentOneWords: 1,
      opponentTwoWords: 0,
    );

/// The tallest the team-duel input bar gets: a rare-letter substitution note
/// stacked with a rejection banner, same pairing as [_substitutedDuel] above.
final _teamSubstitutedDuel = TeamDuelView(
  duelId: 'team-duel-1',
  partner: _partner,
  opponentOne: _oppOne,
  opponentTwo: _oppTwo,
  rated: true,
  seedWord: 'battle',
  chain: [
    TeamChainWord(word: 'elephant', playerId: _oppOne.id, mine: false, ally: false, spentMs: 1800),
    TeamChainWord(word: 'tomorrow', playerId: _me.id, mine: true, ally: false, spentMs: 2200),
    TeamChainWord(word: 'wildlife', playerId: _partner.id, mine: false, ally: true, spentMs: 1900),
    TeamChainWord(word: 'expect', playerId: _me.id, mine: true, ally: false, spentMs: 2100),
  ],
  yourTurn: false,
  turnPlayerId: _oppTwo.id,
  needLetter: 'A',
  substitutedFrom: 'X',
  timeLeftMs: 9000,
  turnSeconds: 15,
  yourWords: 2,
  partnerWords: 1,
  opponentOneWords: 1,
  opponentTwoWords: 0,
);

final _teamInvite = PendingTeamInvite(inviteId: 'team-inv-1', user: _partner, secondsLeft: 12);

final _teamWin = TeamFinishedDuel(
  duelId: 'team-duel-1',
  won: true,
  reason: 'words_limit',
  rated: true,
  delta: 22,
  ratingBefore: 1284,
  ratingAfter: 1306,
  chainLength: 11,
  yourWords: 4,
  averageMs: 2500,
  newWords: 2,
  streakDays: 8,
  stuckLetter: null,
  hints: const [],
  partner: _partner,
  opponentOne: _oppOne,
  opponentTwo: _oppTwo,
);

final _teamLose = TeamFinishedDuel(
  duelId: 'team-duel-1',
  won: false,
  reason: 'timeout',
  rated: true,
  delta: -16,
  ratingBefore: 1284,
  ratingAfter: 1268,
  chainLength: 7,
  yourWords: 3,
  averageMs: 3900,
  newWords: 1,
  streakDays: 7,
  stuckLetter: 'Q',
  hints: const ['quiet', 'quick', 'question'],
  partner: _partner,
  opponentOne: _oppOne,
  opponentTwo: _oppTwo,
);

/// An opponent who has since deleted their account, exactly as the server sends
/// one: the row is anonymised, so there is no nickname left and the name it
/// carries is the label the server puts there instead.
const _deletedOpponent = UserDto(
  id: 13,
  nickname: null,
  displayName: "O'chirilgan akkaunt",
  initial: '?',
  city: null,
  rating: 1200,
  streakDays: 0,
);

/// Every history row shape at once: a win and a loss, all four end reasons, an
/// unrated bot duel, a deleted opponent, the longest name a row can carry and a
/// battle old enough to carry its year — the widest each line can get.
final _history = [
  MatchSummaryDto(
    id: 1,
    opponent: _opponent,
    botOpponent: false,
    won: true,
    rated: true,
    delta: 24,
    ratingAfter: 1308,
    chainLength: 12,
    endReason: 'words_limit',
    finishedAt: DateTime.now().subtract(const Duration(hours: 3)),
  ),
  MatchSummaryDto(
    id: 2,
    opponent: _user(3, 'sardor.eng', rating: 1740),
    botOpponent: false,
    won: false,
    rated: true,
    delta: -18,
    ratingAfter: 1284,
    chainLength: 7,
    endReason: 'timeout',
    finishedAt: DateTime.now().subtract(const Duration(days: 1)),
  ),
  MatchSummaryDto(
    id: 3,
    opponent: _user(-1, 'wordbot', rating: 1200),
    botOpponent: true,
    won: true,
    rated: false,
    delta: 0,
    ratingAfter: 1284,
    chainLength: 9,
    endReason: 'forfeit',
    finishedAt: DateTime.now().subtract(const Duration(days: 4)),
  ),
  MatchSummaryDto(
    id: 4,
    opponent: _deletedOpponent,
    botOpponent: false,
    won: false,
    rated: true,
    delta: -14,
    ratingAfter: 1249,
    chainLength: 5,
    endReason: 'forfeit',
    finishedAt: DateTime.now().subtract(const Duration(days: 6)),
  ),
  MatchSummaryDto(
    id: 5,
    opponent: _user(12, 'shahzod_the_best', rating: 1455),
    botOpponent: false,
    won: false,
    rated: true,
    delta: -21,
    ratingAfter: 1263,
    chainLength: 14,
    endReason: 'no_moves',
    finishedAt: DateTime.utc(2025, 11, 23, 18, 40),
  ),
];

/// The blocked list at its widest: the longest name a row can carry beside the
/// unblock button, and one with no date behind it.
final _blocked = [
  BlockedUserDto(user: _user(30, 'shahzod_the_best', rating: 1455), blockedAt: DateTime.utc(2026, 9, 20)),
  BlockedUserDto(user: _user(31, 'spam_uz', rating: 400)),
];

/// A duel with a person that does not count, whose rating stays as it is.
const _unratedLose = FinishedDuel(
  duelId: 'duel-1',
  won: false,
  reason: 'timeout',
  rated: false,
  delta: 0,
  ratingBefore: 1284,
  ratingAfter: 1284,
  chainLength: 7,
  yourWords: 3,
  averageMs: 3900,
  newWords: 1,
  streakDays: 7,
  stuckLetter: 'Q',
  hints: ['quiet', 'quick', 'question'],
  opponentId: 2,
  opponentIsBot: false,
);

/// The longest a deadline gets to be: any day but these two is a date.
DateTime get _tomorrow {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + 1, 19, 45);
}

TournamentMatchView _match(
  int slot,
  UserDto? one,
  UserDto? two, {
  String status = 'pending',
  int? winner,
  DateTime? deadline,
  bool walkover = false,
  bool team = false,
}) =>
    TournamentMatchView(
      slot: slot,
      id: slot + 1,
      playerOne: one,
      playerTwo: two,
      winnerUserId: winner,
      status: status,
      playerOnePartner: team ? _partner : null,
      playerTwoPartner: team ? _oppOne : null,
      deadline: deadline,
      walkover: walkover,
    );

/// A tournament of four: one half still to be played, the other decided
/// without a duel. Or, once [over], with nobody left to win it.
TournamentDetail _tournament({bool team = false, bool over = false}) => TournamentDetail(
      id: 7,
      name: 'shahzod_the_best turniri',
      size: 4,
      status: over ? 'completed' : 'in_progress',
      totalRounds: 2,
      rounds: [
        TournamentRound(round: 1, matches: [
          over
              ? _match(0, _me, _opponent, status: 'done', walkover: true, team: team)
              : _match(0, _me, _opponent, status: 'ready', deadline: _tomorrow, team: team),
          _match(1, _oppTwo, _user(12, 'shahzod_the_best'),
              status: 'done', winner: over ? null : 12, walkover: true, team: team),
        ]),
        TournamentRound(round: 2, matches: [
          over
              ? _match(0, null, null, status: 'done', walkover: true)
              : _match(0, null, _user(12, 'shahzod_the_best'), team: team),
        ]),
      ],
      champion: null,
      organizer: _opponent,
      visibility: 'private',
      kind: 'friend',
      minRating: null,
      format: team ? 'team' : 'solo',
      championPartner: null,
    );

Widget _readyLobby({bool team = false}) => LobbyScreen(
      user: _me,
      onlineCount: 1248,
      friendRequestCount: 2,
      friendsOnlineCount: 2,
      incoming: null,
      tournamentMatchReady: TournamentMatchPrompt(
        tournamentMatchId: 31,
        tournamentId: 7,
        tournamentName: 'shahzod_the_best turniri',
        round: 1,
        totalRounds: 2,
        opponent: _opponent,
        format: team ? 'team' : 'solo',
        partner: team ? _partner : null,
        opponentPartner: team ? _oppOne : null,
        deadline: _tomorrow,
      ),
      onStartTournamentMatch: () {},
      onStartMatch: () {},
      onBotBattle: () {},
      onFriends: () {},
      onPractice: () {},
      onIncoming: () {},
      onBoard: () {},
      onProfile: () {},
    );

Widget _manage({bool team = false}) => OrganizeTournamentManageScreen(
      tournament: TournamentSummary(
        id: 9,
        name: 'jasur_07 turniri',
        size: 4,
        status: 'open',
        visibility: 'private',
        kind: 'friend',
        acceptedCount: 1,
        minRating: null,
        format: team ? 'team' : 'solo',
      ),
      participants: [
        TournamentParticipantView(
          userId: 2,
          user: _opponent,
          status: 'accepted',
          partnerUserId: team ? _partner.id : null,
          partner: team ? _partner : null,
          partnerStatus: team ? 'invited' : null,
        ),
        TournamentParticipantView(
          userId: 12,
          user: _user(12, 'shahzod_the_best', rating: 1455),
          status: 'declined',
          partnerUserId: team ? _oppOne.id : null,
          partner: team ? _oppOne : null,
          partnerStatus: team ? 'accepted' : null,
        ),
      ],
      busy: false,
      friends: _friends,
      onBack: () {},
      onRefresh: () {},
      onStart: () {},
      onCancel: () {},
      onRemove: (_) {},
      onInvite: (_) {},
    );

/// A duel in which the player's last message is turned down right after it has
/// come on screen, the way it happens.
class _Refused extends StatefulWidget {
  const _Refused(this.build);

  final Widget Function(ChatRefusal? refusal) build;

  @override
  State<_Refused> createState() => _RefusedState();
}

class _RefusedState extends State<_Refused> {
  ChatRefusal? _refusal;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _refusal = const ChatRefusal(
            id: 1,
            text: 'yomon gap',
            reason: "Xabarda odobsiz yoki haqoratli so'z bor, u yuborilmadi",
          ));
    });
  }

  @override
  Widget build(BuildContext context) => widget.build(_refusal);
}

Widget _duelWith({DuelView? duel, ChatRefusal? refusal}) => DuelScreen(
      duel: duel ?? _duel(),
      clock: const AlwaysStoppedAnimation(Duration(seconds: 12)),
      me: _me,
      error: '',
      scrollController: _scroll,
      onSubmit: (_) {},
      chatLog: const [DuelChatMessage(text: 'salom', mine: false)],
      chatRefusal: refusal,
      onSendChat: (_) {},
      onSendReaction: (_) {},
      reaction: null,
      powerUps: const DuelPowerUps(),
      onPowerUp: (_) {},
      onLeave: () {},
      onOpponentActions: (_) {},
    );

Widget _teamDuelWith({TeamDuelView? duel, ChatRefusal? refusal}) => TeamDuelScreen(
      duel: duel ?? _teamDuel(),
      clock: const AlwaysStoppedAnimation(Duration(seconds: 12)),
      me: _me,
      error: '',
      scrollController: _scroll,
      onSubmit: (_) {},
      chatLog: [TeamChatMessage(text: 'salom', sender: _partner.nickname)],
      chatRefusal: refusal,
      onSendChat: (_) {},
      onSendReaction: (_) {},
      reaction: null,
      onLeave: () {},
      onPlayerActions: (_, _) {},
    );

final _scroll = ScrollController();

/// What has to be tapped, in turn, before a screen is in the state its name
/// says.
const _wayTo = {
  'onb1-sign-up': ["Akkountingiz yo'qmi? Ro'yxatdan o'tish"],
  'onb1-sign-up-refused': ["Akkountingiz yo'qmi? Ro'yxatdan o'tish"],
  'google-consent': ['Google'],
  'manage-picking': ['Taklif qilish'],
  'manage-team-picking': ['Taklif qilish'],
  'practice-no-hints': ["O'rta"],
  'profile-password': ["Parolni o'zgartirish"],
};

Future<void> reach(WidgetTester tester, String key) async {
  // A tap would ask the phone's speaker for a sound, which is not there.
  SoundEffects.instance.testPlaybackHandler = (_, _) async {};
  for (final label in _wayTo[key] ?? const <String>[]) {
    // A list builds only what is in view of it.
    for (var i = 0; i < 40 && find.text(label).evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -80));
      await tester.pump();
    }
    await tester.ensureVisible(find.text(label));
    await tester.pump();
    await tester.tap(find.text(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Onboarding1Screen _signUp({String? nicknameProblem}) => Onboarding1Screen(
      onGoogle: () {},
      onRegister: (_, _, _) {},
      onLogin: (_, _) {},
      onTerms: () {},
      onPrivacyPolicy: () {},
      onConsent: (_) {},
      nicknameProblem: nicknameProblem,
    );

/// The profile of an account with a password, the address to reset it by
/// confirmed or waiting for its code.
ProfileScreen _profileWith({required bool pending}) => ProfileScreen(
      profile: _profile,
      onHome: () {},
      onFriends: () {},
      onBoard: () {},
      friendRequestCount: 2,
      onHistory: () {},
      onBlockedUsers: () {},
      onPrivacyPolicy: () {},
      onTerms: () {},
      onLogout: () {},
      onDeleteAccount: () {},
      passwordResetAvailable: true,
      recoveryEmailVerified: !pending,
      recoveryEmailMasked: pending ? null : 'ja•••@mail.uz',
      recoveryEmailPending: pending ? 'jasur.karimov@example.com' : null,
      onChangePassword: (_, _) async => (changed: false, currentProblem: null, newProblem: null),
      onRequestRecoveryEmail: (_, _) async => (sent: false, passwordProblem: null),
      onVerifyRecoveryEmail: (_) async => false,
    );

Map<String, Widget> buildScreens() => {
      'replaced': SessionReplacedScreen(onContinue: () {}, onSignOut: () {}),
      'onb1-sign-up': _signUp(),
      'onb1-sign-up-refused':
          _signUp(nicknameProblem: "Taxallusda odobsiz yoki haqoratli so'z bor, boshqasini tanlang"),
      'google-consent': Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<bool>(
            context: context,
            builder: (_) => TermsDialog(onTerms: () {}, onPrivacyPolicy: () {}),
          ),
          child: const Text('Google'),
        ),
      ),
      'onb2-locked': Onboarding2Screen(
        nickname: 'jasur_07',
        nickState: NickState.locked,
        nickError: "Taxallusingizni administrator almashtirgan, uni 25-yanvardan keyin o'zgartira olasiz",
        suggestions: const [],
        onNickChanged: (_) {},
        onPickSuggestion: (_) {},
        onSubmit: null,
      ),
      'duel-unrated': _duelWith(duel: _duel(rated: false)),
      'duel-chat-refused': _Refused((refusal) => _duelWith(refusal: refusal)),
      'team-duel-unrated': _teamDuelWith(duel: _teamDuel(rated: false)),
      'team-duel-chat-refused': _Refused((refusal) => _teamDuelWith(refusal: refusal)),
      'lose-unrated': LoseScreen(result: _unratedLose, onRematch: () {}, onHome: () {}, onPractice: () {}),
      'lobby-match-ready': _readyLobby(),
      'lobby-team-match-ready': _readyLobby(team: true),
      'bracket': TournamentBracketScreen(detail: _tournament(), onBack: () {}, meId: 1, onCancel: null),
      'bracket-team': TournamentBracketScreen(detail: _tournament(team: true), onBack: () {}, meId: 1, onCancel: null),
      'bracket-no-winner':
          TournamentBracketScreen(detail: _tournament(over: true), onBack: () {}, meId: 1, onCancel: null),
      'manage': _manage(),
      'manage-team': _manage(team: true),
      'manage-picking': _manage(),
      'manage-team-picking': _manage(team: true),
      'practice-no-hints': PracticeScreen(
        word: const PracticeWordDto(word: 'harbour', ipa: '/ˈhɑːbə/', meaning: "bandargoh, port"),
        hints: const ['run', 'red', 'rat'],
        onHint: () {},
        onBack: () {},
      ),
      'loading': const LoadingScreen(),
      'waking': const LoadingScreen(waking: true),
      'offline': LoadingScreen(message: "Serverga ulanib bo'lmadi", onRetry: () {}),
      'onb1': Onboarding1Screen(onGoogle: () {}, onRegister: (_, _, _) {}, onLogin: (_, _) {}),
      'onb1-dev': Onboarding1Screen(onGoogle: () {}, onDevLogin: () {}, onRegister: (_, _, _) {}, onLogin: (_, _) {}),
      'onb1-busy': Onboarding1Screen(onGoogle: () {}, onRegister: (_, _, _) {}, onLogin: (_, _) {}, busy: true),
      'onb2-idle': Onboarding2Screen(
        nickname: '',
        nickState: NickState.idle,
        nickError: '',
        suggestions: const [],
        onNickChanged: (_) {},
        onPickSuggestion: (_) {},
        onSubmit: null,
      ),
      'onb2-taken': Onboarding2Screen(
        nickname: 'malika_x',
        nickState: NickState.taken,
        nickError: '',
        suggestions: const ['malika_x_uz', 'malika_x42', 'the_malika_x'],
        onNickChanged: (_) {},
        onPickSuggestion: (_) {},
        onSubmit: null,
      ),
      'lobby': LobbyScreen(
        user: _me,
        onlineCount: 1248,
        friendRequestCount: 2,
        friendsOnlineCount: 2,
        incoming: _invite,
        onStartMatch: () {},
        onBotBattle: () {},
        onFriends: () {},
        onPractice: () {},
        onIncoming: () {},
        onBoard: () {},
        onProfile: () {},
      ),
      'lobby-empty': LobbyScreen(
        user: _me,
        onlineCount: 1,
        friendRequestCount: 0,
        friendsOnlineCount: 0,
        incoming: null,
        onStartMatch: () {},
        onBotBattle: () {},
        onFriends: () {},
        onPractice: () {},
        onIncoming: () {},
        onBoard: () {},
        onProfile: () {},
      ),
      'match': MatchmakingScreen(
        user: _me,
        matchClock: const AlwaysStoppedAnimation(Duration(seconds: 2)),
        onCancel: () {},
      ),
      'bot-setup': BotBattleScreen(
        rating: 1400,
        myRating: _me.rating,
        themes: _themes,
        theme: null,
        onRatingChanged: (_) {},
        onThemeChanged: (_) {},
        onStart: () {},
        onBack: () {},
      ),
      'bot-setup-themed': BotBattleScreen(
        rating: 800,
        myRating: _me.rating,
        themes: _themes,
        theme: 'animals',
        onRatingChanged: (_) {},
        onThemeChanged: (_) {},
        onStart: () {},
        onBack: () {},
      ),
      'duel': DuelScreen(
        duel: _duel(),
        clock: const AlwaysStoppedAnimation(Duration(seconds: 12)),
        me: _me,
        error: '',
        scrollController: ScrollController(),
        onSubmit: (_) {},
        chatLog: const [],
        onSendChat: (_) {},
        onSendReaction: (_) {},
        reaction: null,
        powerUps: const DuelPowerUps(),
        onPowerUp: (_) {},
        onLeave: () {},
        onOpponentActions: (_) {},
      ),
      'duel-error': DuelScreen(
        duel: _duel(yourTurn: false, timeLeftMs: 3000, thinking: true),
        clock: const AlwaysStoppedAnimation(Duration(seconds: 3)),
        me: _me,
        error: '«W» harfi bilan boshlanishi kerak',
        scrollController: ScrollController(),
        onSubmit: (_) {},
        chatLog: const [],
        onSendChat: (_) {},
        onSendReaction: (_) {},
        reaction: null,
        powerUps: const DuelPowerUps(),
        onPowerUp: (_) {},
        onLeave: () {},
        onOpponentActions: (_) {},
      ),
      'duel-themed': DuelScreen(
        duel: _duel(theme: 'Hayvonlar'),
        clock: const AlwaysStoppedAnimation(Duration(seconds: 12)),
        me: _me,
        error: '«Hayvonlar» mavzusida bunday so\'z yo\'q',
        scrollController: ScrollController(),
        onSubmit: (_) {},
        chatLog: const [],
        onSendChat: (_) {},
        onSendReaction: (_) {},
        reaction: null,
        powerUps: const DuelPowerUps(),
        onPowerUp: (_) {},
        onLeave: () {},
        onOpponentActions: (_) {},
      ),
      'duel-substituted': DuelScreen(
        duel: _substitutedDuel,
        clock: const AlwaysStoppedAnimation(Duration(seconds: 9)),
        me: _me,
        error: '«A» harfi bilan boshlanishi kerak',
        scrollController: ScrollController(),
        onSubmit: (_) {},
        chatLog: const [],
        onSendChat: (_) {},
        onSendReaction: (_) {},
        reaction: null,
        powerUps: const DuelPowerUps(),
        onPowerUp: (_) {},
        onLeave: () {},
        onOpponentActions: (_) {},
      ),
      'duel-bot': DuelScreen(
        duel: _botDuel,
        clock: const AlwaysStoppedAnimation(Duration(seconds: 21)),
        me: _me,
        error: '',
        scrollController: ScrollController(),
        onSubmit: (_) {},
        chatLog: const [],
        onSendChat: (_) {},
        onSendReaction: (_) {},
        reaction: null,
        powerUps: const DuelPowerUps(
          spent: {DuelPowerUp.hint},
          hints: ['window', 'winter', 'wisdom'],
        ),
        onPowerUp: (_) {},
        onLeave: () {},
        onOpponentActions: (_) {},
      ),
      'win': WinScreen(result: _win, onRematch: () {}, onHome: () {}),
      'lose': LoseScreen(result: _lose, onRematch: () {}, onHome: () {}, onPractice: () {}),
      'board-global': BoardScreen(
        board: _board,
        tabGlobal: true,
        onGlobalTab: () {},
        onClassTab: () {},
        onHome: () {},
        onFriends: () {},
        onProfile: () {},
        friendRequestCount: 2,
      ),
      'board-loading': BoardScreen(
        board: null,
        tabGlobal: false,
        onGlobalTab: () {},
        onClassTab: () {},
        onHome: () {},
        onFriends: () {},
        onProfile: () {},
        friendRequestCount: 2,
      ),
      'profile': ProfileScreen(
        profile: _profile,
        onHome: () {},
        onFriends: () {},
        onBoard: () {},
        friendRequestCount: 2,
        onHistory: () {},
        onBlockedUsers: () {},
        onPrivacyPolicy: () {},
        onTerms: () {},
        onLogout: () {},
        onDeleteAccount: () {},
      ),
      'profile-password': _profileWith(pending: false),
      'profile-recovery-pending': _profileWith(pending: true),
      'profile-loading': ProfileScreen(
        profile: null,
        onHome: () {},
        onFriends: () {},
        onBoard: () {},
        friendRequestCount: 0,
        onHistory: () {},
        onBlockedUsers: () {},
        onPrivacyPolicy: () {},
        onTerms: () {},
        onLogout: () {},
        onDeleteAccount: () {},
      ),
      'history': HistoryScreen(matches: _history, onBack: () {}),
      'history-empty': HistoryScreen(matches: const [], onBack: () {}),
      'history-loading': HistoryScreen(matches: null, onBack: () {}),
      'blocked-users': BlockedUsersScreen(users: _blocked, onUnblock: (_) {}, onBack: () {}),
      'blocked-users-empty': BlockedUsersScreen(users: const [], onUnblock: (_) {}, onBack: () {}),
      'practice': PracticeScreen(
        word: const PracticeWordDto(
          word: 'harbour',
          ipa: '/ˈhɑːbə/',
          meaning: "bandargoh, port — kemalar to'xtaydigan joy",
        ),
        hints: const ['river', 'rocket', 'ribbon'],
        onHint: () {},
        onBack: () {},
      ),
      'friends': FriendsScreen(
        search: 'diyor',
        searchResults: [_user(11, 'diyor_k', rating: 1610, city: 'Namangan')],
        isRequestSent: (_) => false,
        requests: _requests,
        friends: _friends,
        onSearchChanged: (_) {},
        onSendRequest: (_) {},
        onAccept: (_) {},
        onDecline: (_) {},
        onChallenge: (_) {},
        onSpectate: (_) {},
        onTeamInvite: (_) {},
        onPlayerActions: (_) {},
        onHome: () {},
        onBoard: () {},
        onProfile: () {},
        onOrganizeTournament: () {},
      ),
      'friends-empty': FriendsScreen(
        search: '',
        searchResults: const [],
        isRequestSent: (_) => false,
        requests: const [],
        friends: const [],
        onSearchChanged: (_) {},
        onSendRequest: (_) {},
        onAccept: (_) {},
        onDecline: (_) {},
        onChallenge: (_) {},
        onSpectate: (_) {},
        onTeamInvite: (_) {},
        onPlayerActions: (_) {},
        onHome: () {},
        onBoard: () {},
        onProfile: () {},
        onOrganizeTournament: () {},
      ),
      'invite': InviteScreen(
        me: _me,
        invite: _invite,
        clock: const AlwaysStoppedAnimation(Duration(seconds: 7)),
        onSkipToMatch: () {},
        onCancel: () {},
      ),
      'incoming': IncomingScreen(
        invite: _invite,
        clock: const AlwaysStoppedAnimation(Duration(seconds: 9)),
        onAccept: () {},
        onDismiss: () {},
      ),
      'team-invite': TeamInviteScreen(
        me: _me,
        invite: _teamInvite,
        clock: const AlwaysStoppedAnimation(Duration(seconds: 7)),
        onCancel: () {},
      ),
      'team-incoming': TeamIncomingScreen(
        invite: _teamInvite,
        clock: const AlwaysStoppedAnimation(Duration(seconds: 9)),
        onAccept: () {},
        onDismiss: () {},
      ),
      'team-queue': TeamQueueScreen(
        user: _me,
        partner: _partner,
        matchClock: const AlwaysStoppedAnimation(Duration(seconds: 4)),
        onCancel: () {},
      ),
      'team-duel': TeamDuelScreen(
        duel: _teamDuel(),
        clock: const AlwaysStoppedAnimation(Duration(seconds: 12)),
        me: _me,
        error: '',
        scrollController: ScrollController(),
        onSubmit: (_) {},
        chatLog: const [],
        onSendChat: (_) {},
        onSendReaction: (_) {},
        reaction: null,
        onLeave: () {},
        onPlayerActions: (_, _) {},
      ),
      'team-duel-error': TeamDuelScreen(
        duel: _teamDuel(yourTurn: false, timeLeftMs: 3000),
        clock: const AlwaysStoppedAnimation(Duration(seconds: 3)),
        me: _me,
        error: '«Y» harfi bilan boshlanishi kerak',
        scrollController: ScrollController(),
        onSubmit: (_) {},
        chatLog: const [],
        onSendChat: (_) {},
        onSendReaction: (_) {},
        reaction: null,
        onLeave: () {},
        onPlayerActions: (_, _) {},
      ),
      'team-duel-substituted': TeamDuelScreen(
        duel: _teamSubstitutedDuel,
        clock: const AlwaysStoppedAnimation(Duration(seconds: 9)),
        me: _me,
        error: '«A» harfi bilan boshlanishi kerak',
        scrollController: ScrollController(),
        onSubmit: (_) {},
        chatLog: const [],
        onSendChat: (_) {},
        onSendReaction: (_) {},
        reaction: null,
        onLeave: () {},
        onPlayerActions: (_, _) {},
      ),
      'team-win': TeamWinScreen(me: _me, result: _teamWin, onRematch: () {}, onHome: () {}),
      'team-lose': TeamLoseScreen(
        me: _me,
        result: _teamLose,
        onRematch: () {},
        onHome: () {},
        onPractice: () {},
      ),
    };
