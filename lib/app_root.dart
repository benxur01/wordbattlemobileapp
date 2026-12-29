import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api/api_client.dart';
import 'api/api_config.dart';
import 'api/api_exception.dart';
import 'api/duel_models.dart';
import 'api/game_socket.dart';
import 'api/google_auth.dart';
import 'api/live_state.dart';
import 'api/models.dart';
import 'api/server_address.dart';
import 'api/session.dart';
import 'api/tournament_models.dart';
import 'audio/sound_effects.dart';
import 'models.dart';
import 'theme.dart';
import 'utils/favorite_words_store.dart';
import 'utils/friend_search_helper.dart';
import 'utils/hint_filter.dart';
import 'screens/onboarding1_screen.dart';
import 'screens/onboarding2_screen.dart';
import 'screens/lobby_screen.dart';
import 'screens/matchmaking_screen.dart';
import 'screens/bot_battle_screen.dart';
import 'screens/duel_screen.dart';
import 'screens/win_screen.dart';
import 'screens/lose_screen.dart';
import 'screens/board_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/history_screen.dart';
import 'screens/blocked_users_screen.dart';
import 'screens/practice_screen.dart';
import 'screens/friends_screen.dart';
import 'screens/spectate_duel_screen.dart';
import 'screens/invite_screen.dart';
import 'screens/incoming_screen.dart';
import 'screens/team_invite_screen.dart';
import 'screens/team_incoming_screen.dart';
import 'screens/team_queue_screen.dart';
import 'screens/team_duel_screen.dart';
import 'screens/team_win_screen.dart';
import 'screens/team_lose_screen.dart';
import 'screens/team_spectate_duel_screen.dart';
import 'screens/loading_screen.dart';
import 'screens/session_replaced_screen.dart';
import 'screens/tournament_invite_screen.dart';
import 'screens/tournament_bracket_screen.dart';
import 'screens/organize_tournament_screen.dart';
import 'screens/organize_tournament_manage_screen.dart';
import 'screens/tournaments_browse_screen.dart';
import 'widgets/app_canvas.dart';
import 'widgets/bottom_nav.dart';
import 'widgets/change_password_card.dart';
import 'widgets/favorite_words_sheet.dart';
import 'widgets/friend_head_to_head_sheet.dart';
import 'widgets/player_actions.dart';
import 'widgets/primary_button.dart';
import 'widgets/terms_consent.dart';
import 'widgets/wb_card.dart';
import 'widgets/wb_sheet.dart';
import 'admin/admin_google_button.dart';

/// Drives the whole app off the backend: REST for anything that can wait, and
/// one WebSocket for matchmaking, duels and challenges.
///
/// The screens stay pure — they take data and callbacks. Every rule that
/// decides a duel now lives on the server; this class mirrors what it is told
/// and sends the player's intent back.
/// What a change of app lifecycle means for the player's place in the queue.
enum QueueAction { none, leave, rejoin }

/// Backgrounding the app mid-search should not leave a ghost in the queue —
/// the server would pair a player who is not looking at the screen, and the
/// duel would run its turn timer out unwatched.
///
/// Coming back has to undo that, and for a long time it did not: leaving
/// without ever rejoining left the search screen turning its radar at a server
/// that had already forgotten the player. No opponent was coming, the bot
/// fallback only serves players actually queued, and the sole way out was the
/// cancel button.
///
/// Only the search screen is affected. `inactive` is deliberately not a leave:
/// on iOS it fires for a notification banner or the app switcher preview,
/// which are not backgrounding, and dropping the queue for those would make
/// the search restart constantly.
QueueAction queueActionFor(AppLifecycleState state, WBScreen screen) {
  if (screen != WBScreen.match && screen != WBScreen.teamQueue) return QueueAction.none;
  return switch (state) {
    AppLifecycleState.paused || AppLifecycleState.detached || AppLifecycleState.hidden => QueueAction.leave,
    AppLifecycleState.resumed => QueueAction.rejoin,
    AppLifecycleState.inactive => QueueAction.none,
  };
}

/// Whether the app is in front of the player. `inactive` counts as that, for the
/// reason it is not a departure in [queueActionFor].
bool appInFront(AppLifecycleState state) => switch (state) {
      AppLifecycleState.resumed || AppLifecycleState.inactive => true,
      AppLifecycleState.paused || AppLifecycleState.detached || AppLifecycleState.hidden => false,
    };

/// Whether the friend counters are in front of the player: the "Do'stlar"
/// badge for waiting requests and the "N onlayn" line, both read off one fetch
/// of the friend list and the requests. No socket frame says when either has
/// changed, so the app has to go and ask.
///
/// It used to ask only on the way into the lobby or the friends screen. A
/// player who stayed put never saw the request just sent to them, and the
/// online count went on naming whoever had been online when they arrived. Both
/// screens now ask again on a timer and on coming back to the app — but only
/// while the app is actually on screen: a phone in a pocket has nobody to show
/// a badge to. See [appInFront].
bool socialOnScreen(AppLifecycleState state, WBScreen screen) {
  if (screen != WBScreen.lobby && screen != WBScreen.friends) return false;
  return appInFront(state);
}

/// Whether a `duel.update` or `duel.finished` frame is about the duel the
/// player is actually in.
///
/// Duel frames used to be taken at face value, and one of them could end a
/// duel that had nothing to do with it: backing out of a battle forfeits it,
/// and the result of that forfeit is written to the database before anyone is
/// told, so a player who backs out and searches again is often already in their
/// next duel by the time the old one's `duel.finished` comes down the same
/// socket. Applied blindly it threw away the live board and dropped the player
/// on a win or lose screen for a battle they had left — while their new
/// opponent went on playing someone who had stopped answering.
///
/// [liveDuelId] null means there is no board to protect, which is the reconnect
/// case: a player coming back after their duel ended is handed the result they
/// missed, and must still be shown it. A frame without an id at all can only
/// come from a server that predates the field, and is let through rather than
/// leaving that app stuck on a duel screen forever.
bool duelFrameApplies(String? liveDuelId, String? frameDuelId) =>
    liveDuelId == null || frameDuelId == null || liveDuelId == frameDuelId;

/// Whether an `invite.declined` or `invite.expired` is about the invite held in
/// one of the app's two slots — the challenge sent, or the one received.
///
/// An invite has no single owner on the wire the way a duel does. The server
/// sends `invite.declined` to whichever of the two players did not press the
/// button, so the identical frame means "the friend you challenged said no" on
/// one socket and "the challenge you were offered has been taken back" on the
/// other. The app read it as the first of those always, which is why an inviter
/// cancelling left the receiver's sheet standing over an invite that no longer
/// existed: tapping accept on it answered `invite_gone`. Read against both
/// slots, the id is the only thing that tells the two apart.
///
/// [pendingInviteId] null is deliberately *not* the free pass [duelFrameApplies]
/// gives an absent duel. A duel result with no board to protect still has to be
/// shown to the player; an invite reply with no invite to clear must not tear
/// down a screen it cannot be about — it is the race described on
/// [inviteSentActionFor], and it is remembered rather than acted on. A frame
/// naming no invite at all can only come from a server predating the field and
/// clears whatever is waiting, as it always did.
bool inviteFrameApplies(String? pendingInviteId, String? frameInviteId) =>
    pendingInviteId != null && (frameInviteId == null || frameInviteId == pendingInviteId);

/// What to do with an `invite.sent` by the time it actually lands.
enum InviteSentAction {
  /// Raise the "waiting for an answer" screen — the ordinary case.
  open,

  /// Take the challenge back. The player has moved on to something the invite
  /// must not interrupt, and a friend accepting it would start a duel nobody is
  /// watching.
  withdraw,

  /// The invite is already dead: its refusal overtook its confirmation. Nothing
  /// to show, and nothing left to withdraw.
  drop,
}

/// Decides that, from the screen the player is on and what the app already
/// knows about the invite being confirmed.
///
/// The two frames an invite produces leave on two different sockets — the
/// player being challenged is told first, the player who challenged second — so
/// the app cannot assume its own confirmation arrives before the answer to it.
/// A scripted client run against the live server declined instantly and what
/// came down the inviter's socket was `invite.declined`, with `invite.sent`
/// never arriving at all. Turned around, the same race hands the app the
/// confirmation of an invite that is already refused, and the app opened a
/// "waiting for X" screen on it. Nothing was ever coming to close that screen:
/// the server expires invites out of its own map and had already dropped this
/// one, so the countdown ran to 0:00 and stopped there with the cancel button
/// as the only way off. Hence [drop], and hence the app remembering the id of a
/// reply it could not place.
///
/// [withdraw] is the other half — what the player did while the confirmation
/// was in flight. The frame used to set the screen unconditionally, so a
/// confirmation delayed past a `match.found` (tap Jang, give up, search, get
/// paired) pulled the player off a live board with their turn timer still
/// running on it, and sent no forfeit either, because the screen was changed by
/// a frame rather than by `go`. A search and a result just delivered are the
/// same story with less at stake. Everywhere else the screen is raised: it is
/// the only place a live challenge can be seen and cancelled, so wandering to
/// the lobby or the leaderboard in the moment before the server answers must
/// not lose the player their only handle on it.
InviteSentAction inviteSentActionFor({
  required WBScreen screen,
  required String inviteId,
  required String? settledInviteId,
}) {
  if (inviteId == settledInviteId) return InviteSentAction.drop;
  return switch (screen) {
    WBScreen.duel ||
    WBScreen.match ||
    WBScreen.win ||
    WBScreen.lose ||
    WBScreen.teamDuel ||
    WBScreen.teamQueue ||
    WBScreen.teamWin ||
    WBScreen.teamLose =>
      InviteSentAction.withdraw,
    _ => InviteSentAction.open,
  };
}

/// The seconds an invite has left, or null once the wait is over.
///
/// Null is the whole point. The countdown used to be a display and nothing
/// more: it reached zero and the screen sat on 0:00, waiting for an
/// `invite.expired` that could not come, because the server sweeps its own map
/// and an invite already refused, withdrawn, or lost with a dropped socket is
/// no longer in it. The clock running out is the app's own evidence that the
/// wait is over and is now acted on.
///
/// A missing [startedAt] counts as over for the same reason: an invite screen
/// with no clock behind it has nothing left to wait for, and the screens draw a
/// vanished invite as an empty rectangle with only the system back button off
/// it. One clock serves both directions, so it can also be left over from the
/// other one — always from further in the past, which can only end a wait early
/// and never extend one past its window.
int? inviteSecondsLeftAt(DateTime? startedAt, int secondsLeft, DateTime now) {
  if (startedAt == null) return null;
  final left = secondsLeft - now.difference(startedAt).inSeconds;
  return left <= 0 ? null : left;
}

/// The frame leaving [from] for [next] owes the server, or null when the move
/// commits the player to nothing.
///
/// Two screens are a standing claim on the server's side: the duel screen says
/// this player is playing, the search screen says they are waiting to be
/// paired. Walking off either has to be said out loud — and the saying was the
/// part taken on trust. `go` wrote the frame and changed the screen whether or
/// not the write reached anybody, so a socket that happened to be reconnecting
/// swallowed the forfeit whole: the app went to the lobby, the server kept the
/// duel, and the next `duel.update` for it dropped the player back onto a board
/// they had walked out of, since there was no board left in memory to weigh it
/// against.
///
/// Naming the frame here rather than inline in `go` is what lets that be
/// checked at all — the answer to "was it delivered" needs something to ask
/// about.
String? exitFrameFor(WBScreen from, WBScreen next) {
  if (from == next) return null;
  return switch (from) {
    WBScreen.duel => 'duel.forfeit',
    WBScreen.match => 'queue.leave',
    WBScreen.teamDuel => 'team_duel.forfeit',
    WBScreen.teamQueue => 'team.queue.leave',
    _ => null,
  };
}

/// What kind of news a [_Notice] is: the hue it is shown in, and the sign.
enum _NoticeKind {
  /// Something has gone wrong, or was refused.
  error(Icons.error_rounded),

  /// What the player asked for is done.
  success(Icons.check_circle_rounded),

  /// What somebody else has done, or the server: nothing failed, and nothing
  /// was achieved.
  info(Icons.info_rounded);

  const _NoticeKind(this.icon);

  final IconData icon;

  WBTone get tone => switch (this) {
        error => WBTone.red,
        success => WBTone.green,
        info => WBTone.blue,
      };
}

/// A line of news for the player, see [_Banner]. There is no way to make one
/// without saying which kind it is.
class _Notice {
  const _Notice.error(this.text) : kind = _NoticeKind.error;
  const _Notice.success(this.text) : kind = _NoticeKind.success;
  const _Notice.info(this.text) : kind = _NoticeKind.info;

  final String text;
  final _NoticeKind kind;
}

/// A chat message, or a reaction when there is no [text], as it was sent.
class _Said {
  _Said(this.text, {required this.tooSoon});

  final String? text;

  /// Whether it followed the last one more closely than the server allows.
  final bool tooSoon;

  /// The line of the chat it stands in.
  Object? message;
}

class AppRoot extends StatefulWidget {
  const AppRoot({super.key, this.api, this.socket});

  /// Injected by tests. The app makes its own otherwise.
  final ApiClient? api;
  final GameSocket? socket;

  @override
  State<AppRoot> createState() => _AppRootState();
}

class _AppRootState extends State<AppRoot> with WidgetsBindingObserver {
  late final ApiClient _api = widget.api ?? ApiClient();
  late final Session _session = Session(_api);
  late final GameSocket _socket = widget.socket ?? GameSocket();
  final ServerAddress _address = ServerAddress.instance;
  final GoogleAuth _google = GoogleAuth();
  final AppLinks _appLinks = AppLinks();

  /// The screen on show. A setter rather than a plain field because [go] is
  /// far from the only thing that moves it — socket frames, the invite clocks
  /// and the login paths all set it directly — and every one of those moves
  /// has to start or stop [_socialRefresh] along with it, to keep hold of
  /// [_searchUnderInvite], and to say goodbye to a duel being watched.
  WBScreen get screen => _currentScreen;
  set screen(WBScreen next) {
    // Whatever was still on its way when the account was opened elsewhere is
    // not to put this phone back into it.
    if (_takenOver) return;
    if (_watching && _isWatch(screen) && !_isWatch(next)) _stopWatching();
    if (_isInvite(next)) {
      if (screen == WBScreen.match || screen == WBScreen.teamQueue) {
        _searchUnderInvite = screen;
      } else if (teamQueuedAt != null) {
        _searchUnderInvite = WBScreen.teamQueue; // the partner's, not opened yet
      }
    } else {
      _searchUnderInvite = null;
    }
    _currentScreen = next;
    _syncSocialRefresh();
  }

  WBScreen _currentScreen = WBScreen.loading;

  /// The account is open on another device — see [_onReplaced]. Until the
  /// player takes it back or signs out, nothing here connects or opens a
  /// screen.
  bool _takenOver = false;

  /// What the player has ticked on the sign-up form.
  bool _acceptedTerms = false;

  /// Why the nickname chosen on that form will not do.
  String? _registerNickProblem;

  static bool _isInvite(WBScreen screen) => screen == WBScreen.incoming || screen == WBScreen.teamIncoming;

  /// The search an incoming invite has come up over; null when it came up over
  /// anything else, and whenever no invite is on show. Kept by [screen], and by
  /// [_followPartner] when the partner starts one under the invite.
  ///
  /// The server does not stop a search for an invite: it may still pair the
  /// player while they are thinking the invite over. So the search is theirs to
  /// go back to when the invite is over, and has to be left out loud when they
  /// go anywhere else. Ending up in the lobby without a word, as every invite
  /// used to, left them in the queue, and a rated duel opened on them there.
  WBScreen? _searchUnderInvite;
  _Notice? banner; // transient, shown over the current screen

  /// News that came at a moment it could not be shown, or while other news was
  /// — see [_tell].
  final List<_Notice> _news = [];

  /// The last chat message that was turned down — see [_refuseChat].
  ChatRefusal? _chatRefusal;

  /// What this player has lately said in a duel, newest last: a refusal does
  /// not name what it refuses.
  final List<_Said> _said = [];

  /// Runs for as long as the server takes nothing more after a message or a
  /// reaction.
  Timer? _socialPause;

  /// The one of them on show, for as long as [banner] is still that.
  _Notice? _shownNews;

  // ---- account ----
  UserDto? me;

  /// Counts what the socket has said about [me]. A request that was already
  /// under way by then may have been answered from before it, so its answer
  /// does not replace [me] — see [_loadProfile].
  int _meTold = 0;
  bool busy = false;

  /// Whether the server is being waited for — see [_onceAwake].
  bool _serverWaking = false;
  Future<void>? _knocking;

  /// While another password is on its way, a token that is refused is only the
  /// old one, and says nothing about the session: its next token is coming.
  bool _changingPassword = false;

  /// Whether there is a password on the account; one opened with Google has none.
  bool passwordResetAvailable = false;
  bool recoveryEmailVerified = false;
  String? recoveryEmailMasked;
  String? recoveryEmailPending;
  int recoveryEmailResendAfterSeconds = 0;

  // ---- onboarding ----
  String nickname = '';
  NickState nickState = NickState.idle;
  String nickError = '';
  List<String> nickSuggestions = const [];
  Timer? _nickDebounce;
  int _nickRequest = 0;

  // ---- social ----
  int onlineCount = 0;
  List<FriendDto> friends = const [];
  List<FriendRequestDto> friendRequests = const [];
  List<UserDto> searchResults = const [];
  bool searchLoading = false;
  String? searchError;
  String search = '';
  Timer? _searchDebounce;
  int _searchRequest = 0;
  final Set<int> _sentRequests = {};

  /// Re-reads the friend list and requests while [socialOnScreen] holds —
  /// started and stopped only by [_syncSocialRefresh].
  Timer? _socialRefresh;
  static const _socialRefreshInterval = Duration(seconds: 30);

  // ---- board / profile / practice ----
  bool boardGlobal = true;
  LeaderboardDto? board;
  ProfileDto? profile;
  List<MatchSummaryDto>? history;

  /// The profile's blocked-players list. Null until it is loaded, and again
  /// once a block placed elsewhere in the app has made it stale.
  List<BlockedUserDto>? blockedUsers;
  PracticeWordDto? practiceWord;
  List<String> practiceHints = const [];
  String? practiceHintLetter;
  HintLengthFilter practiceHintLength = HintLengthFilter.all;
  List<RareLetterDrillDto> rareDrills = const [];
  String rareDrillLetter = 'x';
  int _rareDrillOffset = 0;
  List<FavoriteWordDto> favoriteWords = const [];

  // ---- realtime ----
  DuelView? duel;
  FinishedDuel? finished;
  String duelError = '';
  PendingInvite? outgoingInvite;
  PendingInvite? incomingInvite;
  DateTime? queuedAt;
  DateTime? _inviteStartedAt;
  int _inviteSecondsLeft = 0;

  /// How strong a bot the picker is currently offering to play. Set from this
  /// player's own rating each time the screen is opened — an opponent about
  /// their own strength is the one place a slider like this can honestly start
  /// from — and left alone after that, so a player who dragged it somewhere
  /// they liked keeps that setting for as long as they stay on the screen.
  int botRating = 400;

  /// The topics the picker offers, fetched once — see [_loadBotThemes] — and
  /// the one currently picked, by id. Null is the full dictionary, which is
  /// what the picker opens on and what every other duel in the app plays with.
  /// Unlike [botRating] this is not reset when the screen is reopened: it was
  /// chosen outright rather than derived from anything.
  List<WordThemeDto> botThemes = const [];
  String? botTheme;

  /// Chat exchanged in the current duel only — never persisted, and cleared
  /// the moment that duel ends or the screen is left.
  List<DuelChatMessage> duelChat = const [];
  DuelReaction? duelReaction;
  int _reactionSeq = 0;

  /// What is left of this duel's power-ups. Only a bot practice has any, and
  /// only the server may say a charge is gone — this is what it has said so
  /// far, which is why it is reset with the duel rather than with the screen.
  DuelPowerUps duelPowerUps = const DuelPowerUps();

  /// A friend's duel currently being watched, rebuilt whole from every
  /// `duel.spectate_state` frame — null whenever nobody is being spectated.
  SpectateState? spectating;
  final ScrollController spectateScrollController = ScrollController();

  /// The same, for a friend who turned out to be in a 2v2 duel instead —
  /// rebuilt from every `team_duel.spectate_state` frame. Which of the two the
  /// server sends is its own decision, made from the duel the friend is
  /// actually in; the app asks to watch a person either way.
  TeamSpectateState? teamSpectating;
  final ScrollController teamSpectateScrollController = ScrollController();

  /// Which screen the player was on before opening spectator view.
  WBScreen? screenBeforeSpectate;

  /// Whether the player wants to see the duel they have asked to watch: from
  /// [spectate] until it is over or they leave it. Boards keep coming for a
  /// moment after that, the ones already on their way, and those must not open
  /// it again.
  bool _watching = false;

  // ---- team duels ----
  /// The friend this player has formed a 2v2 team with — null whenever no
  /// team is currently formed. Set by `team.formed`, cleared by
  /// `team.disbanded` or this player's own `team.cancel`. Outlives a single
  /// duel: the team can queue again without being re-formed.
  UserDto? teamPartner;
  TeamDuelView? teamDuel;
  TeamFinishedDuel? teamFinished;
  String teamDuelError = '';
  PendingTeamInvite? outgoingTeamInvite;
  PendingTeamInvite? incomingTeamInvite;

  /// Since when the team has been searching; null whenever it is not. Either
  /// partner starts and ends a search for both, so it can be set anywhere in
  /// the app and not only on the search screen — see [_followPartner].
  DateTime? teamQueuedAt;

  /// Runs while the answer to this player's own `team.queue.leave` is still to
  /// come. The server tells both partners and does not say which of them it
  /// was, and this is how the app knows. It has nothing to answer for a team it
  /// has dropped already, hence the time limit.
  Timer? _leavingTeamQueue;

  /// Whether the server has yet to confirm this player's last
  /// `team.queue.leave`, however long ago it was. [_leavingTeamQueue] is about
  /// the next few seconds; this is for a connection that broke meanwhile.
  bool _teamLeaveUnanswered = false;

  /// The search asked for last, by the frame that asks for it, until the server
  /// has taken it or refused — see [_joinQueue].
  String? _joining;

  /// The duels this player has given up, whose results are still to come.
  String? _forfeitedDuelId;
  String? _forfeitedTeamDuelId;

  /// Whether a `team.cancel` never left the phone.
  bool _teamCancelUnsent = false;

  /// Whether the next `hello` is the first since the player signed in, opened
  /// the app or took the account back: what the server has then is news to this
  /// phone, rather than something it has already left.
  bool _firstHello = true;

  /// Runs for a moment after each connection — see `team.disbanded`.
  Timer? _justConnected;

  /// Runs while a board is kept only for a result the server says is on its
  /// way — see [_takeState].
  Timer? _resultWait;
  static const _resultWaitLimit = Duration(seconds: 10);

  DateTime? _teamInviteStartedAt;
  int _teamInviteSecondsLeft = 0;

  /// The team duel's own chat and latest reaction — [duelChat] and
  /// [duelReaction] again, kept apart from them because both modes' state is,
  /// and carrying the sender's name, which a 1v1 line never needed.
  List<TeamChatMessage> teamChat = const [];
  TeamReaction? teamReaction;

  /// Mirrors [_settledInviteId], for the team-invite channel — see
  /// [inviteSentActionFor] and [inviteFrameApplies], which serve both.
  String? _settledTeamInviteId;

  final ScrollController teamChainScrollController = ScrollController();

  // ---- tournaments ----
  TournamentInvite? tournamentInvite;
  TournamentMatchPrompt? tournamentMatchReady;

  /// The matches whose walkover the player has been told of: the server says it
  /// again on a new connection when it cannot be sure that it was heard.
  final Set<int> _walkoversTold = {};

  /// The match whose "Boshlash" has just been tapped, until the server answers
  /// it — see [startReadyTournamentMatch].
  TournamentMatchPrompt? _startingTournamentMatch;
  TournamentSummary? activeTournament;
  TournamentDetail? tournamentDetail;
  int? _viewingTournamentId;

  /// Whether the server has nothing to show this player of the tournament being
  /// viewed — see [TournamentBracketScreen.hidden].
  bool _tournamentHidden = false;

  /// Whether the tournament being viewed has been called off since it was
  /// opened. It never goes on after that, whatever an answer still on its way
  /// says of it — see [TournamentBracketScreen.cancelled].
  bool _tournamentCancelled = false;

  /// The friends-screen "Turnir tashkil qilish" flow: the tournament being set
  /// up, and who has answered so far.
  TournamentSummary? organizingTournament;
  List<TournamentParticipantView>? organizingParticipants;

  /// The lobby's "Barchasini ko'rish": every tournament worth discovering,
  /// paginated.
  List<TournamentSummary> tournamentBrowseList = const [];
  bool _tournamentBrowseLoading = false;
  bool _tournamentBrowseLoadingMore = false;
  bool _tournamentBrowseHasMore = true;
  int _tournamentBrowsePage = 0;
  static const _tournamentBrowsePageSize = 20;

  /// An invite the app was told about only by its ending. It is always one we
  /// sent — see [_settleInvite] — and holding its id is what lets the
  /// confirmation still in flight for it be dropped instead of opening a screen
  /// on a challenge that is already over.
  String? _settledInviteId;

  WBTab? previousNavTab;

  final ScrollController chainScrollController = ScrollController();

  Timer? _ticker;
  StreamSubscription<SocketEvent>? _socketEvents;
  StreamSubscription<SocketStatus>? _socketStatus;
  StreamSubscription<Uri>? _linkSub;

  /// A shared link that arrived before there was a session to open it with or a
  /// nickname to show there, or during a duel — see [_handleDeepLink] and
  /// [openTournamentBracket], which park it here, and [_openPendingDeepLink],
  /// which spends it.
  Uri? _pendingDeepLink;

  DateTime _lastTick = DateTime.now();

  /// What the clock on the current screen reads: the time left of a turn or of
  /// an invite, or the time already spent in a queue. No screen has more than
  /// one. The widgets that draw it listen to this, so a tick redraws them and
  /// leaves the screen around them alone. Set only by [_syncClock].
  final ValueNotifier<Duration> _clock = ValueNotifier(Duration.zero);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _address.addListener(_onServerMoved);
    unawaited(_address.ready());
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) => _onTick());
    _bootstrap();
    _listenForDeepLinks();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _address.removeListener(_onServerMoved);
    _ticker?.cancel();
    _nickDebounce?.cancel();
    _searchDebounce?.cancel();
    _socialRefresh?.cancel();
    _leavingTeamQueue?.cancel();
    _justConnected?.cancel();
    _resultWait?.cancel();
    _socialPause?.cancel();
    _socketEvents?.cancel();
    _socketStatus?.cancel();
    _linkSub?.cancel();
    _socket.dispose();
    _api.close();
    chainScrollController.dispose();
    spectateScrollController.dispose();
    teamSpectateScrollController.dispose();
    teamChainScrollController.dispose();
    _clock.dispose();
    super.dispose();
  }

  /// Everything a clock is read from — the board, the queue, the invite, the
  /// screen itself — is replaced in here and nowhere else but [_onTick]. So the
  /// clock is set in here too, and a turn, a duel or a reconnect that brings its
  /// own time shows it from its first frame rather than from the next tick.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _syncClock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _socket.away = !appInFront(state);
    _address.away = !appInFront(state);
    // One an invite lies over is left the same way. It is claimed again when
    // the invite gives the screen back — see [_leaveIncoming].
    final search = _searchUnderInvite ?? screen;
    switch (queueActionFor(state, search)) {
      case QueueAction.leave:
        _sendExit(search == WBScreen.teamQueue ? 'team.queue.leave' : 'queue.leave');
      case QueueAction.rejoin:
        _rejoinQueue();
      case QueueAction.none:
        break;
    }
    _syncSocialRefresh();
    // The timer was stopped while the app was away and nothing else says what
    // changed meanwhile, so coming back reads what opening the screen does.
    if (state == AppLifecycleState.resumed && socialOnScreen(state, screen)) {
      unawaited(_refreshSocial());
      unawaited(_refreshActiveTournament());
    }
    if (state == AppLifecycleState.resumed) _recheckTournaments();
  }

  /// Puts the player back in the queue they were taken out of. Safe to call
  /// when they are already in it: the server keeps the wait they had served
  /// rather than starting the rating window over.
  void _rejoinQueue() {
    if (screen == WBScreen.match) {
      _joinQueue('queue.join');
    } else if (screen == WBScreen.teamQueue) {
      _joinQueue('team.queue.join');
    }
  }

  /// Asks to be searched for, and remembers it: a refusal names no frame, and
  /// without one the search screen would go on turning over nothing — see
  /// `error`.
  void _joinQueue(String frame) {
    _joining = frame;
    if (frame == 'team.queue.join') _teamLeaveUnanswered = false;
    _socket.send(frame);
  }

  // -------------------------------------------------------------- bootstrap

  /// Guarded like every other action on this class, and for a reason the others
  /// do not have: the offline screen's retry lands here, and two taps on it
  /// used to start two restores that both reached [_connectSocket] — see
  /// [GameSocket.connect] for what a second dial did to the first socket.
  Future<void> _bootstrap() async {
    if (busy) return;
    setState(() {
      busy = true;
      screen = WBScreen.loading;
      banner = null;
    });
    try {
      final restored = await _onceAwake(_session.restore);
      if (!mounted) return;
      if (restored) {
        me = _session.user;
        _connectSocket();
        setState(() {
          busy = false;
          screen = me?.nickname == null ? WBScreen.onb2 : WBScreen.lobby;
        });
        unawaited(_refreshSocial());
        unawaited(_refreshActiveTournament());
        _openPendingDeepLink();
      } else {
        setState(() {
          busy = false;
          screen = WBScreen.onb1;
        });
        _knock();
      }
    } on ApiException catch (e) {
      // The token survives this: the server could not be reached, which says
      // nothing about whether it is still good. The offline screen retries.
      // One that has been waited for all this time is not waking up.
      _showOffline(e.isNoAnswer ? "Server javob bermayapti. Birozdan keyin qayta urinib ko'ring." : e.message);
    } catch (_) {
      // A response we could not make sense of. Rare, but letting it escape
      // leaves the app on the loading screen with no way forward.
      _showOffline("Serverga ulanib bo'lmadi");
    }
  }

  /// How long a server that says nothing is taken for one that is waking up. A
  /// free hosting puts it to sleep when nobody plays, and it then needs two or
  /// three minutes; past this it is in trouble, and that is what is said.
  static const _wakingLimit = Duration(minutes: 8);
  static const _wakingPause = Duration(seconds: 3);

  /// What [ask] comes to, asked again for as long as the server may be waking up.
  ///
  /// Only when there is something there that does not answer: a phone without
  /// internet is told so at once, as is one that loses it while waiting. It has
  /// to be something that may be asked twice.
  Future<T> _onceAwake<T>(Future<T> Function() ask) async {
    var tooLong = false;
    Timer? limit;
    try {
      while (true) {
        try {
          return await ask();
        } on ApiException catch (e) {
          if (!e.isNoAnswer || tooLong || !mounted) rethrow;
        }
        limit ??= Timer(_wakingLimit, () => tooLong = true);
        setState(() => _serverWaking = true);
        await Future<void>.delayed(_wakingPause);
      }
    } finally {
      limit?.cancel();
      if (mounted && _serverWaking) setState(() => _serverWaking = false);
    }
  }

  /// Has the server woken while the player is still filling in the sign-in form.
  /// What goes wrong with it, the sign-in itself will meet and say.
  void _knock() {
    final knocking = _onceAwake(_api.knock).catchError((Object _) {});
    _knocking = knocking;
    unawaited(knocking.whenComplete(() => _knocking = null));
  }

  /// Before a sign-in, which is not to be sent twice: an account may have been
  /// opened by the one the answer to was lost. So the server is waited for first.
  Future<void> _serverUp() async => _knocking;

  /// The server has been found at another address — see [ServerAddress]. It is
  /// the same server and the same session, so the app only has to knock there,
  /// and the player is told nothing but that the connection is back.
  void _onServerMoved() {
    if (!mounted) return;
    _socket.redial();
    if (screen == WBScreen.offline) unawaited(_bootstrap());
  }

  void _showOffline(String message) {
    if (!mounted) return;
    setState(() {
      busy = false;
      screen = WBScreen.offline;
      banner = _Notice.error(message);
    });
  }

  void _connectSocket() {
    final token = _session.token;
    if (token == null) return;

    _firstHello = true;
    _socketEvents?.cancel();
    _socketStatus?.cancel();
    // The handler has its own boundary — see [_onSocketEvent] — which covers a
    // frame it cannot read. This covers the other half: an error put on the
    // stream itself, which no `try` inside the handler can see and which would
    // otherwise leave the app with a dead subscription and no notice.
    _socketEvents = _socket.events.listen(_onSocketEvent, onError: (Object _) => _onBadFrame());
    _socketStatus = _socket.status.listen((status) {
      if (!mounted) return;
      if (status == SocketStatus.replaced) {
        _onReplaced();
      } else if (status == SocketStatus.disconnected) {
        setState(() => banner = const _Notice.error('Aloqa uzildi — qayta ulanmoqda…'));
        unawaited(_probeSessionAfterDropouts());
      } else if (status == SocketStatus.connected) {
        // Only what was said of the trouble goes with it. A new account is
        // welcomed while its first connection is still being made, and that
        // has to stay.
        setState(() {
          if (banner?.kind == _NoticeKind.error) banner = null;
        });
      }
    });
    _socket.connect(token);
  }

  /// The player has opened the account on another device, and the server has let
  /// go of this one. [GameSocket] does not dial again after that and nothing
  /// here may either: the other phone would lose the account, take it back, and
  /// so on.
  ///
  /// The duel, the team and the search are the other device's now. They are
  /// dropped rather than kept for later: `hello` hands over whatever there is
  /// if the player comes back.
  void _onReplaced() {
    // A question left open over the board could forfeit it.
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _dropLiveState();
      banner = null;
      screen = WBScreen.replaced;
      _takenOver = true;
    });
  }

  /// "Shu yerda davom etish": takes the account back from the other device.
  void continueHere() {
    if (!_takenOver) return;
    setState(() {
      _takenOver = false;
      banner = null;
      screen = me?.nickname == null ? WBScreen.onb2 : WBScreen.lobby;
    });
    _connectSocket();
    unawaited(_refreshSocial());
    unawaited(_refreshActiveTournament());
    _openPendingDeepLink();
  }

  // ------------------------------------------------------------------- auth

  /// Native onboarding flow: the platform account sheet returns an idToken,
  /// which the server checks before issuing the app session.
  Future<void> loginWithGoogle() async {
    if (busy) return;
    setState(() {
      busy = true;
      banner = null;
    });
    try {
      final idToken = await _google.signIn();
      if (idToken == null) {
        // The account sheet was dismissed — nothing went wrong, so no banner.
        if (mounted) setState(() => busy = false);
        return;
      }
      await _signInWithGoogle(idToken);
    } on ApiException catch (e) {
      _loginFailed(e);
    }
  }

  /// Trades Google's token for a session of our own.
  ///
  /// Nobody can tell beforehand whether there is an account behind it, and only
  /// a new one needs the terms agreed to. So the server is asked first, and the
  /// player only if it says so; the token is sent again with their answer. It
  /// lives in here and nowhere else, and is gone with the answer, whatever that
  /// is.
  Future<void> _signInWithGoogle(String idToken) async {
    try {
      await _serverUp();
      await _completeLogin(await _api.loginWithGoogle(idToken, acceptedTerms: _acceptedTerms));
    } on ApiException catch (e) {
      if (e.code != 'terms_required' || _acceptedTerms || !mounted) rethrow;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (_) => TermsDialog(onTerms: openTerms, onPrivacyPolicy: openPrivacyPolicy),
      );
      if (!mounted) return;
      if (accepted != true) {
        setState(() => busy = false);
        return;
      }
      await _completeLogin(await _api.loginWithGoogle(idToken, acceptedTerms: true));
    }
  }

  /// Browser sign-in uses Google's rendered button and event stream rather
  /// than `GoogleAuth.authenticate()`, which the web plugin does not support.
  Future<void> loginWithGoogleToken(String idToken) async {
    if (busy) return;
    setState(() {
      busy = true;
      banner = null;
    });
    try {
      await _signInWithGoogle(idToken);
    } on ApiException catch (e) {
      _loginFailed(e);
    }
  }

  /// Development escape hatch, offered only while [ApiConfig.googleServerClientId]
  /// is empty or a placeholder. It disappears as soon as a client ID is set, and
  /// is in no release build at all.
  Future<void> loginDev() async {
    if (busy) return;
    setState(() {
      busy = true;
      banner = null;
    });
    try {
      await _serverUp();
      final id = DateTime.now().millisecondsSinceEpoch % 1000000000;
      await _completeLogin(await _api.loginDev('player$id'));
    } on ApiException catch (e) {
      _loginFailed(e);
    }
  }

  /// Instagram-style sign-up: the player picks the nickname and password
  /// themselves, straight on the first onboarding screen.
  Future<void> registerWithPassword(String nickname, String email, String password) async {
    if (busy) return;
    setState(() {
      busy = true;
      banner = null;
    });
    try {
      await _serverUp();
      final result = await _api.registerWithPassword(nickname, email, password, acceptedTerms: true);
      await _completeLogin(result.login);
      if (!mounted) return;
      setState(() => banner = _Notice.success(result.recoveryEmailSent
          ? 'Emailni tasdiqlash kodi yuborildi — profilga kirib tasdiqlang.'
          : 'Akkaunt yaratildi. Emailni Profil bo‘limidan tasdiqlashingiz mumkin.'));
    } on ApiException catch (e) {
      // Said under the field it is about.
      if (e.code == 'nickname_invalid' || e.code == 'nickname_taken') {
        if (!mounted) return;
        setState(() {
          busy = false;
          _registerNickProblem = e.message;
        });
        return;
      }
      _loginFailed(e);
    }
  }

  /// Signs back in with the nickname and password chosen at registration.
  Future<void> loginWithPassword(String nickname, String password) async {
    if (busy) return;
    setState(() {
      busy = true;
      banner = null;
    });
    try {
      await _serverUp();
      final deviceToken = await _session.devices.forNickname(nickname);
      await _completeLogin(await _api.loginWithPassword(nickname, password, deviceToken: deviceToken));
    } on ApiException catch (e) {
      _loginFailed(e);
    }
  }

  Future<bool> requestPasswordReset(String email) async {
    if (busy) return false;
    setState(() {
      busy = true;
      banner = null;
    });
    try {
      final deliveryAvailable = await _api.requestPasswordReset(email);
      if (!mounted) return false;
      setState(() {
        busy = false;
        banner = deliveryAvailable
            ? const _Notice.success('Agar email tasdiqlangan bo‘lsa, tiklash kodi yuborildi.')
            : const _Notice.error('Pochta xizmati sozlanmagan — emailga kod yuborilmadi.');
      });
      return deliveryAvailable;
    } on ApiException catch (e) {
      if (!mounted) return false;
      setState(() {
        busy = false;
        banner = _Notice.error(e.message);
      });
      return false;
    } catch (_) {
      if (!mounted) return false;
      setState(() {
        busy = false;
        banner = const _Notice.error('So‘rovni yuborib bo‘lmadi. Aloqani tekshirib qayta urinib ko‘ring.');
      });
      return false;
    }
  }

  Future<bool> completePasswordReset(String email, String code, String newPassword) async {
    if (busy) return false;
    setState(() {
      busy = true;
      banner = null;
    });
    try {
      final owner = await _api.completePasswordReset(email, code, newPassword);
      if (owner != null) await _session.devices.keep(owner.userId, owner.nickname, owner.deviceToken);
      if (!mounted) return false;
      setState(() {
        busy = false;
        banner = const _Notice.success('Parol yangilandi. Endi yangi parol bilan kiring.');
      });
      return true;
    } on ApiException catch (e) {
      if (!mounted) return false;
      setState(() {
        busy = false;
        banner = _Notice.error(e.message);
      });
      return false;
    } catch (_) {
      if (!mounted) return false;
      setState(() {
        busy = false;
        banner = const _Notice.error('Parolni yangilab bo‘lmadi. Aloqani tekshirib qayta urinib ko‘ring.');
      });
      return false;
    }
  }

  /// The profile screen's "Parolni o'zgartirish".
  ///
  /// The server ends every session of the account with it, the one this was
  /// asked from included, and answers with a token that starts the next. The
  /// old one may be refused before that answer is here — see
  /// [_changingPassword].
  Future<PasswordChange> changePassword(String current, String fresh) async {
    const nothing = (changed: false, currentProblem: null, newProblem: null);
    if (busy) return nothing;
    setState(() {
      busy = true;
      banner = null;
      _changingPassword = true;
    });
    try {
      final login = await _api.changePassword(current, fresh);
      try {
        await _session.save(login.token, login.user, deviceToken: login.deviceToken);
      } on PlatformException {
        // The password is changed and this session has its token, whatever the
        // phone would not store. The next launch asks to sign in, that is all.
      }
      if (!mounted) return nothing;
      _socket.renew(login.token);
      setState(() {
        busy = false;
        me = login.user;
        banner = const _Notice.success("Parol o'zgardi. Boshqa qurilmalar akkauntdan chiqarildi.");
      });
      return (changed: true, currentProblem: null, newProblem: null);
    } on ApiException catch (e) {
      if (!mounted || e.isAfterSignOut) return nothing;
      _changingPassword = false;
      setState(() => busy = false);
      if (e.isAboutPassword) return (changed: false, currentProblem: e.message, newProblem: null);
      if (e.statusCode == 400 && e.code != 'no_password') {
        return (changed: false, currentProblem: null, newProblem: e.message);
      }
      if (e.code == 'network' || e.isNoAnswer) {
        // It may have been carried out and only the answer lost.
        setState(() => banner = const _Notice.error(
            "Aloqa uzildi. Parol o'zgargan bo'lishi mumkin: qayta kirish so'ralsa, yangisini ham sinab ko'ring."));
      } else {
        _onApiError(e);
      }
      return nothing;
    } catch (_) {
      if (!mounted) return nothing;
      setState(() {
        busy = false;
        banner = const _Notice.error("Parolni o'zgartirib bo'lmadi. Qayta urinib ko'ring.");
      });
      return nothing;
    } finally {
      _changingPassword = false;
    }
  }

  Future<({bool sent, String? passwordProblem})> requestRecoveryEmail(String email, String currentPassword) async {
    const notSent = (sent: false, passwordProblem: null);
    if (busy) return notSent;
    setState(() {
      busy = true;
      banner = null;
    });
    try {
      final sent = await _api.requestRecoveryEmail(email, currentPassword);
      final status = await _api.recoveryEmailStatus();
      if (!mounted) return notSent;
      setState(() {
        busy = false;
        passwordResetAvailable = status.passwordResetAvailable;
        recoveryEmailVerified = status.verified;
        recoveryEmailMasked = status.maskedEmail;
        recoveryEmailPending = status.pendingEmail;
        recoveryEmailResendAfterSeconds = status.resendAfterSeconds;
        banner = sent
            ? _Notice.success(status.verified && status.pendingEmail == null
                ? 'Tiklash emaili allaqachon tasdiqlangan.'
                : 'Tasdiqlash kodi emailga yuborildi.')
            : const _Notice.error('Pochta xizmati sozlanmagan — emailga kod yuborilmadi.');
      });
      return (sent: sent, passwordProblem: null);
    } on ApiException catch (e) {
      if (!mounted) return notSent;
      if (e.isAboutPassword) {
        // Said under the field it is about.
        setState(() => busy = false);
        return (sent: false, passwordProblem: e.message);
      }
      final latestStatus = e.code == 'recovery_code_wait' ? await _readRecoveryEmailStatus() : null;
      if (!mounted) return notSent;
      setState(() {
        busy = false;
        banner = _Notice.error(e.message);
        if (latestStatus != null) {
          passwordResetAvailable = latestStatus.passwordResetAvailable;
          recoveryEmailVerified = latestStatus.verified;
          recoveryEmailMasked = latestStatus.maskedEmail;
          recoveryEmailPending = latestStatus.pendingEmail;
          recoveryEmailResendAfterSeconds = latestStatus.resendAfterSeconds;
        }
      });
      return notSent;
    } catch (_) {
      if (!mounted) return notSent;
      setState(() {
        busy = false;
        banner = const _Notice.error('So‘rovni yuborib bo‘lmadi. Aloqani tekshirib qayta urinib ko‘ring.');
      });
      return notSent;
    }
  }

  Future<bool> verifyRecoveryEmail(String code) async {
    if (busy) return false;
    setState(() {
      busy = true;
      banner = null;
    });
    try {
      await _api.verifyRecoveryEmail(code);
      final status = await _api.recoveryEmailStatus();
      if (!mounted) return false;
      setState(() {
        busy = false;
        passwordResetAvailable = status.passwordResetAvailable;
        recoveryEmailVerified = status.verified;
        recoveryEmailMasked = status.maskedEmail;
        recoveryEmailPending = status.pendingEmail;
        recoveryEmailResendAfterSeconds = status.resendAfterSeconds;
        banner = const _Notice.success('Tiklash emaili tasdiqlandi.');
      });
      return status.verified;
    } on ApiException catch (e) {
      if (!mounted) return false;
      setState(() {
        busy = false;
        banner = _Notice.error(e.message);
      });
      return false;
    } catch (_) {
      if (!mounted) return false;
      setState(() {
        busy = false;
        banner = const _Notice.error('Emailni tasdiqlab bo‘lmadi. Aloqani tekshirib qayta urinib ko‘ring.');
      });
      return false;
    }
  }

  Future<RecoveryEmailStatus?> _readRecoveryEmailStatus() async {
    try {
      return await _api.recoveryEmailStatus();
    } catch (_) {
      return null;
    }
  }

  Future<void> _completeLogin(SignedIn result) async {
    await _session.save(result.token, result.user, deviceToken: result.deviceToken);
    if (!mounted) return;
    me = result.user;
    _acceptedTerms = false;
    _connectSocket();
    setState(() {
      busy = false;
      screen = result.needsNickname ? WBScreen.onb2 : WBScreen.lobby;
    });
    unawaited(_refreshSocial());
    unawaited(_refreshActiveTournament());
    _openPendingDeepLink();
  }

  void _loginFailed(ApiException e) {
    if (!mounted) return;
    setState(() {
      busy = false;
      banner = _Notice.error(e.message);
    });
  }

  // ------------------------------------------------------- session lifetime

  /// True when the failure means the session is over rather than that one call
  /// went wrong — see [ApiException.endsSession], which [Session.restore] holds
  /// to the same rule.
  bool _isSessionOver(ApiException e) => e.endsSession;

  /// The single place an API failure is turned into UI. Anything that ends the
  /// session drops it and returns to onboarding; everything else is a banner.
  /// Before this existed a token that expired mid-session left the app in a
  /// reconnect loop with no way out but reinstalling.
  void _onApiError(ApiException e) {
    if (!mounted || e.isAfterSignOut) return;
    if (_isSessionOver(e)) {
      if (_changingPassword) return;
      unawaited(_endSession(const _Notice.info("Sessiya tugadi — qaytadan kiring")));
      return;
    }
    setState(() => banner = _Notice.error(e.message));
  }

  /// Drops everything tied to the logged-in player and returns to onboarding.
  Future<void> _endSession(_Notice? notice, {bool forgetGoogle = true}) async {
    _socketEvents?.cancel();
    _socketStatus?.cancel();
    _socketEvents = null;
    _socketStatus = null;
    await _socket.disconnect();
    if (forgetGoogle) {
      // The browser sign-in button owns the web plugin initialization; the
      // phone flow uses this GoogleAuth instance instead.
      if (kIsWeb) {
        await adminGoogleSignOut();
      } else {
        await _google.signOut();
      }
    }
    // It may have been changed since they signed in, and they will sign in again
    // by the one they have now.
    final leaving = me;
    if (leaving != null) await _session.devices.rename(leaving);
    await _session.clear();
    if (!mounted) return;
    setState(() {
      me = null;
      profile = null;
      passwordResetAvailable = false;
      recoveryEmailVerified = false;
      recoveryEmailMasked = null;
      recoveryEmailPending = null;
      recoveryEmailResendAfterSeconds = 0;
      board = null;
      history = null;
      blockedUsers = null;
      friends = const [];
      friendRequests = const [];
      _resetSearchState();
      _sentRequests.clear();
      favoriteWords = const [];
      _dropLiveState();
      _walkoversTold.clear();
      activeTournament = null;
      tournamentDetail = null;
      _viewingTournamentId = null;
      organizingTournament = null;
      organizingParticipants = null;
      tournamentBrowseList = const [];
      _tournamentBrowseLoading = false;
      _tournamentBrowseLoadingMore = false;
      _tournamentBrowseHasMore = true;
      _tournamentBrowsePage = 0;
      nickname = '';
      nickState = NickState.idle;
      busy = false;
      banner = notice;
      _takenOver = false;
      screen = WBScreen.onb1;
    });
  }

  /// Everything the socket has told: a new connection tells it again.
  void _dropLiveState() {
    duel = null;
    duelError = '';
    duelChat = const [];
    duelReaction = null;
    duelPowerUps = const DuelPowerUps();
    finished = null;
    spectating = null;
    teamSpectating = null;
    screenBeforeSpectate = null;
    _watching = false;
    outgoingInvite = null;
    incomingInvite = null;
    _settledInviteId = null;
    _inviteStartedAt = null;
    queuedAt = null;
    teamPartner = null;
    teamDuel = null;
    teamDuelError = '';
    teamChat = const [];
    teamReaction = null;
    teamFinished = null;
    outgoingTeamInvite = null;
    incomingTeamInvite = null;
    _settledTeamInviteId = null;
    _teamInviteStartedAt = null;
    teamQueuedAt = null;
    _leavingTeamQueue?.cancel();
    _leavingTeamQueue = null;
    _teamLeaveUnanswered = false;
    _teamCancelUnsent = false;
    _joining = null;
    _forfeitedDuelId = null;
    _forfeitedTeamDuelId = null;
    _justConnected?.cancel();
    _justConnected = null;
    _resultWait?.cancel();
    _resultWait = null;
    tournamentInvite = null;
    tournamentMatchReady = null;
    _startingTournamentMatch = null;
    _news.clear();
    _shownNews = null;
    _chatRefusal = null;
    _said.clear();
  }

  /// The profile screen's "Chiqish".
  Future<void> logout() async {
    try {
      final leaving = me;
      final deviceToken = leaving == null ? null : await _session.devices.forAccount(leaving.id);
      final next = await _api.logout(deviceToken: deviceToken);
      if (leaving != null && next != null) await _session.devices.keep(leaving.id, leaving.nickname, next);
    } catch (_) {
      // Best-effort: network or server failure must not prevent local sign out.
    }
    await _endSession(null);
  }

  /// "Shu qurilmadan chiqish", on the phone the player has left for another one.
  /// Without a word to the server: signing out there ends the account's sessions
  /// everywhere, the one being played on the other device included.
  Future<void> leaveThisDevice() => _endSession(null);

  /// The profile screen's "Akkauntni o'chirish", after its confirmation.
  Future<void> deleteAccount() async {
    if (busy) return;
    setState(() => busy = true);
    final deleted = me?.id;
    Future<void> leave() async {
      await _endSession(const _Notice.success("Akkaunt o'chirildi"));
      if (deleted != null) await _session.devices.forget(deleted);
    }

    try {
      await _api.deleteAccount();
      await leave();
    } on ApiException catch (e) {
      // A token that is already dead means the account is gone either way.
      if (_isSessionOver(e)) {
        await leave();
        return;
      }
      if (!mounted) return;
      setState(() {
        busy = false;
        banner = _Notice.error(e.message);
      });
    }
  }

  /// The socket cannot report a 401: a refused handshake looks exactly like a
  /// dead network. After a couple of failed reconnects the token is checked
  /// over REST, which can say which one it is.
  Future<void> _probeSessionAfterDropouts() async {
    if (_session.token == null || _socket.failedAttempts < 2) return;
    try {
      await _api.me();
    } on ApiException catch (e) {
      if (_isSessionOver(e) && !_changingPassword) {
        await _endSession(const _Notice.info("Sessiya tugadi — qaytadan kiring"));
      }
    }
  }

  // --------------------------------------------------------------- nickname

  void setNick(String value) {
    final raw = value.length > 16 ? value.substring(0, 16) : value;
    _nickDebounce?.cancel();

    setState(() {
      nickname = raw;
      nickSuggestions = const [];
      nickError = '';
      nickState = raw.trim().isEmpty ? NickState.idle : NickState.checking;
    });
    if (raw.trim().isEmpty) return;

    // The server owns the rules; ask it, but not on every keystroke.
    final request = ++_nickRequest;
    _nickDebounce = Timer(const Duration(milliseconds: 400), () async {
      try {
        final result = await _api.checkNickname(raw);
        if (!mounted || request != _nickRequest) return;
        setState(() {
          if (result.available) {
            nickState = NickState.free;
            nickError = '';
          } else if (result.suggestions.isNotEmpty) {
            nickState = NickState.taken;
            nickSuggestions = result.suggestions;
          } else {
            nickState = NickState.bad;
            nickError = result.reason ?? 'Taxallus mos emas';
          }
        });
      } on ApiException catch (e) {
        if (!mounted || request != _nickRequest) return;
        setState(() {
          nickState = NickState.bad;
          nickError = e.message;
        });
      }
    });
  }

  Future<void> claimNickname() async {
    if (busy || nickState != NickState.free) return;
    setState(() => busy = true);
    try {
      final user = await _api.claimNickname(nickname);
      if (!mounted) return;
      me = user;
      setState(() {
        busy = false;
        screen = WBScreen.lobby;
      });
      unawaited(_refreshSocial());
      _openPendingDeepLink();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        nickState = switch (e.code) {
          // Someone claimed it between the check and the save.
          'nickname_taken' => NickState.taken,
          'nickname_locked' => NickState.locked,
          _ => NickState.bad,
        };
        nickError = e.message;
      });
      if (e.code == 'nickname_locked') unawaited(_takeGivenNickname(e.message));
    }
  }

  /// An administrator has named this player while they were choosing: that is
  /// their nickname now, so there is nothing left to ask them here.
  Future<void> _takeGivenNickname(String reason) async {
    try {
      final user = await _api.me();
      if (!mounted || user.nickname == null || screen != WBScreen.onb2) return;
      setState(() {
        me = user;
        screen = WBScreen.lobby;
        banner = _Notice.info(reason);
      });
      unawaited(_refreshSocial());
      _openPendingDeepLink();
    } catch (_) {
      // The reason is on the screen already.
    }
  }

  // ---------------------------------------------------------------- loading

  /// The one failure a loader could not report, and the only one that stranded
  /// a screen for good.
  ///
  /// `on ApiException` covers the call going wrong; it does not cover the call
  /// going right and the body not being what this version of the app knows how
  /// to read — a field dropped, a date in a shape `DateTime.parse` refuses,
  /// either of which a rolling deploy can serve for as long as it takes to roll.
  /// That throws a `FormatException` or a `TypeError` from inside the `try`,
  /// matches no `on` clause, and escapes an `unawaited` future where nothing is
  /// waiting to catch it. The screen keeps its spinner — no banner, no retry,
  /// nothing but leaving and coming back. [_bootstrap] has had the same
  /// fallback since the day a malformed session response did this to the
  /// loading screen; the loaders were simply never given one.
  void _onLoadFailure() {
    if (!mounted) return;
    setState(() => banner = const _Notice.error("Ma'lumotni o'qib bo'lmadi"));
  }

  Future<void> _refreshSocial() async {
    try {
      final friendList = await _api.friends();
      final requests = await _api.friendRequests();
      if (!mounted) return;
      setState(() {
        friends = friendList;
        friendRequests = requests;
      });
    } on ApiException catch (e) {
      // The lobby still works without the counters, so a failure here is
      // silent — unless it is the session itself that has gone.
      if (_isSessionOver(e)) _onApiError(e);
    } catch (_) {
      // Silent for the same reason, and unlike the loaders below there is no
      // spinner behind this one: the friends list keeps whatever it last had.
      // Caught all the same, because escaping is what does the damage.
    }
  }

  /// Runs [_socialRefresh] exactly while [socialOnScreen] says the counters
  /// are in front of the player, and never a second one beside it.
  void _syncSocialRefresh() {
    // Null only before the engine's first report, at launch, with the app on
    // screen.
    final state = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    if (socialOnScreen(state, screen)) {
      _socialRefresh ??= Timer.periodic(_socialRefreshInterval, (_) => unawaited(_refreshSocial()));
    } else {
      _socialRefresh?.cancel();
      _socialRefresh = null;
    }
  }

  Future<void> _loadBoard() async {
    try {
      final data = boardGlobal ? await _api.globalLeaderboard() : await _api.friendsLeaderboard();
      if (!mounted) return;
      setState(() => board = data);
    } on ApiException catch (e) {
      _onApiError(e);
    } catch (_) {
      _onLoadFailure();
    }
  }

  Future<void> _loadProfile() async {
    unawaited(_loadFavorites());
    final told = _meTold;
    try {
      final data = await _api.profile();
      final recovery = await _api.recoveryEmailStatus();
      if (!mounted) return;
      setState(() {
        profile = data;
        if (told == _meTold) me = data.user;
        passwordResetAvailable = recovery.passwordResetAvailable;
        recoveryEmailVerified = recovery.verified;
        recoveryEmailMasked = recovery.maskedEmail;
        recoveryEmailPending = recovery.pendingEmail;
        recoveryEmailResendAfterSeconds = recovery.resendAfterSeconds;
      });
    } on ApiException catch (e) {
      _onApiError(e);
    } catch (_) {
      _onLoadFailure();
    }
  }

  /// The list is left in place while it reloads, so returning to the screen
  /// shows the battles it had rather than flashing the spinner again.
  Future<void> _loadHistory() async {
    try {
      final data = await _api.matchHistory();
      if (!mounted) return;
      setState(() => history = data);
    } on ApiException catch (e) {
      _onApiError(e);
    } catch (_) {
      _onLoadFailure();
    }
  }

  Future<void> _loadBlockedUsers() async {
    try {
      final data = await _api.blockedUsers();
      if (!mounted) return;
      setState(() => blockedUsers = data);
    } on ApiException catch (e) {
      _onApiError(e);
    } catch (_) {
      _onLoadFailure();
    }
  }

  Future<void> _loadPractice() async {
    unawaited(_loadRareDrills());
    unawaited(_loadFavorites());
    try {
      final word = await _api.practiceWord();
      if (!mounted) return;
      setState(() {
        practiceWord = word;
        practiceHints = const [];
        practiceHintLetter = null;
        practiceHintLength = HintLengthFilter.all;
      });
    } on ApiException catch (e) {
      _onApiError(e);
    } catch (_) {
      _onLoadFailure();
    }
  }

  Future<void> _loadRareDrills() async {
    try {
      final list = await _api.practiceDrills(offset: _rareDrillOffset);
      if (!mounted || list.isEmpty) return;
      setState(() => rareDrills = list);
    } on ApiException catch (e) {
      if (_isSessionOver(e)) _onApiError(e);
    } catch (_) {
      // Offline / transient failures keep PracticeScreen fallback catalog active.
    }
  }

  void _rotateRareDrillPrompt() {
    setState(() => _rareDrillOffset++);
    unawaited(_loadRareDrills());
  }

  Future<void> _loadFavorites() async {
    if (favoriteWords.isEmpty) {
      final cached = await FavoriteWordsStore.load();
      if (mounted && cached.isNotEmpty && favoriteWords.isEmpty) {
        setState(() => favoriteWords = cached);
      }
    }
    try {
      final remote = await _api.favorites();
      if (!mounted) return;
      setState(() => favoriteWords = remote);
      unawaited(FavoriteWordsStore.save(remote));
    } on ApiException catch (e) {
      if (_isSessionOver(e)) _onApiError(e);
    } catch (_) {
      // Keep locally cached favorites when offline.
    }
  }

  Future<void> _toggleFavorite(FavoriteWordDto entry) async {
    final exists = FavoriteWordsStore.containsWord(favoriteWords, entry.word);
    if (exists) {
      await _removeFavoriteWord(entry.word);
      return;
    }
    final optimistic = FavoriteWordsStore.upsert(favoriteWords, entry);
    setState(() => favoriteWords = optimistic);
    unawaited(FavoriteWordsStore.save(optimistic));
    try {
      final saved = await _api.bookmarkFavorite(
        entry.word,
        ipa: entry.ipa,
        meaning: entry.meaning,
      );
      if (!mounted) return;
      final synced = FavoriteWordsStore.upsert(favoriteWords, saved);
      setState(() => favoriteWords = synced);
      unawaited(FavoriteWordsStore.save(synced));
    } on ApiException catch (e) {
      if (_isSessionOver(e)) _onApiError(e);
    } catch (_) {
      // Optimistic cache stays usable offline.
    }
  }

  Future<void> _removeFavoriteWord(String word) async {
    final optimistic = FavoriteWordsStore.remove(favoriteWords, word);
    setState(() => favoriteWords = optimistic);
    unawaited(FavoriteWordsStore.save(optimistic));
    try {
      await _api.removeFavorite(word);
    } on ApiException catch (e) {
      if (_isSessionOver(e)) _onApiError(e);
    } catch (_) {
      // Deletion remains reflected locally.
    }
  }

  /// The bot picker's topic row. Fetched only while it is empty: the themes a
  /// server build offers cannot change under a running app. Silent on failure
  /// like [_refreshActiveTournament] — without them the picker is the strength
  /// slider it was before themes existed, which is a working screen.
  Future<void> _loadBotThemes() async {
    if (botThemes.isNotEmpty) return;
    try {
      final list = await _api.wordThemes();
      if (!mounted) return;
      setState(() => botThemes = list);
    } on ApiException catch (e) {
      if (_isSessionOver(e)) _onApiError(e);
    } catch (_) {
      // Silent, as above.
    }
  }

  Future<void> loadHints({String? letter, HintLengthFilter? length}) async {
    final word = practiceWord;
    if (word == null) return;
    final targetLetter = HintFilterHelper.normalizeLetter(letter ?? practiceHintLetter) ??
        word.word.substring(word.word.length - 1).toLowerCase();
    final targetLength = length ?? practiceHintLength;
    try {
      final hints = await _api.practiceHints(
        targetLetter,
        minLength: targetLength.minLength,
        maxLength: targetLength.maxLength,
      );
      if (!mounted) return;
      final currentLetter = HintFilterHelper.normalizeLetter(practiceHintLetter) ??
          practiceWord?.word.substring(practiceWord!.word.length - 1).toLowerCase();
      if (currentLetter != targetLetter || practiceHintLength != targetLength) return;
      setState(() => practiceHints = hints);
    } on ApiException catch (_) {
      // The hint button is optional; stay quiet if it fails.
    }
  }

  void _onPracticeHintFilterChanged(String letter, HintLengthFilter length) {
    setState(() {
      practiceHintLetter = letter;
      practiceHintLength = length;
    });
    unawaited(loadHints(letter: letter, length: length));
  }

  Future<PracticeCheckDto> _checkPracticeWord(String candidate, {String? requiredLetter}) async {
    final word = practiceWord;
    final needLetter = requiredLetter ??
        (word == null || word.word.isEmpty
            ? null
            : word.word.substring(word.word.length - 1).toLowerCase());
    try {
      return await _api.checkPracticeWord(candidate, requiredLetter: needLetter);
    } on ApiException catch (e) {
      if (_isSessionOver(e)) _onApiError(e);
      return const PracticeCheckDto(valid: true);
    } catch (_) {
      // Network hiccup: accept rule-valid practice input locally rather than blocking solo practice.
      return const PracticeCheckDto(valid: true);
    }
  }

  // ------------------------------------------------------------ tournaments

  /// The lobby's low-key "a tournament is being played" card. Silent on
  /// failure, the same way `_refreshSocial` is: the lobby works without it.
  Future<void> _refreshActiveTournament() async {
    try {
      final list = await _api.activeTournaments();
      if (!mounted) return;
      setState(() => activeTournament = list.isEmpty ? null : list.first);
    } on ApiException catch (e) {
      if (_isSessionOver(e)) _onApiError(e);
    } catch (_) {
      // Silent, as above.
    }
  }

  /// [quiet] when nobody has asked for it and what is on show will do.
  Future<void> _loadTournamentDetail(int id, {bool quiet = false}) async {
    try {
      final data = await _api.tournamentDetail(id);
      if (!mounted || id != _viewingTournamentId) return;
      setState(() {
        tournamentDetail = data;
        _tournamentHidden = false;
      });
    } on ApiException catch (e) {
      // Not a failure: a link reaches people the tournament is not for, and
      // somebody can be taken out of one they are looking at.
      if (mounted && e.code == 'tournament_not_found') {
        if (id != _viewingTournamentId) return;
        setState(() {
          tournamentDetail = null;
          _tournamentHidden = true;
        });
        return;
      }
      if (!quiet || _isSessionOver(e)) _onApiError(e);
    } catch (_) {
      if (!quiet) _onLoadFailure();
    }
  }

  /// Asks after the tournaments the player has before them. That one was called
  /// off is said once, and a phone that was asleep or had no connection just
  /// then is not told again.
  void _recheckTournaments() {
    final viewing = _viewingTournamentId;
    if (screen == WBScreen.tournamentBracket && viewing != null) {
      unawaited(_loadTournamentDetail(viewing, quiet: tournamentDetail != null));
    }
    if (screen == WBScreen.organizeTournamentManage) unawaited(_loadOrganizingParticipants(quiet: true));
    unawaited(_checkTournamentInvite());
    unawaited(_checkReadyMatch());
  }

  /// Takes an invite away whose tournament is not there to be played any more.
  Future<void> _checkTournamentInvite() async {
    final invite = tournamentInvite;
    if (invite == null) return;
    var what = "turniri bekor qilindi";
    try {
      final detail = await _api.tournamentDetail(invite.tournamentId);
      if (!detail.isCancelled) return;
    } on ApiException catch (e) {
      if (_isSessionOver(e)) _onApiError(e);
      // What somebody is told whose seat in a private one was taken back.
      if (e.code != 'tournament_not_found') return;
      what = "turniriga taklif endi amalda emas";
    } catch (_) {
      // Silent: the invite is no worse than it was, and the server refuses an
      // answer to one that is over.
      return;
    }
    // Another invite, or the same one offered anew: this answer is older.
    if (!mounted || !identical(tournamentInvite, invite)) return;
    setState(() {
      _dropTournamentInvite();
      _tell(_Notice.info("'${invite.name}' $what"));
    });
  }

  /// Closes the invite, and the screen it may be open on: there is nothing on
  /// that one without it.
  void _dropTournamentInvite() {
    tournamentInvite = null;
    if (screen == WBScreen.tournamentInvite) screen = WBScreen.lobby;
  }

  /// Opens the bracket screen — for the tournament's own participants and for
  /// a spectator alike, since the screen is read-only either way.
  ///
  /// A duel comes first: a bracket asked for during one, by a link or by a
  /// request that `match.found` has overtaken, waits in [_pendingDeepLink].
  void openTournamentBracket(int id) {
    if (_inDuel || _takenOver) {
      _pendingDeepLink = Uri.parse(ApiConfig.tournamentLink(id));
      return;
    }
    setState(() {
      _viewingTournamentId = id;
      _tournamentHidden = false;
      _tournamentCancelled = false;
      tournamentDetail = null;
    });
    go(WBScreen.tournamentBracket);
    unawaited(_loadTournamentDetail(id));
  }

  /// The bracket screen's own "Ha, bekor qilish" — only ever wired up for the
  /// tournament's own organizer (see [TournamentBracketScreen]'s visibility
  /// check), so unlike [cancelOrganizedTournament] this acts on whichever
  /// tournament is currently open rather than the one just being set up.
  Future<void> cancelViewedTournament() async {
    final detail = tournamentDetail;
    if (detail == null || busy) return;
    setState(() => busy = true);
    try {
      await _api.cancelTournament(detail.id);
      if (!mounted) return;
      setState(() {
        busy = false;
        tournamentDetail = null;
        if (organizingTournament?.id == detail.id) organizingTournament = null;
      });
      go(WBScreen.lobby);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        banner = _Notice.error(e.message);
      });
    }
  }

  /// Wires up Android App Links: a tournament shared as
  /// [ApiConfig.tournamentLink] and tapped while the app is
  /// already installed lands straight on that tournament's bracket — see
  /// [_handleDeepLink]. iOS has no Universal Links entitlement yet, so a
  /// shared link there never reaches this app at all; it just opens in a
  /// browser, which is the expected fallback for now.
  void _listenForDeepLinks() {
    _appLinks.getInitialLink().then((uri) {
      if (uri != null) _handleDeepLink(uri);
    });
    _linkSub = _appLinks.uriLinkStream.listen(_handleDeepLink, onError: (Object _) {});
  }

  /// Parses `/t/<id>` out of a shared tournament link and jumps to its
  /// bracket, the same screen [openTournamentBracket] already opens from the
  /// lobby's own "active tournament" card.
  ///
  /// A link that arrives before login has finished has nowhere to land yet:
  /// [me] is only ever set once a session is restored or a login completes,
  /// which is the same "signed in" point every tournament REST call already
  /// waits for (see the calls right after [_bootstrap] and [_completeLogin]).
  /// A cold launch runs [_bootstrap] unawaited, so the tap that started the
  /// app reliably loses that race — the link waits in [_pendingDeepLink] and
  /// is opened from those two places instead of being thrown away.
  ///
  /// A player who has no nickname yet comes to choose one first, and the link
  /// opens after that, from [claimNickname]. Opened at once it would replace
  /// the only screen that asks for it.
  void _handleDeepLink(Uri uri) {
    if (!mounted) return;
    if (me?.nickname == null) {
      _pendingDeepLink = uri;
      return;
    }
    // Any app and any page may send one. `pathSegments` would decode what is in
    // it, and throws at what is no text.
    final id = int.tryParse(RegExp(r'^/t/([0-9]{1,18})$').firstMatch(uri.path)?.group(1) ?? '');
    if (id == null) return;
    openTournamentBracket(id);
  }

  /// Opens the link that was waiting on sign-in, on a nickname or on the end of
  /// a duel, if there was one. Only one is ever held: a second link arriving
  /// before the first could be opened is the newer intent, and the older one is
  /// what the player has already moved on from.
  void _openPendingDeepLink() {
    final pending = _pendingDeepLink;
    if (pending == null) return;
    _pendingDeepLink = null;
    _handleDeepLink(pending);
  }

  void openTournamentInvite() => go(WBScreen.tournamentInvite);

  void acceptTournamentInvite() {
    final invite = tournamentInvite;
    if (invite == null) return;
    _socket.send('tournament.accept', {'tournamentId': invite.tournamentId});
    setState(() => tournamentInvite = null);
    go(WBScreen.lobby);
  }

  void declineTournamentInvite() {
    final invite = tournamentInvite;
    if (invite == null) return;
    _socket.send('tournament.decline', {'tournamentId': invite.tournamentId});
    setState(() => tournamentInvite = null);
    go(WBScreen.lobby);
  }

  /// The lobby's "Boshlash" tap on a ready tournament match. Either player may
  /// press it — both already committed to playing by accepting the tournament
  /// — and the duel that follows arrives through the ordinary `match.found`
  /// path, tagged as a tournament match only on the server.
  ///
  /// The button goes while the server is asked, and comes back when the answer
  /// is an error: it is the only way into the match, and the server does not
  /// offer it again before the next reconnect. A tap that never left the phone
  /// gets no answer at all, so it keeps its button and says so, the way
  /// [startBotBattle] does.
  void startReadyTournamentMatch() {
    final ready = tournamentMatchReady;
    if (ready == null) return;
    if (!_socket.send('tournament.match_start', {'tournamentMatchId': ready.tournamentMatchId})) {
      setState(() => banner = const _Notice.error("Aloqa yo'q — jang boshlanmadi"));
      return;
    }
    setState(() {
      tournamentMatchReady = null;
      _startingTournamentMatch = ready;
    });
  }

  /// Takes the "Boshlash" card away once its match is being played, or has been.
  ///
  /// The opponent may have started it as well, and nothing says so here:
  /// `match.found` does not tell what a duel is played for, and the two of them
  /// may be playing an ordinary one. So the bracket is asked — when it moves,
  /// and after every duel, since the news of a start goes out before the start
  /// is on record.
  Future<void> _checkReadyMatch() async {
    final ready = tournamentMatchReady;
    if (ready == null) return;
    try {
      final detail = await _api.tournamentDetail(ready.tournamentId);
      // Another match, or the same one offered anew: this answer is older.
      if (!mounted || !identical(tournamentMatchReady, ready)) return;
      final begun = detail.rounds
          .expand((round) => round.matches)
          .any((match) => match.id == ready.tournamentMatchId && (match.isLive || match.isDone));
      if (begun || detail.isCancelled) setState(() => tournamentMatchReady = null);
    } on ApiException catch (e) {
      if (_isSessionOver(e)) _onApiError(e);
    } catch (_) {
      // Silent: the card is no worse than it was, and the server refuses a
      // match that is over.
    }
  }

  /// The refusals that say the match itself is over, called off, or already
  /// being played. Asking again could only bring the same answer, so they alone
  /// do not give the button back.
  static const _matchGone = {'match_not_found', 'not_your_match', 'match_not_ready', 'tournament_cancelled'};

  // --------------------------------------------- tournaments: self-organized

  void openOrganizeTournament() => go(WBScreen.organizeTournamentSetup);

  /// The organize screen's "Taklif yuborish"/"Turnir yaratish": creates the
  /// tournament, then — for a friends-only one — invites every chosen friend
  /// one by one, the server checking each against the friend list itself so a
  /// friend removed in the meantime is simply skipped rather than failing the
  /// whole batch. A public tournament has no invitees to loop over — strangers
  /// self-join later from the browse screen instead.
  Future<void> createAndInviteTournament(int size, List<UserDto> invitees, bool isPublic) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final created = await _api.createTournament("${me?.label ?? "O'yinchi"} turniri", size, isPublic);
      var failed = 0;
      if (!isPublic) {
        for (final invitee in invitees) {
          try {
            await _api.inviteToTournament(created.id, invitee.id);
          } on ApiException {
            failed++;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        busy = false;
        organizingTournament = created;
        organizingParticipants = null;
        if (failed > 0) _news.add(_Notice.error("$failed ta taklifni yuborib bo'lmadi"));
      });
      go(WBScreen.organizeTournamentManage);
      unawaited(_loadOrganizingParticipants());
    } on ApiException catch (e) {
      _tournamentNotCreated(e);
    }
  }

  /// The 2v2 half of [createAndInviteTournament]: creates a `team` tournament
  /// — always friends-only, since nobody can self-join one — and invites each
  /// chosen pair with a single call, the server checking the organizer against
  /// both members of it.
  Future<void> createAndInviteTeamTournament(int size, List<(UserDto, UserDto)> teams) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final created = await _api.createTournament("${me?.label ?? "O'yinchi"} turniri", size, false, format: 'team');
      var failed = 0;
      for (final team in teams) {
        try {
          await _api.inviteTeamToTournament(created.id, team.$1.id, team.$2.id);
        } on ApiException {
          failed++;
        }
      }
      if (!mounted) return;
      setState(() {
        busy = false;
        organizingTournament = created;
        organizingParticipants = null;
        if (failed > 0) _news.add(_Notice.error("$failed ta jamoani taklif qilib bo'lmadi"));
      });
      go(WBScreen.organizeTournamentManage);
      unawaited(_loadOrganizingParticipants());
    } on ApiException catch (e) {
      _tournamentNotCreated(e);
    }
  }

  void _tournamentNotCreated(ApiException e) {
    if (!mounted) return;
    setState(() {
      busy = false;
      // The player never typed that name, so where it comes from is said too.
      banner = _Notice.error(e.code == 'name_offensive'
          ? '${e.message}. Turnir taxallusingiz bilan nomlanadi.'
          : e.message);
    });
  }

  /// [quiet] when nobody has asked for it and what is on show will do.
  Future<void> _loadOrganizingParticipants({bool quiet = false}) async {
    final tournament = organizingTournament;
    if (tournament == null) return;
    try {
      final detail = await _api.tournamentDetail(tournament.id);
      final rows = await _api.tournamentParticipants(tournament.id);
      if (!mounted || organizingTournament?.id != tournament.id) return;
      if (detail.status == 'in_progress' || detail.status == 'completed') {
        setState(() {
          organizingTournament = null;
          organizingParticipants = null;
        });
        if (screen == WBScreen.organizeTournamentManage) openTournamentBracket(tournament.id);
        return;
      }
      // An admin can call it off as well, and an organizer with no seat of
      // their own in it is not told.
      if (detail.status == 'cancelled') {
        setState(() {
          _dropOrganized();
          _tell(_Notice.info("'${tournament.name}' turniri bekor qilindi"));
        });
        return;
      }
      setState(() {
        organizingParticipants = rows;
        organizingTournament = TournamentSummary(
          id: tournament.id,
          name: tournament.name,
          size: detail.size,
          status: detail.status,
          visibility: detail.visibility,
          kind: detail.kind,
          acceptedCount: rows.where((row) => row.seatAccepted).length,
          minRating: detail.minRating,
          format: detail.format,
        );
      });
    } on ApiException catch (e) {
      if (!quiet || _isSessionOver(e)) _onApiError(e);
    } catch (_) {
      if (!quiet) _onLoadFailure();
    }
  }

  /// The manage screen's "x" beside a participant: takes their seat back, after
  /// asking.
  Future<void> removeParticipant(TournamentParticipantView seat) async {
    final tournament = organizingTournament;
    if (tournament == null || busy) return;
    final name = seat.user?.label ?? '#${seat.userId}';
    final partnerId = seat.partnerUserId;
    final partner = seat.partner?.label ?? '#$partnerId';
    final what = seat.userId == me?.id
        ? "O'zingiz o'ynamaysiz, lekin turnirni siz boshqarishda davom etasiz."
        : partnerId != null
            ? "$name va $partner bitta o'rinni egallagan: ikkalasi ham ro'yxatdan chiqadi."
            : seat.accepted
                ? 'U turnirda qatnashmaydi.'
                : seat.seatDeclined
                    ? "U taklifni rad etgan, endi ro'yxatda ham ko'rinmaydi."
                    : "Unga yuborilgan taklif bekor bo'ladi.";
    final next = tournament.visibility == 'public'
        ? "Bo'shagan o'ringa istalgan o'yinchi qo'shilishi mumkin."
        : "Bo'shagan o'ringa boshqa do'stingizni taklif qila olasiz.";
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => WBDialog(
        title: partnerId == null ? '$name chiqarilsinmi?' : 'Jamoa chiqarilsinmi?',
        actions: [
          WBButton(
            onTap: () => Navigator.of(context).pop(true),
            tone: WBTone.red,
            label: 'Chiqarish',
            height: 52,
          ),
          WBButton.quiet(
            onTap: () => Navigator.of(context).pop(false),
            label: 'Bekor qilish',
            height: 52,
          ),
        ],
        child: WBDialog.message('$what $next'),
      ),
    );
    if (!mounted || answer != true) return;
    await _changeSeats(tournament.id, () => _api.removeFromTournament(tournament.id, seat.userId));
  }

  /// Offers a free seat to one friend, or to the two of a 2v2 seat.
  Future<void> inviteToOrganizedTournament(List<UserDto> guests) async {
    final tournament = organizingTournament;
    if (tournament == null) return;
    await _changeSeats(
      tournament.id,
      () => guests.length == 1
          ? _api.inviteToTournament(tournament.id, guests.single.id)
          : _api.inviteTeamToTournament(tournament.id, guests[0].id, guests[1].id),
    );
  }

  /// Makes one [change] to the seats of the player's own tournament and reads
  /// them again — also when it is refused, since the list it was made from was
  /// then out of date.
  Future<void> _changeSeats(int tournamentId, Future<void> Function() change) async {
    if (busy) return;
    setState(() {
      busy = true;
      banner = null;
    });
    _Notice? refusal;
    try {
      await change();
    } on ApiException catch (e) {
      if (_isSessionOver(e)) {
        _onApiError(e);
        return;
      }
      refusal = _Notice.error(e.message);
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      if (refusal != null) banner = refusal;
    });
    if (organizingTournament?.id == tournamentId) await _loadOrganizingParticipants(quiet: refusal != null);
  }

  /// Closes the setup of a tournament that has been called off.
  void _dropOrganized() {
    organizingTournament = null;
    organizingParticipants = null;
    if (screen == WBScreen.organizeTournamentManage) screen = WBScreen.lobby;
  }

  /// The manage screen's "Turnirni boshlash", once everyone invited has
  /// accepted. Success drops straight into the live bracket — the same screen
  /// any spectator or participant would open on it.
  Future<void> startOrganizedTournament() async {
    final tournament = organizingTournament;
    if (tournament == null || busy) return;
    setState(() => busy = true);
    try {
      await _api.startTournament(tournament.id);
      if (!mounted) return;
      setState(() {
        busy = false;
        organizingTournament = null;
        organizingParticipants = null;
      });
      openTournamentBracket(tournament.id);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        // The server counts seats and phrases `not_ready` as "N/M o'yinchi",
        // which reads wrong for a 2v2 bracket where a seat is a whole team.
        banner = _Notice.error(
            tournament.isTeam && e.code == 'not_ready' ? "Barcha jamoalar hali qabul qilmadi" : e.message);
      });
    }
  }

  /// The manage screen's "Ha, bekor qilish" — calls the tournament off for
  /// good and drops the organizer back to the lobby, the same place leaving
  /// it unstarted already does.
  Future<void> cancelOrganizedTournament() async {
    final tournament = organizingTournament;
    if (tournament == null || busy) return;
    setState(() => busy = true);
    try {
      await _api.cancelTournament(tournament.id);
      if (!mounted) return;
      setState(() {
        busy = false;
        organizingTournament = null;
        organizingParticipants = null;
      });
      go(WBScreen.lobby);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        banner = _Notice.error(e.message);
      });
    }
  }

  void leaveOrganizingTournament() {
    setState(() {
      organizingTournament = null;
      organizingParticipants = null;
    });
    go(WBScreen.lobby);
  }

  // ------------------------------------------------------- tournaments: browse

  /// The lobby's "Barchasini ko'rish".
  void openTournamentsBrowse() {
    setState(() {
      tournamentBrowseList = const [];
      _tournamentBrowsePage = 0;
      _tournamentBrowseHasMore = true;
    });
    go(WBScreen.tournamentsBrowse);
    unawaited(_loadTournamentsBrowse(0));
  }

  /// Loads page 0 fresh, replacing whatever the list already held; loads any
  /// later page onto the end of it instead — the browse screen's own "Yana
  /// ko'rsatish".
  Future<void> _loadTournamentsBrowse(int page) async {
    final loadingMore = page > 0;
    setState(() {
      if (loadingMore) {
        _tournamentBrowseLoadingMore = true;
      } else {
        _tournamentBrowseLoading = true;
      }
    });
    try {
      final rows = await _api.listTournaments(page: page, size: _tournamentBrowsePageSize);
      if (!mounted) return;
      setState(() {
        _tournamentBrowseLoading = false;
        _tournamentBrowseLoadingMore = false;
        _tournamentBrowsePage = page;
        _tournamentBrowseHasMore = rows.length == _tournamentBrowsePageSize;
        tournamentBrowseList = page == 0 ? rows : [...tournamentBrowseList, ...rows];
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _tournamentBrowseLoading = false;
        _tournamentBrowseLoadingMore = false;
      });
      _onApiError(e);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _tournamentBrowseLoading = false;
        _tournamentBrowseLoadingMore = false;
      });
      _onLoadFailure();
    }
  }

  void loadMoreTournamentsBrowse() {
    if (_tournamentBrowseLoading || _tournamentBrowseLoadingMore || !_tournamentBrowseHasMore) return;
    unawaited(_loadTournamentsBrowse(_tournamentBrowsePage + 1));
  }

  /// The browse screen's "Qo'shilish": self-joins a public or global
  /// tournament that's still open. `tournament_not_joinable` and
  /// `rating_too_low` arrive with their own Uzbek message from the server,
  /// same as every other failure this class only ever shows as a banner.
  Future<void> joinTournament(int tournamentId) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final joined = await _api.joinTournament(tournamentId);
      if (!mounted) return;
      setState(() {
        busy = false;
        tournamentBrowseList = [for (final t in tournamentBrowseList) t.id == joined.id ? joined : t];
      });
      openTournamentBracket(joined.id);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        banner = _Notice.error(e.message);
      });
    }
  }

  // ----------------------------------------------------------------- social

  int _resetSearchState([String nextSearch = '']) {
    _searchDebounce?.cancel();
    search = nextSearch;
    searchResults = const [];
    searchLoading = false;
    searchError = null;
    return ++_searchRequest;
  }

  void clearSearch() {
    if (search.isEmpty && searchResults.isEmpty && !searchLoading && searchError == null) {
      _searchDebounce?.cancel();
      return;
    }
    setState(_resetSearchState);
  }

  void setSearch(String value) {
    final query = FriendSearchHelper.normalizeQuery(value);
    late final int request;
    setState(() {
      request = _resetSearchState(value);
      searchLoading = query.isNotEmpty;
    });
    if (query.isEmpty) {
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 350), () async {
      try {
        final results = await _api.searchUsers(query);
        if (!mounted || request != _searchRequest) return;
        setState(() {
          searchResults = results;
          searchLoading = false;
        });
      } on ApiException catch (e) {
        if (!mounted || request != _searchRequest) return;
        setState(() {
          searchResults = const [];
          searchLoading = false;
          searchError = e.message;
        });
        if (_isSessionOver(e)) _onApiError(e);
      } catch (_) {
        if (!mounted || request != _searchRequest) return;
        setState(() {
          searchResults = const [];
          searchLoading = false;
          searchError = 'Qidiruv vaqtincha ishlamadi';
        });
      }
    });
  }

  Future<void> sendFriendRequest(UserDto user) async {
    setState(() => _sentRequests.add(user.id));
    try {
      await _api.sendFriendRequest(user.id);
      await _refreshSocial();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _sentRequests.remove(user.id);
        banner = _Notice.error(e.message);
      });
    }
  }

  bool requestSentTo(int userId) => _sentRequests.contains(userId);

  Future<void> acceptRequest(FriendRequestDto request) async {
    setState(() => friendRequests = friendRequests.where((r) => r.id != request.id).toList());
    try {
      await _api.acceptFriendRequest(request.id);
    } on ApiException catch (e) {
      _onApiError(e);
    }
    await _refreshSocial();
  }

  Future<void> declineRequest(FriendRequestDto request) async {
    setState(() => friendRequests = friendRequests.where((r) => r.id != request.id).toList());
    try {
      await _api.declineFriendRequest(request.id);
    } on ApiException catch (e) {
      _onApiError(e);
    }
  }

  Future<void> openFriendHeadToHead(FriendDto friend) {
    final challengeable = friend.online && !friend.inBattle;
    return FriendHeadToHeadSheet.show(
      context,
      friend: friend,
      loadStats: () async {
        try {
          return await _api.friendHeadToHead(friend.user.id);
        } on ApiException catch (e) {
          if (_isSessionOver(e) && mounted) _onApiError(e);
          rethrow;
        }
      },
      onChallenge: challengeable ? () => challenge(friend) : null,
      onPlayerActions: () => unawaited(openPlayerActions([friend.user], ReportContext.profile)),
    );
  }

  // ----------------------------------------------------------------- safety

  /// The report-and-block sheet, for other players wherever the app shows
  /// them. [origin] is where it was opened from, which the report carries.
  /// [chatLine] is set when it was opened from one of their chat messages and
  /// starts the report's text off, since the server keeps no duel chat; and
  /// [matchRef] names the duel it happened in.
  Future<void> openPlayerActions(
    List<UserDto> players,
    ReportContext origin, {
    String? chatLine,
    String? matchRef,
  }) async {
    final picked = await pickPlayerAction(context, players);
    if (!mounted) return;
    if (picked == null) return;
    final (player, action) = picked;
    switch (action) {
      case PlayerAction.report:
        final draft = await askReport(context, player, details: chatLine == null ? '' : '«$chatLine»');
        if (!mounted) return;
        if (draft == null) return;
        await _report(player, draft, origin, matchRef);
      case PlayerAction.block:
        final confirmed = await confirmBlock(context, player);
        if (!mounted) return;
        if (!confirmed) return;
        await _block(player);
    }
  }

  Future<void> _report(UserDto player, ReportDraft draft, ReportContext origin, String? matchRef) async {
    try {
      await _api.reportUser(player.id, draft.reason, details: draft.details, context: origin, matchRef: matchRef);
      if (!mounted) return;
      setState(() => banner = const _Notice.success("Shikoyat yuborildi — rahmat, ko'rib chiqamiz"));
    } on ApiException catch (e) {
      _onSafetyError(e);
    }
  }

  /// Blocks the player and takes them off every list on screen at once,
  /// rather than waiting for the next refresh to agree with the server: the
  /// friendship, a request of theirs and a search hit all end with the block.
  Future<void> _block(UserDto player) async {
    try {
      await _api.blockUser(player.id);
      if (!mounted) return;
      setState(() {
        friends = friends.where((f) => f.user.id != player.id).toList();
        friendRequests = friendRequests.where((r) => r.user.id != player.id).toList();
        searchResults = searchResults.where((u) => u.id != player.id).toList();
        blockedUsers = null;
        banner = _Notice.success('${player.label} bloklandi');
      });
    } on ApiException catch (e) {
      _onSafetyError(e);
    }
  }

  /// The blocked list's "Blokdan chiqarish". The row goes at once; a refusal
  /// reloads the list, which puts it back.
  Future<void> unblockUser(UserDto user) async {
    setState(() => blockedUsers = blockedUsers?.where((b) => b.user.id != user.id).toList());
    try {
      await _api.unblockUser(user.id);
    } on ApiException catch (e) {
      _onApiError(e);
      unawaited(_loadBlockedUsers());
    }
  }

  /// Not [_onApiError] for a block or a report: `user_not_found` there is the
  /// other player's account having gone, which says nothing about this
  /// session. Only a 401 does.
  void _onSafetyError(ApiException e) {
    if (e.isUnauthorized) {
      _onApiError(e);
    } else if (mounted) {
      setState(() => banner = _Notice.error(e.message));
    }
  }

  /// "Maxfiylik siyosati" and "Foydalanish shartlari", in the profile and where
  /// an account is opened: the server's own pages, opened in the phone's browser
  /// rather than inside the app. The external browser is also what keeps this
  /// free of manifest entries — url_launcher needs a `<queries>` block only to
  /// *ask* whether a link can be opened, never to open one.
  Future<void> openLegalPage(Uri Function() page) async {
    // They are linked from the sign-in screen, where nothing may have been asked
    // of the server yet.
    if (_address.enabled) await _address.ready();
    bool opened;
    try {
      opened = await launchUrl(page(), mode: LaunchMode.externalApplication);
    } on PlatformException {
      opened = false;
    }
    if (!opened && mounted) setState(() => banner = const _Notice.error("Sahifani ochib bo'lmadi"));
  }

  void openTerms() => unawaited(openLegalPage(() => ApiConfig.termsUrl));
  void openPrivacyPolicy() => unawaited(openLegalPage(() => ApiConfig.privacyPolicyUrl));

  // --------------------------------------------------------------- realtime

  /// Every frame the server sends, with the one thing that used to be missing
  /// between it and the UI: a boundary.
  ///
  /// Every REST call in this class is wrapped in a `try`; the socket was the
  /// one input that was not, and it is the one that arrives without a button
  /// press behind it, on the duel path, with no caller left to fail back to. A
  /// frame the app could not read threw out of the handler and off the end of
  /// the world — whatever it was in the middle of doing stayed half done, and
  /// the player was left on a screen that had quietly stopped agreeing with the
  /// server about what they were doing.
  ///
  /// Dropping the frame is safe in a way that letting it escape is not: a duel
  /// states its whole board on every move, so the next frame carries everything
  /// this one did, and a socket that is genuinely broken reconnects and is
  /// handed the state over again.
  void _onSocketEvent(SocketEvent event) {
    if (!mounted) return;
    try {
      _applySocketEvent(event);
    } catch (_) {
      _onBadFrame();
    }
  }

  /// What a frame the app could not make sense of is worth: a line on the
  /// screen. The alternative — the old behaviour — is a player watching a
  /// screen that has stopped matching the server with nothing telling them so.
  void _onBadFrame() {
    if (!mounted) return;
    setState(() => banner = const _Notice.error("Serverdan noto'g'ri xabar keldi"));
  }

  void _applySocketEvent(SocketEvent event) {
    switch (event.type) {
      case 'hello':
        final user = event.payload['user'];
        final state = LiveState.fromHello(event.payload);
        setState(() {
          if (user is Map<String, dynamic>) {
            me = UserDto.fromJson(user);
            _meTold++;
          }
          onlineCount = (event.payload['onlineCount'] as num?)?.toInt() ?? onlineCount;
          if (state != null) _takeState(state);
        });
        _recheckTournaments();
        // A socket that dropped while the app was in the background took the
        // player's place in the queue with it, and the rejoin on resume was
        // written to a socket that was already gone. This is the one frame
        // that proves the new socket is live, so the queue is claimed here —
        // unless the server has just said that it is still theirs.
        if (state == null) _rejoinQueue();
      case 'queue.joined':
        if (_joining == 'queue.join') _joining = null;
        // The server reports when the wait actually started, which is not now
        // for anyone rejoining — using the local clock instead would reset the
        // displayed timer on every reconnect.
        setState(() => queuedAt = DateTime.tryParse(event.payload['since'] as String? ?? '')?.toLocal()
            ?? queuedAt
            ?? DateTime.now());
      case 'queue.left':
        setState(() => queuedAt = null);
      case 'match.found':
        final found = DuelView.fromMatchFound(event.payload);
        if (found == null) {
          // Half a frame is not a board that can be drawn — see
          // [DuelView.fromMatchFound] — so it is dropped rather than guessed
          // at. What happens next depends on which side of the duel this is,
          // and neither outcome is good; the point is only that neither is
          // worse than the crash this replaces.
          //
          // The server sends `match.found` to both players and then waits: a
          // duel broadcasts no state of its own until somebody submits a word,
          // and it opens with the first player on turn unconditionally. So the
          // player who moves second is rescued by the first one's move — that
          // `duel.update` arrives with no board in memory and raises one
          // through [_resumeDuel], the same path a relaunch takes. The player
          // who moves *first* has nothing to wait for: they cannot act, so no
          // update is ever generated, and their turn timer runs out. What ends
          // it for them is `duel.finished`, which lands because
          // [duelFrameApplies] lets a result through when there is no board to
          // protect — a forfeit they did not choose, on the win/lose screen
          // rather than on a screen frozen forever.
          //
          // Closing that second case needs the server to re-send or to state
          // the duel once at the start, which is not this class's to do.
          _onBadFrame();
          return;
        }
        _startingTournamentMatch = null;
        // A challenge taken up in the middle of a 2v2 search. The server drops
        // the team from its queue by itself, but only this tells the partner.
        if (teamQueuedAt != null) _sendExit('team.queue.leave');
        _keepNews();
        setState(() {
          duel = found;
          duelError = '';
          finished = null;
          queuedAt = null;
          teamQueuedAt = null;
          outgoingInvite = null;
          incomingInvite = null;
          _chatRefusal = null;
          _said.clear();
          duelChat = const [];
          duelReaction = null;
          duelPowerUps = const DuelPowerUps();
          // Whatever was said before it would only lie across the board.
          banner = null;
          screen = WBScreen.duel;
        });
        _scrollChainToBottom();
      case 'duel.update':
        final current = duel;
        // No board in memory is not "nothing to do" — it is the relaunch: the
        // app was killed mid-duel and this frame is the server handing the
        // battle back. It used to be dropped here, and the player watched the
        // lobby while their turn timer ran out. See [_resumeDuel].
        if (current == null) {
          _resumeDuel(event.payload);
          return;
        }
        if (!duelFrameApplies(current.duelId, event.payload['duelId'] as String?)) return;
        final updated = current.applyUpdate(event.payload);
        if (updated.chain.length > current.chain.length) {
          SoundEffects.instance.playWordSuccess();
        }
        setState(() {
          duel = updated;
          duelError = '';
          // The suggested words were for the board as it stood when they were
          // asked for. It has moved, so they go — even when the letter has not,
          // since a word that was on offer may be the one just played.
          duelPowerUps = duelPowerUps.withoutHints();
        });
        _scrollChainToBottom();
      case 'duel.power_up':
        // The server has spent a charge: the button greys out, and the hint —
        // the only one of the four with anything to say — hands over its words.
        final powerUp = DuelPowerUp.byId(event.payload['type'] as String?);
        if (duel == null || powerUp == null) return;
        setState(() => duelPowerUps = duelPowerUps.used(
              powerUp,
              ((event.payload['words'] as List?) ?? const []).map((word) => word as String).toList(),
            ));
      case 'duel.rejected':
        SoundEffects.instance.playWordError();
        setState(() => duelError = event.payload['message'] as String? ?? "So'z qabul qilinmadi");
      case 'duel.chat':
        final text = event.payload['text'] as String?;
        if (duel == null || text == null || text.isEmpty) return;
        setState(() => duelChat = [...duelChat, DuelChatMessage(text: text, mine: false)]);
      case 'duel.reaction':
        final emoji = event.payload['emoji'] as String?;
        if (duel == null || emoji == null || emoji.isEmpty) return;
        setState(() => duelReaction = DuelReaction(emoji: emoji, id: _reactionSeq++));
      case 'duel.finished':
        final result = FinishedDuel.fromJson(
          event.payload,
          fallbackWords: duel?.chain ?? const [],
        );
        _takeOwnResult(result.ratingAfter, result.streakDays);
        if (!duelFrameApplies(duel?.duelId, result.duelId)) return;
        _resultWait?.cancel();
        _forfeitedDuelId = null;
        setState(() {
          finished = result;
          duel = null;
          duelChat = const [];
          duelReaction = null;
          duelPowerUps = const DuelPowerUps();
          screen = result.won ? WBScreen.win : WBScreen.lose;
        });
        if (result.won) {
          SoundEffects.instance.playVictory();
        } else {
          SoundEffects.instance.playDefeat();
        }
        unawaited(_refreshSocial());
        unawaited(_checkReadyMatch());
      case 'invite.sent':
        final sentId = event.payload['inviteId'] as String;
        switch (inviteSentActionFor(
          screen: _searchUnderInvite ?? screen,
          inviteId: sentId,
          settledInviteId: _settledInviteId,
        )) {
          case InviteSentAction.drop:
            // The race is over; the id has done its job.
            _settledInviteId = null;
          case InviteSentAction.withdraw:
            // Quietly. The player is in a duel, a search or a result they chose
            // over this challenge, and a banner across a live board costs more
            // than the news is worth — but the friend must not be left holding
            // an invite that would drop this player into a second duel.
            _socket.send('invite.decline', {'inviteId': sentId});
          case InviteSentAction.open:
            setState(() {
              final invite = PendingInvite(
                inviteId: sentId,
                user: UserDto.fromJson(event.payload['to'] as Map<String, dynamic>),
                secondsLeft: (event.payload['expiresInSeconds'] as num?)?.toInt() ?? 12,
              );
              outgoingInvite = invite;
              _inviteStartedAt = DateTime.now();
              _inviteSecondsLeft = invite.secondsLeft;
              screen = WBScreen.invite;
            });
        }
      case 'invite.incoming':
        setState(() {
          incomingInvite = PendingInvite(
            inviteId: event.payload['inviteId'] as String,
            user: UserDto.fromJson(event.payload['from'] as Map<String, dynamic>),
            secondsLeft: (event.payload['expiresInSeconds'] as num?)?.toInt() ?? 12,
          );
          _inviteStartedAt = DateTime.now();
          _inviteSecondsLeft = incomingInvite!.secondsLeft;
          // Never interrupt a live duel — 1v1 or team — with a challenge sheet.
          if (screen != WBScreen.duel && screen != WBScreen.teamDuel) screen = WBScreen.incoming;
        });
      case 'invite.declined':
        _settleInvite(event.payload['inviteId'] as String?, refused: true);
      case 'invite.expired':
        _settleInvite(event.payload['inviteId'] as String?, refused: false);
      case 'team.formed':
        // Joining a team ends a 1v1 search, and the server only takes a player
        // out of that queue for a duel. Left in it, they would be pulled out of
        // the lobby, away from their new partner, by the next opponent found.
        if (screen == WBScreen.teamIncoming && _searchUnderInvite != null) _socket.send('queue.leave');
        setState(() {
          teamPartner = UserDto.fromJson(event.payload['partner'] as Map<String, dynamic>);
          // Either slot might have held the invite this just answered,
          // depending on which side of it this player was on.
          outgoingTeamInvite = null;
          incomingTeamInvite = null;
          if (screen == WBScreen.teamInvite || screen == WBScreen.teamIncoming) screen = WBScreen.lobby;
        });
      case 'team.disbanded':
        final reason = event.payload['reason'] as String?;
        // Both of them are told, in the same words, that a connection was lost.
        // It was this player's if theirs has only just been made: a phone can be
        // back before the server has dealt with the one it lost. It may still
        // have been the partner's, so nobody is named.
        final eitherLost = reason == 'disconnected' && _justConnected != null;
        // The `hello` of this connection has said it already.
        if (eitherLost && teamPartner == null) return;
        setState(() {
          final partner = teamPartner?.label ?? 'Sherigingiz';
          _dropTeam();
          banner = _Notice.info(eitherLost
              ? _teamLost
              : reason == 'disconnected'
                  ? "$partner aloqadan uzildi — jamoa tarqadi"
                  : "$partner jamoani bekor qildi");
        });
      case 'team_invite.sent':
        final sentId = event.payload['inviteId'] as String;
        switch (inviteSentActionFor(
          screen: _searchUnderInvite ?? screen,
          inviteId: sentId,
          settledInviteId: _settledTeamInviteId,
        )) {
          case InviteSentAction.drop:
            _settledTeamInviteId = null;
          case InviteSentAction.withdraw:
            _socket.send('team_invite.decline', {'inviteId': sentId});
          case InviteSentAction.open:
            setState(() {
              final invite = PendingTeamInvite(
                inviteId: sentId,
                user: UserDto.fromJson(event.payload['to'] as Map<String, dynamic>),
                secondsLeft: (event.payload['expiresInSeconds'] as num?)?.toInt() ?? 12,
              );
              outgoingTeamInvite = invite;
              _teamInviteStartedAt = DateTime.now();
              _teamInviteSecondsLeft = invite.secondsLeft;
              screen = WBScreen.teamInvite;
            });
        }
      case 'team_invite.incoming':
        setState(() {
          incomingTeamInvite = PendingTeamInvite(
            inviteId: event.payload['inviteId'] as String,
            user: UserDto.fromJson(event.payload['from'] as Map<String, dynamic>),
            secondsLeft: (event.payload['expiresInSeconds'] as num?)?.toInt() ?? 12,
          );
          _teamInviteStartedAt = DateTime.now();
          _teamInviteSecondsLeft = incomingTeamInvite!.secondsLeft;
          if (screen != WBScreen.duel && screen != WBScreen.teamDuel) screen = WBScreen.teamIncoming;
        });
      case 'team_invite.declined':
        _settleTeamInvite(event.payload['inviteId'] as String?, refused: true);
      case 'team_invite.expired':
        _settleTeamInvite(event.payload['inviteId'] as String?, refused: false);
      case 'team.queue.joined':
        final searching = (_searchUnderInvite ?? screen) == WBScreen.teamQueue;
        // A player in a duel is not being searched for: the server is about to
        // drop the team from its queue. Nor is one who has left the search, or
        // the team, while this was on its way.
        if (!searching && (_inDuel || teamPartner == null || _leavingTeamQueue != null)) return;
        if (_joining == 'team.queue.join') _joining = null;
        _teamLeaveUnanswered = false;
        setState(() {
          teamQueuedAt = DateTime.tryParse(event.payload['since'] as String? ?? '')?.toLocal()
              ?? teamQueuedAt
              ?? DateTime.now();
          if (!searching) _followPartner();
        });
      case 'team.queue.left':
        final byPartner = _leavingTeamQueue == null && teamQueuedAt != null;
        _leavingTeamQueue?.cancel();
        _leavingTeamQueue = null;
        _teamLeaveUnanswered = false;
        setState(() {
          teamQueuedAt = null;
          // The player's own leave has them where they want to be, and the
          // search is there to come back to from the background.
          if (!byPartner) return;
          // The search belongs to both, and the partner has called it off:
          // going back to it from an invite would put them in the queue again
          // without being asked.
          if (_searchUnderInvite == WBScreen.teamQueue) _searchUnderInvite = null;
          if (screen == WBScreen.teamQueue) screen = WBScreen.lobby;
          // An invite has seconds to be answered in, and a notice would lie over
          // the answers.
          if (_isInvite(screen)) return;
          banner = _Notice.info("${teamPartner?.label ?? 'Sherigingiz'} qidiruvni to'xtatdi");
        });
      case 'team_duel.match_found':
        final found = TeamDuelView.fromMatchFound(event.payload);
        if (found == null) {
          // See the long note on `match.found` above — the same half-a-frame
          // problem, on the team channel.
          _onBadFrame();
          return;
        }
        _startingTournamentMatch = null;
        _keepNews();
        setState(() {
          teamDuel = found;
          teamDuelError = '';
          teamFinished = null;
          teamQueuedAt = null;
          outgoingTeamInvite = null;
          incomingTeamInvite = null;
          _chatRefusal = null;
          _said.clear();
          teamChat = const [];
          teamReaction = null;
          banner = null;
          screen = WBScreen.teamDuel;
        });
        _scrollTeamChainToBottom();
      case 'team_duel.update':
        final current = teamDuel;
        if (current == null) {
          // The relaunch case — see [_resumeDuel] — on the team channel.
          _resumeTeamDuel(event.payload);
          return;
        }
        if (!duelFrameApplies(current.duelId, event.payload['duelId'] as String?)) return;
        final updated = current.applyUpdate(event.payload);
        if (updated.chain.length > current.chain.length) {
          SoundEffects.instance.playWordSuccess();
        }
        setState(() {
          teamDuel = updated;
          teamDuelError = '';
        });
        _scrollTeamChainToBottom();
      case 'team_duel.rejected':
        SoundEffects.instance.playWordError();
        setState(() => teamDuelError = event.payload['message'] as String? ?? "So'z qabul qilinmadi");
      case 'team_duel.chat':
        final board = teamDuel;
        final text = event.payload['text'] as String?;
        if (board == null || text == null || text.isEmpty) return;
        setState(() => teamChat = [
              ...teamChat,
              TeamChatMessage(
                text: text,
                sender: board.labelOf((event.payload['playerId'] as num?)?.toInt() ?? 0),
                senderId: (event.payload['playerId'] as num?)?.toInt(),
              ),
            ]);
      case 'team_duel.reaction':
        final board = teamDuel;
        final emoji = event.payload['emoji'] as String?;
        if (board == null || emoji == null || emoji.isEmpty) return;
        setState(() => teamReaction = TeamReaction(
              emoji: emoji,
              sender: board.labelOf((event.payload['playerId'] as num?)?.toInt() ?? 0),
              id: _reactionSeq++,
            ));
      case 'team_duel.finished':
        final result = TeamFinishedDuel.fromJson(event.payload);
        _takeOwnResult(result.ratingAfter, result.streakDays);
        if (!duelFrameApplies(teamDuel?.duelId, result.duelId)) return;
        _resultWait?.cancel();
        _forfeitedTeamDuelId = null;
        setState(() {
          teamFinished = result;
          teamDuel = null;
          teamChat = const [];
          teamReaction = null;
          screen = result.won ? WBScreen.teamWin : WBScreen.teamLose;
        });
        if (result.won) {
          SoundEffects.instance.playVictory();
        } else {
          SoundEffects.instance.playDefeat();
        }
        unawaited(_refreshSocial());
        unawaited(_checkReadyMatch());
      case 'team_duel.aborted':
        setState(() {
          teamDuel = null;
          teamFinished = null;
          teamChat = const [];
          teamReaction = null;
          banner = _Notice.info(event.payload['message'] as String? ?? 'Jamoa jangi bekor qilindi');
          if (screen == WBScreen.teamDuel) screen = WBScreen.lobby;
        });
      case 'tournament.invite':
        final invite = TournamentInvite.fromJson(event.payload);
        setState(() => tournamentInvite = invite);
        // Asked for by the screen that said they were not invited to it.
        if (_tournamentHidden && invite.tournamentId == _viewingTournamentId) {
          unawaited(_loadTournamentDetail(invite.tournamentId));
        }
      case 'tournament.match_ready':
        setState(() => tournamentMatchReady = TournamentMatchPrompt.fromJson(event.payload));
      case 'tournament.bracket_update':
        final id = (event.payload['tournamentId'] as num?)?.toInt();
        if (id != null && id == _viewingTournamentId) unawaited(_loadTournamentDetail(id));
        if (id != null && id == organizingTournament?.id) unawaited(_loadOrganizingParticipants());
        if (id != null && id == tournamentMatchReady?.tournamentId) unawaited(_checkReadyMatch());
      case 'tournament.match_walkover':
        final match = event.payload['match'];
        final id = match is Map ? (match['tournamentMatchId'] as num?)?.toInt() : null;
        if (id == null) return;
        final advanced = event.payload['advanced'] == true;
        final message = event.payload['message'] as String? ?? 'Turnir jangi o\'yinsiz hal bo\'ldi';
        setState(() {
          if (tournamentMatchReady?.tournamentMatchId == id) tournamentMatchReady = null;
          if (_startingTournamentMatch?.tournamentMatchId == id) _startingTournamentMatch = null;
          if (_walkoversTold.add(id)) _tell(advanced ? _Notice.success(message) : _Notice.info(message));
        });
        final tournamentId = ((match as Map)['tournamentId'] as num?)?.toInt();
        if (tournamentId != null && tournamentId == _viewingTournamentId) {
          unawaited(_loadTournamentDetail(tournamentId));
        }
      case 'tournament.removed':
        final id = (event.payload['tournamentId'] as num?)?.toInt();
        setState(() {
          if (tournamentInvite?.tournamentId == id) _dropTournamentInvite();
          if (tournamentMatchReady?.tournamentId == id) tournamentMatchReady = null;
          if (_startingTournamentMatch?.tournamentId == id) _startingTournamentMatch = null;
          _tell(_Notice.info(event.payload['message'] as String? ?? 'Siz turnir qatnashchilari orasida emassiz'));
        });
        if (id != null && id == _viewingTournamentId) unawaited(_loadTournamentDetail(id));
      case 'tournament.cancelled':
        final id = (event.payload['tournamentId'] as num?)?.toInt();
        final name = event.payload['name'] as String? ?? 'Turnir';
        setState(() {
          banner = _Notice.info("'$name' turniri bekor qilindi");
          if (organizingTournament?.id == id) _dropOrganized();
          if (tournamentInvite?.tournamentId == id) _dropTournamentInvite();
          if (tournamentMatchReady?.tournamentId == id) tournamentMatchReady = null;
          if (_startingTournamentMatch?.tournamentId == id) _startingTournamentMatch = null;
          if (activeTournament?.id == id) activeTournament = null;
          if (id != null && id == _viewingTournamentId) _tournamentCancelled = true;
        });
      case 'duel.aborted':
        // The server is going away mid-duel. Nobody won; say so plainly rather
        // than leaving the duel screen frozen on a turn that will never end.
        setState(() {
          duel = null;
          finished = null;
          duelChat = const [];
          duelReaction = null;
          duelPowerUps = const DuelPowerUps();
          banner = _Notice.info(event.payload['message'] as String? ?? 'Jang bekor qilindi');
          if (screen == WBScreen.duel) screen = WBScreen.lobby;
        });
      case 'duel.spectate_state':
        // Sent once right after a successful `duel.spectate`, then again on
        // every move by either player — the full board each time, the same
        // way `duel.update` restates a played duel rather than diffing it.
        if (!_stillWatching()) break;
        setState(() {
          screenBeforeSpectate ??= _isWatch(screen) ? WBScreen.friends : screen;
          spectating = SpectateState.fromJson(event.payload);
          screen = WBScreen.spectateDuel;
        });
        _scrollSpectateChainToBottom();
      case 'duel.spectate_ended':
        // Of a duel the player has left before it ended.
        if (spectating == null) break;
        final reason = event.payload['reason'] as String?;
        setState(() {
          _watching = false;
          spectating = null;
          final fallback = screenBeforeSpectate ?? WBScreen.friends;
          screenBeforeSpectate = null;
          if (screen == WBScreen.spectateDuel) screen = fallback;
          if (reason == 'aborted') banner = const _Notice.info('Kuzatilayotgan jang bekor qilindi');
        });
      case 'team_duel.spectate_state':
        // `duel.spectate_state` for a friend who turned out to be in a 2v2
        // duel: the same frame on every move, with four participants on it
        // instead of two.
        if (!_stillWatching()) break;
        setState(() {
          screenBeforeSpectate ??= _isWatch(screen) ? WBScreen.friends : screen;
          teamSpectating = TeamSpectateState.fromJson(event.payload);
          screen = WBScreen.teamSpectateDuel;
        });
        _scrollTeamSpectateChainToBottom();
      case 'team_duel.spectate_ended':
        if (teamSpectating == null) break;
        final reason = event.payload['reason'] as String?;
        setState(() {
          _watching = false;
          teamSpectating = null;
          final fallback = screenBeforeSpectate ?? WBScreen.friends;
          screenBeforeSpectate = null;
          if (screen == WBScreen.teamSpectateDuel) screen = fallback;
          if (reason == 'aborted') banner = const _Notice.info('Kuzatilayotgan jang bekor qilindi');
        });
      case 'error':
        if (_refuseSearch(event.payload) || _refuseChat(event.payload)) return;
        final refused = _startingTournamentMatch;
        _startingTournamentMatch = null;
        setState(() {
          banner = _Notice.error(event.payload['message'] as String? ?? 'Xatolik');
          if (!_matchGone.contains(event.payload['code'])) tournamentMatchReady ??= refused;
        });
    }
  }

  static const _teamLost = 'Aloqa uzilgani uchun jamoa tarqadi';

  /// Drops the team, and the search and the invite that went with it.
  void _dropTeam() {
    teamPartner = null;
    teamQueuedAt = null;
    if (_searchUnderInvite == WBScreen.teamQueue) _searchUnderInvite = null;
    if (screen == WBScreen.teamQueue) screen = WBScreen.lobby;
  }

  /// Leaves the search screen when the server will not search, and says why.
  ///
  /// An error names only what is wrong and never what was asked, so the one
  /// that comes before the server has taken the last search is taken to be the
  /// answer to that.
  bool _refuseSearch(Map<String, dynamic> payload) {
    final asked = _joining;
    if (asked == null) return false;
    _joining = null;
    final team = asked == 'team.queue.join';
    if (screen != (team ? WBScreen.teamQueue : WBScreen.match)) return false;
    final code = payload['code'];
    setState(() {
      if (code == 'no_team') {
        _dropTeam();
      } else {
        // Any other code may be about something else altogether, and then the
        // search has to be called off.
        if (code != 'already_in_duel') _sendExit(team ? 'team.queue.leave' : 'queue.leave');
        team ? teamQueuedAt = null : queuedAt = null;
        screen = WBScreen.lobby;
      }
      banner = _Notice.error(payload['message'] as String? ?? 'Xatolik');
    });
    return true;
  }

  /// Puts what the app shows right by what the server has. Duels, teams and
  /// searches live in the server's memory: they can end while nobody is there
  /// to be told, and go on without this phone knowing of them.
  ///
  /// What there is comes in frames of its own right after `hello`, so only what
  /// there is not has to be dealt with here — and what this player has left
  /// without the server hearing of it, which is said again.
  void _takeState(LiveState state) {
    _justConnected?.cancel();
    _justConnected = Timer(const Duration(seconds: 5), () => _justConnected = null);
    _resultWait?.cancel();
    _resultWait = null;
    final first = _firstHello;
    _firstHello = false;

    _takeDuels(state);
    _takeTeam(state);
    _takeSearch(state, first: first);
  }

  void _takeDuels(LiveState state) {
    final board = duel?.duelId;
    final teamBoard = teamDuel?.duelId;
    final stale = board != null && board != state.duelId;
    final teamStale = teamBoard != null && teamBoard != state.teamDuelId;

    if ((stale || teamStale) && !state.inDuel && state.missedResult) {
      // The result is about to come and will close the board itself. If it does
      // not, the board has to go all the same.
      _resultWait = Timer(_resultWaitLimit, () {
        _resultWait = null;
        if (!mounted) return;
        setState(() => _endBoards(
              solo: stale && duel?.duelId == board,
              team: teamStale && teamDuel?.duelId == teamBoard,
            ));
      });
    } else {
      _endBoards(solo: stale, team: teamStale, gone: !state.inDuel);
    }

    // Given up, and the server has it going on: the word never reached it. Said
    // again, now that it is certain which duel it will be taken for.
    if (state.duelId != null && state.duelId == _forfeitedDuelId) _socket.send('duel.forfeit');
    if (state.teamDuelId != null && state.teamDuelId == _forfeitedTeamDuelId) {
      _socket.send('team_duel.forfeit');
    }
  }

  /// Closes boards of duels the server no longer has. When there is nothing in
  /// their place either — [gone] — the player is told, and what the duel may
  /// have changed is read again.
  void _endBoards({required bool solo, required bool team, bool gone = true}) {
    if (!solo && !team) return;
    final watched = (solo && screen == WBScreen.duel) || (team && screen == WBScreen.teamDuel);
    if (solo) {
      duel = null;
      duelError = '';
      duelChat = const [];
      duelReaction = null;
      duelPowerUps = const DuelPowerUps();
      _forfeitedDuelId = null;
    }
    if (team) {
      teamDuel = null;
      teamDuelError = '';
      teamChat = const [];
      teamReaction = null;
      _forfeitedTeamDuelId = null;
    }
    if (watched) screen = WBScreen.lobby;
    if (!gone) return;
    if (watched) _tell(const _Notice.info("Aloqa yo'qligida jang tugadi"));
    unawaited(_refreshRecord());
    unawaited(_refreshSocial());
    unawaited(_checkReadyMatch());
  }

  void _takeTeam(LiveState state) {
    final partner = state.team?.partnerOf(me?.id);
    if (partner != null && _teamCancelUnsent) {
      _teamCancelUnsent = false;
      _socket.send('team.cancel');
      return;
    }
    _teamCancelUnsent = false;

    if (partner == null) {
      final had = teamPartner != null;
      if (had && outgoingTeamInvite != null) {
        outgoingTeamInvite = null;
        _teamInviteStartedAt = null;
        if (screen == WBScreen.teamInvite) screen = WBScreen.lobby;
      }
      _dropTeam();
      if (had) _tell(const _Notice.info(_teamLost));
      return;
    }

    teamPartner = partner;
    final since = state.team?.queuedSince;
    final searching = (_searchUnderInvite ?? screen) == WBScreen.teamQueue;
    if (since == null) {
      // Called off by the partner, or taken by a duel. On the search screen the
      // player still asks for it — see [_takeSearch].
      if (!searching) teamQueuedAt = null;
    } else if (searching) {
      teamQueuedAt = since;
    } else if (_teamLeaveUnanswered) {
      _sendExit('team.queue.leave');
    } else if (!state.inDuel && !_inDuel) {
      teamQueuedAt = since;
      _followPartner();
    }
  }

  /// [first] tells a search this phone has never heard of, which is shown, from
  /// one it has left without the server hearing of it, which is left again.
  void _takeSearch(LiveState state, {required bool first}) {
    final lifecycle = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    final away = queueActionFor(lifecycle, WBScreen.match) == QueueAction.leave;
    final searching = (_searchUnderInvite ?? screen) == WBScreen.match;
    final since = state.queuedSince;

    if (since != null) {
      final show = first && screen == WBScreen.lobby && teamQueuedAt == null;
      if (away || !(searching || show)) {
        _socket.send('queue.leave');
      } else {
        queuedAt = since;
        if (show) screen = WBScreen.match;
      }
    } else if (searching && !state.inDuel && !away) {
      _rejoinQueue();
    }
    if (screen == WBScreen.teamQueue && state.team?.queuedSince == null && !state.inDuel && !away) {
      _rejoinQueue();
    }
  }

  /// Reads again what a duel that ended unseen may have changed. Silent like
  /// [_refreshSocial]: the profile and the history load for themselves when
  /// they are opened.
  Future<void> _refreshRecord() async {
    final told = _meTold;
    try {
      final data = await _api.profile();
      final matches = await _api.matchHistory();
      if (!mounted) return;
      setState(() {
        profile = data;
        if (told == _meTold) me = data.user;
        history = matches;
      });
    } on ApiException catch (e) {
      if (_isSessionOver(e)) _onApiError(e);
    } catch (_) {
      // Silent, as above.
    }
  }

  /// Brings [me] up to what a finished duel left the player with, for the lobby
  /// and the header of the next duel. This goes for the result of a duel already
  /// left behind as well: it may not touch the board, but the rating is theirs.
  ///
  /// A result the server could not write down comes as all zeros and changed
  /// nothing. The streak tells: any duel that was written down makes it one day
  /// at least.
  void _takeOwnResult(int rating, int streakDays) {
    final user = me;
    if (user == null || streakDays < 1) return;
    setState(() {
      me = user.afterDuel(rating: rating, streakDays: streakDays);
      _meTold++;
    });
  }

  /// Shows news the player must not miss: once it can be read, and one at a
  /// time. A duel is not interrupted for it, nor an invite covered by it, and a
  /// notice only waits for the next screen to be gone.
  void _tell(_Notice notice) {
    _news.add(notice);
    _showNews();
  }

  void _showNews() {
    if (_news.isEmpty || _inDuel || _isInvite(screen)) return;
    if (_shownNews != null && identical(banner, _shownNews)) return;
    banner = _shownNews = _news.removeAt(0);
  }

  /// Puts news on show away for later, before a duel begins under it.
  void _keepNews() {
    final shown = _shownNews;
    if (shown == null || !identical(banner, shown)) return;
    _news.insert(0, shown);
    banner = null;
    _shownNews = null;
  }

  /// Applies an `invite.declined` or `invite.expired` to whichever of the two
  /// invites it names, and remembers the ones it cannot place.
  ///
  /// [refused] separates a person pressing a button from a clock running out.
  /// Only the first is worth saying, and what it says depends on which side of
  /// the invite the player is on: their challenge was turned down, or the one
  /// they were deciding about has been taken back out from under them.
  ///
  /// A frame that names neither invite is the race. It cannot be about a
  /// challenge received — those and every reply to them travel on this player's
  /// own socket, in order, so an incoming invite is always known before it can
  /// be taken back. It can only be one we sent, whose `invite.sent` is still in
  /// flight on the other side of the server; a scripted opponent declining
  /// instantly is fast enough to produce exactly that. Keeping the id is what
  /// stops the confirmation, when it lands, from opening a wait on a challenge
  /// that is already over.
  void _settleInvite(String? inviteId, {required bool refused}) {
    final settlesOutgoing = inviteFrameApplies(outgoingInvite?.inviteId, inviteId);
    final settlesIncoming = inviteFrameApplies(incomingInvite?.inviteId, inviteId);

    setState(() {
      if (settlesOutgoing) {
        outgoingInvite = null;
        if (screen == WBScreen.invite) screen = WBScreen.friends;
      }
      if (settlesIncoming) {
        incomingInvite = null;
        if (screen == WBScreen.incoming) _leaveIncoming();
      }
      if (!settlesOutgoing && !settlesIncoming) _settledInviteId = inviteId;
      if (refused) {
        banner = _Notice.info(
            settlesIncoming && !settlesOutgoing ? 'Chaqiruv bekor qilindi' : 'Chaqiruv rad etildi');
      }
      // Nothing left to count. Leaving the start time behind would hand it to
      // the next invite's countdown, which would then open part-spent.
      if (outgoingInvite == null && incomingInvite == null) _inviteStartedAt = null;
    });
  }

  /// Mirrors [_settleInvite], for the team-invite channel.
  void _settleTeamInvite(String? inviteId, {required bool refused}) {
    final settlesOutgoing = inviteFrameApplies(outgoingTeamInvite?.inviteId, inviteId);
    final settlesIncoming = inviteFrameApplies(incomingTeamInvite?.inviteId, inviteId);

    setState(() {
      if (settlesOutgoing) {
        outgoingTeamInvite = null;
        if (screen == WBScreen.teamInvite) screen = WBScreen.friends;
      }
      if (settlesIncoming) {
        incomingTeamInvite = null;
        if (screen == WBScreen.teamIncoming) _leaveIncoming();
      }
      if (!settlesOutgoing && !settlesIncoming) _settledTeamInviteId = inviteId;
      if (refused) {
        banner = _Notice.info(
            settlesIncoming && !settlesOutgoing ? 'Jamoa taklifi bekor qilindi' : 'Jamoa taklifi rad etildi');
      }
      if (outgoingTeamInvite == null && incomingTeamInvite == null) _teamInviteStartedAt = null;
    });
  }

  /// Leaves an incoming invite that has ended without a duel or a team, for the
  /// lobby — or for the search it came up over, which has been going on
  /// underneath and whose clock reads on from there.
  ///
  /// The place in the queue is claimed again on the way: a reconnect or a trip
  /// to the background may have cost it while the invite was up. In the
  /// background that is left to the return, as for any other search.
  void _leaveIncoming() {
    screen = _searchUnderInvite ?? WBScreen.lobby;
    final state = WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed;
    if (queueActionFor(state, screen) != QueueAction.leave) _rejoinQueue();
  }

  /// Puts a player back on the board after the app process itself went away.
  ///
  /// Everything else survives a relaunch through the stored token: the session
  /// is restored, the profile refetched, the socket dialled again. A live duel
  /// did not, because the only thing that ever raised the duel screen was
  /// `match.found`, and a process that started after the duel did will never
  /// see one. The server already hands the state back the moment the new socket
  /// connects; this is where that frame becomes a battle again, setting what
  /// `match.found` sets from the fields the state frame now carries.
  ///
  /// It cannot bring a dead duel back: the server sends no state for a duel
  /// that has ended, and a player returning to one is handed its result
  /// instead, which lands them on the win or lose screen through
  /// `duel.finished`. That covers the relaunch that took longer than the
  /// disconnect grace, where the battle was forfeited while they were away.
  void _resumeDuel(Map<String, dynamic> payload) {
    final resumed = DuelView.fromDuelUpdate(payload);
    if (resumed == null) {
      // Said out loud, for the same reason `match.found` says it — and with
      // less to fall back on. This is already the recovery path: the player is
      // sitting on the lobby with a duel running somewhere they cannot see, and
      // returning in silence is exactly the thing this method exists to stop.
      // A banner is all that is honest here, but it beats nothing at all.
      _onBadFrame();
      return;
    }
    _startingTournamentMatch = null;
    _keepNews();
    setState(() {
      duel = resumed;
      duelError = '';
      // The same clean slate `match.found` makes: whatever the player was doing
      // before, the server says they are in a duel, so nothing else is.
      finished = null;
      queuedAt = null;
      outgoingInvite = null;
      incomingInvite = null;
      screen = WBScreen.duel;
    });
    _scrollChainToBottom();
  }

  /// Mirrors [_resumeDuel], for the team channel.
  void _resumeTeamDuel(Map<String, dynamic> payload) {
    final resumed = TeamDuelView.fromDuelUpdate(payload);
    if (resumed == null) {
      _onBadFrame();
      return;
    }
    _startingTournamentMatch = null;
    _keepNews();
    setState(() {
      teamDuel = resumed;
      teamDuelError = '';
      teamFinished = null;
      teamQueuedAt = null;
      outgoingTeamInvite = null;
      incomingTeamInvite = null;
      screen = WBScreen.teamDuel;
    });
    _scrollTeamChainToBottom();
  }

  /// Moves the time on. Not a [setState]: that would rebuild the whole screen
  /// ten times a second for the sake of one number on it. The board is replaced
  /// quietly, since its time is all that has changed, and [_clock] tells the
  /// widgets that show it.
  void _onTick() {
    final now = DateTime.now();
    final elapsed = now.difference(_lastTick).inMilliseconds;
    _lastTick = now;
    if (!mounted) return;

    final current = duel;
    final currentTeam = teamDuel;
    final watched = spectating;
    final watchedTeam = teamSpectating;
    if (screen == WBScreen.duel && current != null && current.timeLeftMs > 0) {
      final oldSeconds = (current.timeLeftMs / 1000).ceil();
      final updated = current.tick(elapsed);
      final newSeconds = (updated.timeLeftMs / 1000).ceil();
      if (current.yourTurn && newSeconds <= 5 && newSeconds > 0 && newSeconds != oldSeconds) {
        SoundEffects.instance.playCountdown();
      }
      duel = updated;
    } else if (screen == WBScreen.teamDuel && currentTeam != null && currentTeam.timeLeftMs > 0) {
      final oldSeconds = (currentTeam.timeLeftMs / 1000).ceil();
      final updated = currentTeam.tick(elapsed);
      final newSeconds = (updated.timeLeftMs / 1000).ceil();
      if (currentTeam.yourTurn && newSeconds <= 5 && newSeconds > 0 && newSeconds != oldSeconds) {
        SoundEffects.instance.playCountdown();
      }
      teamDuel = updated;
    } else if (screen == WBScreen.spectateDuel && watched != null && watched.timeLeftMs > 0) {
      spectating = watched.tick(elapsed);
    } else if (screen == WBScreen.teamSpectateDuel && watchedTeam != null && watchedTeam.timeLeftMs > 0) {
      teamSpectating = watchedTeam.tick(elapsed);
    } else if (screen == WBScreen.invite || screen == WBScreen.incoming) {
      _tickInvite();
    } else if (screen == WBScreen.teamInvite || screen == WBScreen.teamIncoming) {
      _tickTeamInvite();
    }
    _syncClock();
  }

  /// Sets [_clock] to what the current screen counts. Only a changed value is
  /// passed on, which is why the waits are given in whole seconds: that is all
  /// they show, so they redraw once a second and not on every tick.
  void _syncClock() {
    _clock.value = switch (screen) {
      WBScreen.duel => Duration(milliseconds: duel?.timeLeftMs ?? 0),
      WBScreen.teamDuel => Duration(milliseconds: teamDuel?.timeLeftMs ?? 0),
      WBScreen.spectateDuel => Duration(milliseconds: spectating?.timeLeftMs ?? 0),
      WBScreen.teamSpectateDuel => Duration(milliseconds: teamSpectating?.timeLeftMs ?? 0),
      WBScreen.match => _waitedSince(queuedAt),
      WBScreen.teamQueue => _waitedSince(teamQueuedAt),
      WBScreen.invite || WBScreen.incoming => Duration(seconds: _inviteSecondsLeft),
      WBScreen.teamInvite || WBScreen.teamIncoming => Duration(seconds: _teamInviteSecondsLeft),
      _ => Duration.zero,
    };
  }

  Duration _waitedSince(DateTime? since) =>
      since == null ? Duration.zero : Duration(seconds: DateTime.now().difference(since).inSeconds);

  /// Moves the clock under whichever invite screen is up, and — the part that
  /// was missing — ends the wait when it runs out.
  ///
  /// The countdown used to be display only, so an invite screen the server
  /// never closed stayed up forever showing 0:00. See [inviteSecondsLeftAt] for
  /// when that happens and why nothing else was going to close it.
  void _tickInvite() {
    final invite = screen == WBScreen.invite ? outgoingInvite : incomingInvite;
    final left = invite == null
        ? null
        : inviteSecondsLeftAt(_inviteStartedAt, invite.secondsLeft, DateTime.now());
    if (left == null) {
      _giveUpOnInvite();
      return;
    }
    _inviteSecondsLeft = left;
  }

  /// Ends the wait the current screen is showing and leaves that screen, the
  /// same way the server's own `invite.expired` would have.
  ///
  /// The invite is not withdrawn on the way out. The countdown starts from the
  /// server's `expiresInSeconds` at the moment its frame reached the phone, so
  /// the app's zero is never earlier than the server's, and the sweep that
  /// expires it there runs every second regardless.
  void _giveUpOnInvite() {
    setState(() {
      _inviteSecondsLeft = 0;
      if (screen == WBScreen.invite) {
        outgoingInvite = null;
        screen = WBScreen.friends;
      } else if (screen == WBScreen.incoming) {
        incomingInvite = null;
        _leaveIncoming();
      }
      if (outgoingInvite == null && incomingInvite == null) _inviteStartedAt = null;
    });
  }

  /// Mirrors [_tickInvite], for the team-invite channel.
  void _tickTeamInvite() {
    final invite = screen == WBScreen.teamInvite ? outgoingTeamInvite : incomingTeamInvite;
    final left = invite == null
        ? null
        : inviteSecondsLeftAt(_teamInviteStartedAt, invite.secondsLeft, DateTime.now());
    if (left == null) {
      _giveUpOnTeamInvite();
      return;
    }
    _teamInviteSecondsLeft = left;
  }

  /// Mirrors [_giveUpOnInvite], for the team-invite channel.
  void _giveUpOnTeamInvite() {
    setState(() {
      _teamInviteSecondsLeft = 0;
      if (screen == WBScreen.teamInvite) {
        outgoingTeamInvite = null;
        screen = WBScreen.friends;
      } else if (screen == WBScreen.teamIncoming) {
        incomingTeamInvite = null;
        _leaveIncoming();
      }
      if (outgoingTeamInvite == null && incomingTeamInvite == null) _teamInviteStartedAt = null;
    });
  }

  /// Brings a word that has just joined the chain into view.
  ///
  /// Runs after the frame that added the row, so the extent it aims at counts
  /// the new bubble. This half only answers to words arriving; the chain can
  /// also lose its place when the keyboard resizes the viewport under it, and
  /// `DuelChainPhysics` is the half that handles that.
  void _scrollChainToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!chainScrollController.hasClients) return;
      chainScrollController.animateTo(
        chainScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  /// The same courtesy [_scrollChainToBottom] pays a played duel, paid to a
  /// watched one: a spectator whose chain keeps growing off the bottom of the
  /// screen is watching the wrong half of it.
  void _scrollSpectateChainToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!spectateScrollController.hasClients) return;
      spectateScrollController.animateTo(
        spectateScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  /// [_scrollSpectateChainToBottom] again, for a watched 2v2 duel.
  void _scrollTeamSpectateChainToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!teamSpectateScrollController.hasClients) return;
      teamSpectateScrollController.animateTo(
        teamSpectateScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  /// The same courtesy [_scrollChainToBottom] pays a played 1v1 duel, paid to
  /// a team one.
  void _scrollTeamChainToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!teamChainScrollController.hasClients) return;
      teamChainScrollController.animateTo(
        teamChainScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  /// Leaving a pending invite behind used to be possible from the invite
  /// screen's "skip to matchmaking": the friend could then accept a challenge
  /// from someone already in another duel, which put one player in two duels at
  /// once and broke both. The invite is withdrawn first now.
  ///
  /// One it cannot withdraw is an invite whose `invite.sent` has not arrived
  /// yet: there is no id here to name it by. That one is taken back when its
  /// confirmation lands on the search screen — see [inviteSentActionFor].
  void startMatchmaking() {
    final pending = outgoingInvite;
    if (pending != null) _socket.send('invite.decline', {'inviteId': pending.inviteId});
    setState(() {
      outgoingInvite = null;
      queuedAt = DateTime.now();
      finished = null;
      screen = WBScreen.match;
    });
    _joinQueue('queue.join');
  }

  void cancelMatchmaking() {
    // `go` already sends `queue.leave` when leaving the match screen; sending
    // it here as well made every cancel arrive twice.
    setState(() => queuedAt = null);
    go(WBScreen.lobby);
  }

  /// The lobby's "Bot bilan jang". The slider opens on this player's own
  /// rating, rounded to a step it can actually stop on — a value between two
  /// divisions would be snapped to one on the first drag and look like the
  /// screen had changed its mind.
  void openBotBattle() {
    final mine = (me?.rating ?? BotBattleScreen.minRating).toDouble();
    final snapped = (mine / BotBattleScreen.step).round() * BotBattleScreen.step;
    setState(() => botRating = snapped.clamp(BotBattleScreen.minRating, BotBattleScreen.maxRating).round());
    go(WBScreen.botSetup);
  }

  /// Nothing changes screen here: the duel arrives as `match.found`, exactly as
  /// it does for a matched opponent or an accepted challenge, and that frame is
  /// what raises the board. A refusal comes back as an error frame instead and
  /// leaves the player on the picker, where they can simply tap again.
  ///
  /// A frame that never left the phone is the one case the server cannot answer
  /// for, and it has to be said out loud: unlike `queue.join`, which the `hello`
  /// handler repeats on every reconnect, nothing sends this one a second time,
  /// so an unreported failure is a button that does nothing at all.
  void startBotBattle() {
    // `?botTheme` drops the key entirely when no theme is picked, which is what
    // the server reads as the ordinary full-dictionary duel.
    if (_socket.send('queue.bot', {'rating': botRating, 'theme': ?botTheme})) return;
    setState(() => banner = const _Notice.error("Aloqa yo'q — jang boshlanmadi"));
  }

  void submitWord(String word) {
    if (word.trim().isEmpty) return;
    _socket.send('duel.submit', {'word': word.trim()});
  }

  /// Sends a chat line to the opponent. The server never echoes it back, so
  /// it is added to the local log here — the sender already knows what they
  /// typed, but the log would otherwise show only half the conversation.
  void sendDuelChat(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      if (!_say('duel.chat', {'text': trimmed}, trimmed)) return;
      final message = DuelChatMessage(text: trimmed, mine: true);
      duelChat = [...duelChat, message];
      _said.last.message = message;
    });
  }

  /// Sends a chat message or a reaction, and returns whether it left the phone.
  /// One that did not is given back to the player.
  bool _say(String frame, Map<String, Object> payload, [String? text]) {
    if (!_socket.send(frame, payload)) {
      if (text != null) _giveBack(text, "Aloqa yo'q — xabar yuborilmadi");
      return false;
    }
    if (text != null) _chatRefusal = null;
    final tooSoon = _socialPause?.isActive ?? false;
    // One that is refused for that does not start the pause over.
    if (!tooSoon) _socialPause = Timer(const Duration(milliseconds: 400), () {});
    _said.add(_Said(text, tooSoon: tooSoon));
    if (_said.length > 5) _said.removeAt(0);
    return true;
  }

  void _giveBack(String text, String reason) {
    _chatRefusal = ChatRefusal(id: _reactionSeq++, text: text, reason: reason);
    if (!_chatHasRoom) banner = _Notice.error(reason);
  }

  /// Whether the chat can say why a message was refused. What the keyboard
  /// leaves of a short phone, or of any with large type, is the field alone.
  bool get _chatHasRoom {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final height = media.size.height - media.padding.top - keyboard;
    return keyboard == 0 || height >= 300 + 180 * (media.textScaler.scale(1) - 1);
  }

  /// Takes a message the server has refused out of the chat, where it already
  /// stands as sent, and gives its text back to be changed.
  ///
  /// The refusal says only what was wrong. Of what has just been said it is
  /// about the newest that fits: "too fast" can only be one that followed
  /// another closely, and what a message says is only looked at when it did
  /// not.
  bool _refuseChat(Map<String, dynamic> payload) {
    const codes = {'message_offensive', 'message_too_long', 'too_fast'};
    final code = payload['code'];
    if (!_inDuel || !codes.contains(code)) return false;
    final tooFast = code == 'too_fast';
    final could = _said.reversed.where((said) => tooFast || said.text != null);
    final refused = could.where((said) => said.tooSoon == tooFast).firstOrNull ?? could.firstOrNull;
    _said.remove(refused);
    final text = refused?.text;
    // A reaction leaves nothing behind that would have to be taken back.
    if (refused == null || text == null) return false;
    setState(() {
      duelChat = [for (final line in duelChat) if (!identical(line, refused.message)) line];
      teamChat = [for (final line in teamChat) if (!identical(line, refused.message)) line];
      _giveBack(text, payload['message'] as String? ?? 'Xabar yuborilmadi');
    });
    return true;
  }

  /// Sends immediately — no confirmation, no local echo. The tap itself is
  /// the only feedback the sender needs.
  void sendDuelReaction(String emoji) => _say('duel.reaction', {'emoji': emoji});

  /// Asks for one of the bot practice's four power-ups. Nothing is marked spent
  /// here: the server answers with `duel.power_up` when it has actually given
  /// the charge, and with an error frame when it will not — asking on the bot's
  /// turn, or twice for the same one — which must not cost the charge.
  void useDuelPowerUp(DuelPowerUp powerUp) => _socket.send('duel.power_up', {'type': powerUp.id});

  void challenge(FriendDto friend) => _challengeUserId(friend.user.id);

  void _challengeUserId(int userId) => _socket.send('invite.send', {'userId': userId});

  /// The friends screen's "Kuzatish", for a friend currently `inBattle`. The
  /// screen only changes once `duel.spectate_state` actually arrives — see
  /// that case in [_applySocketEvent] — so a rejection (`self_spectate`,
  /// `already_in_duel`, `not_friends`, `not_in_duel`) just surfaces as the
  /// ordinary error banner and leaves the player exactly where they were, the
  /// same way a refused `invite.send` does.
  void spectate(FriendDto friend) {
    _watching = true;
    _socket.send('duel.spectate', {'userId': friend.user.id});
  }

  static bool _isWatch(WBScreen screen) => screen == WBScreen.spectateDuel || screen == WBScreen.teamSpectateDuel;

  /// The spectate screens' own exit.
  void leaveSpectating() => go(screenBeforeSpectate ?? WBScreen.friends);

  /// Leaves the duel being watched — see the [screen] setter, which calls this
  /// whatever it is that takes the player away. The backend also drops a
  /// spectator on socket disconnect as a backstop, but one who is still
  /// connected and simply walks away has to say so, or its registry keeps
  /// counting them as watching a duel nobody is looking at any more.
  ///
  /// `duel.unspectate` stops either kind of watch, since the app was never told
  /// which of the two it asked for.
  void _stopWatching() {
    _watching = false;
    spectating = null;
    teamSpectating = null;
    screenBeforeSpectate = null;
    _socket.send('duel.unspectate');
  }

  /// Whether a board that has come in is still to be shown. It is not once a
  /// duel of the player's own has begun between the asking and the answer:
  /// that one was never opened, so it is left here.
  bool _stillWatching() {
    if (_watching && _inDuel) _stopWatching();
    return _watching;
  }

  /// A rematch challenges the exact person just played, when that is
  /// possible. `InviteService.send` only ever lets a challenge through
  /// between friends, so this only ever manages a real rematch when the
  /// opponent already is one — an unrated bot or a stranger from
  /// matchmaking falls back to today's "find someone new" instead of
  /// tapping a button that would just come back `not_friends`.
  void rematch(FinishedDuel result) {
    final opponentId = result.opponentId;
    final opponent = result.opponentIsBot || opponentId == null ? null : _friendById(opponentId);
    if (opponent != null) {
      _challengeUserId(opponent.user.id);
    } else {
      startMatchmaking();
    }
  }

  FriendDto? _friendById(int userId) {
    for (final friend in friends) {
      if (friend.user.id == userId) return friend;
    }
    return null;
  }

  void acceptIncoming() {
    final invite = incomingInvite;
    if (invite == null) return;
    _socket.send('invite.accept', {'inviteId': invite.inviteId});
  }

  void declineIncoming() {
    final invite = incomingInvite;
    if (invite != null) _socket.send('invite.decline', {'inviteId': invite.inviteId});
    setState(() => incomingInvite = null);
    go(_searchUnderInvite ?? WBScreen.lobby);
  }

  void cancelOutgoingInvite() {
    final invite = outgoingInvite;
    if (invite != null) _socket.send('invite.decline', {'inviteId': invite.inviteId});
    setState(() => outgoingInvite = null);
    go(WBScreen.friends);
  }

  // --------------------------------------------------------------- team duels

  /// The friends screen's "jamoa taklif qilish" — mirrors [challenge] exactly.
  void inviteToTeam(FriendDto friend) => _socket.send('team_invite.send', {'userId': friend.user.id});

  void acceptIncomingTeamInvite() {
    final invite = incomingTeamInvite;
    if (invite == null) return;
    _socket.send('team_invite.accept', {'inviteId': invite.inviteId});
  }

  void declineIncomingTeamInvite() {
    final invite = incomingTeamInvite;
    if (invite != null) _socket.send('team_invite.decline', {'inviteId': invite.inviteId});
    setState(() => incomingTeamInvite = null);
    go(_searchUnderInvite ?? WBScreen.lobby);
  }

  void cancelOutgoingTeamInvite() {
    final invite = outgoingTeamInvite;
    if (invite != null) _socket.send('team_invite.decline', {'inviteId': invite.inviteId});
    setState(() => outgoingTeamInvite = null);
    go(WBScreen.friends);
  }

  /// Disbands the currently-formed team — the lobby banner's "×".
  void cancelTeam() {
    _teamCancelUnsent = !_socket.send('team.cancel');
    setState(() => teamPartner = null);
  }

  void startTeamQueue() {
    setState(() {
      teamQueuedAt = DateTime.now();
      teamFinished = null;
      banner = null; // the partner may have ended the last search a moment ago
      screen = WBScreen.teamQueue;
    });
    _joinQueue('team.queue.join');
  }

  /// The partner has started a search. It is for both of them and the server
  /// already counts this player in, so the screen goes along — with nothing to
  /// ask for, and out of whatever else could find them a duel meanwhile.
  ///
  /// Not at the cost of what the player is in the middle of, though. An invite
  /// is answered first, with this search under it like one of their own. And
  /// where something is being typed, put together or decided they are only told
  /// of it, and it opens once they are back in the lobby — see [_openWhatWaits].
  void _followPartner() {
    final invited = _isInvite(screen);
    final occupied = screen == WBScreen.organizeTournamentSetup ||
        screen == WBScreen.tournamentInvite ||
        View.of(context).viewInsets.bottom > 0;
    if (occupied && !invited) {
      banner = _Notice.info("${teamPartner?.label ?? 'Sherigingiz'} 2v2 qidiruvni boshladi");
      return;
    }
    final exit = exitFrameFor(_searchUnderInvite ?? screen, WBScreen.teamQueue);
    if (exit != null) _sendExit(exit);
    queuedAt = null;
    // The friend must not begin a duel with somebody who is searching — see
    // [startMatchmaking].
    final pending = outgoingInvite;
    if (pending != null) _socket.send('invite.decline', {'inviteId': pending.inviteId});
    outgoingInvite = null;
    banner = null;
    if (invited) {
      _searchUnderInvite = WBScreen.teamQueue;
    } else {
      screen = WBScreen.teamQueue;
    }
  }

  void cancelTeamQueue() {
    // `go` already sends `team.queue.leave` when leaving the team-queue
    // screen — see [cancelMatchmaking] for the same reasoning.
    setState(() => teamQueuedAt = null);
    go(WBScreen.lobby);
  }

  void submitTeamWord(String word) {
    if (word.trim().isEmpty) return;
    _socket.send('team_duel.submit', {'word': word.trim()});
  }

  /// Mirrors [sendDuelChat] — the server fans the line out to the other three
  /// and never echoes it back, so the sender's own copy is added here.
  void sendTeamChat(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    setState(() {
      if (!_say('team_duel.chat', {'text': trimmed}, trimmed)) return;
      final message = TeamChatMessage(text: trimmed, sender: null);
      teamChat = [...teamChat, message];
      _said.last.message = message;
    });
  }

  /// Mirrors [sendDuelReaction]: sent immediately, with no local echo.
  void sendTeamReaction(String emoji) => _say('team_duel.reaction', {'emoji': emoji});

  /// The team result screens' "Yana o'ynash". Nothing disbands a team when its
  /// duel ends, so the same two players simply queue again — there is no
  /// team-to-team challenge to send, so a rematch is a fresh search rather than
  /// a call back to the two opponents just played. A team that did break up in
  /// between — a partner who disconnected — has nothing to queue, and goes back
  /// to the lobby instead of asking the server for a refusal.
  void rematchAsTeam() {
    if (teamPartner == null) {
      go(WBScreen.lobby);
      return;
    }
    startTeamQueue();
  }

  // ------------------------------------------------------------- navigation

  static WBTab? _tabOf(WBScreen screen) => switch (screen) {
        WBScreen.lobby => WBTab.home,
        WBScreen.friends => WBTab.friends,
        WBScreen.board => WBTab.board,
        WBScreen.profile => WBTab.profile,
        _ => null,
      };

  /// Whether a live duel is on the screen, 1v1 or 2v2.
  bool get _inDuel => screen == WBScreen.duel || screen == WBScreen.teamDuel;

  /// Sends one of the frames [exitFrameFor] names, and returns whether it went
  /// out.
  bool _sendExit(String frame) {
    final delivered = _socket.send(frame);
    _joining = null;
    if (frame == 'team.queue.leave') _teamLeaveUnanswered = true;
    if (delivered && frame == 'team.queue.leave') {
      _leavingTeamQueue?.cancel();
      _leavingTeamQueue = Timer(const Duration(seconds: 5), () => _leavingTeamQueue = null);
    }
    return delivered;
  }

  /// Opens a screen the player has asked for, and tells the server what that
  /// takes them out of.
  ///
  /// Out of a duel it takes them only with [forfeit], which is theirs to say
  /// and which only [confirmLeaveDuel] passes on. Whatever else ends up here
  /// during one — a link tapped in another app, an answer to a request that
  /// `match.found` has overtaken — is not worth losing the duel for.
  void go(WBScreen next, {bool forfeit = false}) {
    if (_inDuel && !forfeit) return;

    final from = _tabOf(screen);
    final to = _tabOf(next);
    previousNavTab = from != null && to != null && from != to ? from : null;

    // Walking out of a duel is a forfeit — the server decides the rest.
    final exit = exitFrameFor(_searchUnderInvite ?? screen, next);
    final delivered = exit == null || _sendExit(exit);

    setState(() {
      screen = next;
      if (exit == 'team.queue.leave') teamQueuedAt = null;
      // A forfeit that never left the phone is not nothing to report. The
      // player is off the duel screen and the server still has them on it, and
      // the app has no honest way to close that gap itself: `duel.forfeit`
      // names no duel, so replaying it when the socket returns would forfeit
      // whatever duel the server has *then* — including a fresh one the player
      // has since been paired into. Queueing it would trade a duel the player
      // meant to leave for one they meant to play.
      //
      // What closes it instead is the server's own disconnect grace: a socket
      // this far down is about to be counted as gone, and the duel ends there.
      // So the app says what happened and lets that run.
      banner = delivered ? null : const _Notice.error("Aloqa yo'q — server bundan xabarsiz");
      if (delivered) _showNews();
      duelError = '';
      teamDuelError = '';
      // The chat and reactions belong to the duel just left, not whatever
      // comes next — same as the rest of this duel's state, none of which
      // outlives the screen it was shown on. `exit` names this move as a
      // forfeit only when it is leaving the duel screen, which is exactly
      // when there is a chat log to drop.
      if (exit == 'duel.forfeit') {
        _forfeitedDuelId = duel?.duelId;
        duelChat = const [];
        duelReaction = null;
        duelPowerUps = const DuelPowerUps();
      }
      if (exit == 'team_duel.forfeit') {
        _forfeitedTeamDuelId = teamDuel?.duelId;
        teamChat = const [];
        teamReaction = null;
      }
    });

    switch (next) {
      case WBScreen.board:
        unawaited(_loadBoard());
      case WBScreen.profile:
        unawaited(_loadProfile());
      case WBScreen.history:
        unawaited(_loadHistory());
      case WBScreen.blockedUsers:
        unawaited(_loadBlockedUsers());
      case WBScreen.practice:
        unawaited(_loadPractice());
      case WBScreen.botSetup:
        unawaited(_loadBotThemes());
      case WBScreen.friends:
      case WBScreen.lobby:
        unawaited(_refreshSocial());
        unawaited(_refreshActiveTournament());
      // Only ever returned to, from an invite — see [_leaveIncoming].
      case WBScreen.match:
      case WBScreen.teamQueue:
        _rejoinQueue();
      default:
        break;
    }

    // The way back from a duel ends here, past its result: now what came in the
    // middle of it can open. After a forfeit the result is still to come. An
    // aborted duel does not come through here at all, and rightly so — it means
    // the server is going away, with nothing to show a bracket from — so there
    // it keeps until the player is next back in the lobby.
    if (next == WBScreen.lobby && !forfeit) _openWhatWaits();
  }

  /// Opens what the player could not be taken to when it came up. One thing at a
  /// time: the rest keeps for the next time they are back in the lobby.
  void _openWhatWaits() {
    // Somebody is waiting for this one, so it goes before the link.
    if (teamQueuedAt != null && teamPartner != null) {
      go(WBScreen.teamQueue);
      return;
    }
    _openPendingDeepLink();
    if (screen != WBScreen.lobby || organizingTournament == null) return;
    // Created just as a duel began, or left for one. Nothing else leads there,
    // and only there can it be started.
    go(WBScreen.organizeTournamentManage);
    unawaited(_loadOrganizingParticipants());
  }

  /// The only way out of a live duel, shared by the Android back gesture and
  /// the duel screens' own exit button — iOS has neither a hardware back
  /// button nor a page route to swipe, so without that button there is no way
  /// off the board at all. Leaving forfeits (see [go]), which is far too much
  /// to hand a stray gesture, so it is asked about first.
  Future<void> confirmLeaveDuel() async {
    final from = screen;
    final answer = await showDialog<bool>(
      context: context,
      builder: (context) => WBDialog(
        title: "Taslim bo'lasizmi?",
        actions: [
          WBButton(
            onTap: () => Navigator.of(context).pop(true),
            tone: WBTone.red,
            label: "Ha, taslim bo'lish",
            height: 52,
          ),
          WBButton.quiet(
            onTap: () => Navigator.of(context).pop(false),
            label: 'Bekor qilish',
            height: 52,
          ),
        ],
        child: WBDialog.message("O'yin mag'lubiyat bilan tugaydi."),
      ),
    );
    // The duel can end while the question is still on screen — a turn timed
    // out, or the opponent walked out first — and the result screen that
    // replaced it is not something to forfeit out of.
    if (!mounted || answer != true || screen != from) return;
    go(WBScreen.lobby, forfeit: true);
  }

  void handleBack() {
    switch (screen) {
      case WBScreen.onb1:
      case WBScreen.lobby:
      case WBScreen.loading:
      case WBScreen.offline:
      case WBScreen.replaced:
        SystemNavigator.pop();
      case WBScreen.onb2:
        go(WBScreen.onb1);
      // Reached from the profile, so back belongs there and not on the lobby.
      case WBScreen.history:
      case WBScreen.blockedUsers:
        go(WBScreen.profile);
      case WBScreen.invite:
        cancelOutgoingInvite();
      case WBScreen.incoming:
        declineIncoming();
      case WBScreen.teamInvite:
        cancelOutgoingTeamInvite();
      case WBScreen.teamIncoming:
        declineIncomingTeamInvite();
      case WBScreen.spectateDuel:
      case WBScreen.teamSpectateDuel:
        leaveSpectating();
      case WBScreen.organizeTournamentSetup:
        go(WBScreen.friends);
      case WBScreen.organizeTournamentManage:
        leaveOrganizingTournament();
      // Named rather than left to the fallback below: for these two the
      // fallback's `go` is a forfeit, and a back-gesture is not consent to one.
      case WBScreen.duel:
      case WBScreen.teamDuel:
        unawaited(confirmLeaveDuel());
      default:
        go(WBScreen.lobby);
    }
  }

  // ----------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    final notice = banner ??
        (screen == WBScreen.onb1 && busy && _serverWaking
            ? const _Notice.info("Server uyg'onmoqda. Bu bir necha daqiqa olishi mumkin, keyin o'zi davom etadi.")
            : null);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) handleBack();
      },
      child: ColoredBox(
        color: WBColors.bg,
        child: AppCanvas(
          child: Stack(
            children: [
              Positioned.fill(child: _screen()),
              if (notice != null)
                Positioned.fill(
                  child: _Banner(
                    notice: notice,
                    overTabs: _tabOf(screen) != null,
                    onDismiss: _dismissBanner,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _dismissBanner() => setState(() {
        banner = null;
        _showNews();
      });

  Widget _screen() {
    final user = me;
    return switch (screen) {
      WBScreen.loading => LoadingScreen(waking: _serverWaking),
      // The retry needs no `busy` gate of its own: [_bootstrap] leaves this
      // screen for the spinner in the same `setState` that raises the flag, so
      // there is no repaint in which a disabled button could be drawn — and a
      // second tap inside that one frame still holds the callback this build
      // handed it. The guard inside [_bootstrap] is the one that can see it.
      WBScreen.offline => LoadingScreen(
          message: banner?.text ?? "Serverga ulanib bo'lmadi",
          onRetry: _bootstrap,
        ),
      WBScreen.replaced => SessionReplacedScreen(
          onContinue: continueHere,
          onSignOut: leaveThisDevice,
        ),
      WBScreen.onb1 => Onboarding1Screen(
          onGoogle: loginWithGoogle,
          onDevLogin: ApiConfig.googleConfigured || kReleaseMode ? null : loginDev,
          onRegister: registerWithPassword,
          onLogin: loginWithPassword,
          onRequestPasswordReset: requestPasswordReset,
          onCompletePasswordReset: completePasswordReset,
          showGoogle: ApiConfig.googleConfiguredForPlatform,
          googleButton: kIsWeb
              ? AdminGoogleButton(
                  onIdToken: (token) => unawaited(loginWithGoogleToken(token)),
                  onError: _loginFailed,
                  enabled: !busy,
                )
              : null,
          googleUnavailableMessage: ApiConfig.googleUnavailableMessage,
          busy: busy,
          onTerms: openTerms,
          onPrivacyPolicy: openPrivacyPolicy,
          onConsent: (accepted) => _acceptedTerms = accepted,
          nicknameProblem: _registerNickProblem,
          onNicknameChanged: () {
            if (_registerNickProblem != null) setState(() => _registerNickProblem = null);
          },
        ),
      WBScreen.onb2 => Onboarding2Screen(
          nickname: nickname,
          nickState: nickState,
          nickError: nickError,
          suggestions: nickSuggestions,
          onNickChanged: setNick,
          onPickSuggestion: setNick,
          onSubmit: nickState == NickState.free && !busy ? claimNickname : null,
        ),
      WBScreen.lobby => LobbyScreen(
          user: user,
          onlineCount: onlineCount,
          friendRequestCount: friendRequests.length,
          friendsOnlineCount: friends.where((f) => f.online).length,
          incoming: incomingInvite,
          tournamentInvite: tournamentInvite,
          tournamentMatchReady: tournamentMatchReady,
          activeTournament: activeTournament,
          onStartMatch: startMatchmaking,
          onBotBattle: openBotBattle,
          onFriends: () => go(WBScreen.friends),
          onPractice: () => go(WBScreen.practice),
          onIncoming: () => go(WBScreen.incoming),
          onBoard: () => go(WBScreen.board),
          onProfile: () => go(WBScreen.profile),
          onOpenTournamentInvite: openTournamentInvite,
          onStartTournamentMatch: startReadyTournamentMatch,
          onOpenTournamentBracket: () => openTournamentBracket(activeTournament!.id),
          onOpenTournamentsBrowse: openTournamentsBrowse,
          teamPartner: teamPartner,
          onStartTeamQueue: startTeamQueue,
          onCancelTeam: cancelTeam,
          incomingTeam: incomingTeamInvite,
          onIncomingTeam: () => go(WBScreen.teamIncoming),
          previousTab: previousNavTab,
        ),
      WBScreen.match => MatchmakingScreen(
          user: user,
          matchClock: _clock,
          onCancel: cancelMatchmaking,
        ),
      WBScreen.botSetup => BotBattleScreen(
          rating: botRating,
          myRating: user?.rating,
          themes: botThemes,
          theme: botTheme,
          onRatingChanged: (value) => setState(() => botRating = value),
          onThemeChanged: (value) => setState(() => botTheme = value),
          onStart: startBotBattle,
          onBack: () => go(WBScreen.lobby),
        ),
      WBScreen.duel => DuelScreen(
          duel: duel,
          clock: _clock,
          me: user,
          error: duelError,
          scrollController: chainScrollController,
          onSubmit: submitWord,
          chatLog: duelChat,
          chatRefusal: _chatRefusal,
          onSendChat: sendDuelChat,
          onSendReaction: sendDuelReaction,
          reaction: duelReaction,
          powerUps: duelPowerUps,
          onPowerUp: useDuelPowerUp,
          onLeave: confirmLeaveDuel,
          onOpponentActions: (chatLine) {
            final current = duel;
            if (current == null) return;
            unawaited(openPlayerActions(
              [current.opponent],
              chatLine == null ? ReportContext.duel : ReportContext.chat,
              chatLine: chatLine,
              matchRef: current.duelId,
            ));
          },
        ),
      WBScreen.win => WinScreen(
          result: finished,
          words: finished?.words ?? const [],
          onRematch: () {
            final result = finished;
            result == null ? startMatchmaking() : rematch(result);
          },
          onHome: () => go(WBScreen.lobby),
        ),
      WBScreen.lose => LoseScreen(
          result: finished,
          words: finished?.words ?? const [],
          onRematch: () {
            final result = finished;
            result == null ? startMatchmaking() : rematch(result);
          },
          onHome: () => go(WBScreen.lobby),
          onPractice: () => go(WBScreen.practice),
        ),
      WBScreen.teamQueue => TeamQueueScreen(
          user: user,
          partner: teamPartner,
          matchClock: _clock,
          onCancel: cancelTeamQueue,
        ),
      WBScreen.teamDuel => TeamDuelScreen(
          duel: teamDuel,
          clock: _clock,
          me: user,
          error: teamDuelError,
          scrollController: teamChainScrollController,
          onSubmit: submitTeamWord,
          chatLog: teamChat,
          chatRefusal: _chatRefusal,
          onSendChat: sendTeamChat,
          onSendReaction: sendTeamReaction,
          reaction: teamReaction,
          onLeave: confirmLeaveDuel,
          onPlayerActions: (players, chatLine) => unawaited(openPlayerActions(
            players,
            chatLine == null ? ReportContext.duel : ReportContext.chat,
            chatLine: chatLine,
            matchRef: teamDuel?.duelId,
          )),
        ),
      WBScreen.teamWin => TeamWinScreen(
          me: user,
          result: teamFinished,
          onRematch: rematchAsTeam,
          onHome: () => go(WBScreen.lobby),
        ),
      WBScreen.teamLose => TeamLoseScreen(
          me: user,
          result: teamFinished,
          onRematch: rematchAsTeam,
          onHome: () => go(WBScreen.lobby),
          onPractice: () => go(WBScreen.practice),
        ),
      WBScreen.spectateDuel => SpectateDuelScreen(
          state: spectating,
          clock: _clock,
          scrollController: spectateScrollController,
          onBack: leaveSpectating,
        ),
      WBScreen.teamSpectateDuel => TeamSpectateDuelScreen(
          state: teamSpectating,
          clock: _clock,
          scrollController: teamSpectateScrollController,
          onBack: leaveSpectating,
        ),
      WBScreen.board => BoardScreen(
          board: board,
          tabGlobal: boardGlobal,
          onGlobalTab: () {
            setState(() {
              boardGlobal = true;
              board = null;
            });
            unawaited(_loadBoard());
          },
          onClassTab: () {
            setState(() {
              boardGlobal = false;
              board = null;
            });
            unawaited(_loadBoard());
          },
          onHome: () => go(WBScreen.lobby),
          onFriends: () => go(WBScreen.friends),
          onProfile: () => go(WBScreen.profile),
          friendRequestCount: friendRequests.length,
          previousTab: previousNavTab,
        ),
      WBScreen.profile => ProfileScreen(
          profile: profile,
          onHome: () => go(WBScreen.lobby),
          onFriends: () => go(WBScreen.friends),
          onBoard: () => go(WBScreen.board),
          friendRequestCount: friendRequests.length,
          onHistory: () => go(WBScreen.history),
          onBlockedUsers: () => go(WBScreen.blockedUsers),
          favoritesCount: favoriteWords.length,
          onFavorites: () {
            unawaited(_loadFavorites());
            FavoriteWordsSheet.show(
              context,
              favorites: favoriteWords,
              onRemove: _removeFavoriteWord,
            );
          },
          onPrivacyPolicy: openPrivacyPolicy,
          onTerms: openTerms,
          passwordResetAvailable: passwordResetAvailable,
          recoveryEmailVerified: recoveryEmailVerified,
          recoveryEmailMasked: recoveryEmailMasked,
          recoveryEmailPending: recoveryEmailPending,
          recoveryEmailResendAfterSeconds: recoveryEmailResendAfterSeconds,
          onChangePassword: changePassword,
          onRequestRecoveryEmail: requestRecoveryEmail,
          onVerifyRecoveryEmail: verifyRecoveryEmail,
          onLogout: logout,
          onDeleteAccount: deleteAccount,
          busy: busy,
          previousTab: previousNavTab,
        ),
      WBScreen.history => HistoryScreen(
          matches: history,
          onBack: () => go(WBScreen.profile),
        ),
      WBScreen.blockedUsers => BlockedUsersScreen(
          users: blockedUsers,
          onUnblock: unblockUser,
          onBack: () => go(WBScreen.profile),
        ),
      WBScreen.practice => PracticeScreen(
          word: practiceWord,
          hints: practiceHints,
          onHint: loadHints,
          selectedHintLetter: practiceHintLetter,
          selectedLengthFilter: practiceHintLength,
          onHintFilterChanged: _onPracticeHintFilterChanged,
          onCheckWord: _checkPracticeWord,
          rareDrills: rareDrills,
          selectedDrillLetter: rareDrillLetter,
          onSelectDrillLetter: (letter) => setState(() => rareDrillLetter = letter),
          onRotateDrillPrompt: _rotateRareDrillPrompt,
          onCheckDrillWord: (letter, candidate) => _checkPracticeWord(candidate, requiredLetter: letter),
          favoriteWords: favoriteWords,
          onToggleFavorite: _toggleFavorite,
          onRemoveFavorite: _removeFavoriteWord,
          onBack: () => go(WBScreen.lobby),
        ),
      WBScreen.friends => FriendsScreen(
          search: search,
          searchResults: searchResults,
          searchLoading: searchLoading,
          searchError: searchError,
          isRequestSent: requestSentTo,
          requests: friendRequests,
          friends: friends,
          onSearchChanged: setSearch,
          onClearSearch: clearSearch,
          onSendRequest: sendFriendRequest,
          onAccept: acceptRequest,
          onDecline: declineRequest,
          onChallenge: challenge,
          onSpectate: spectate,
          onTeamInvite: inviteToTeam,
          onPlayerActions: (user) => unawaited(openPlayerActions([user], ReportContext.profile)),
          onHeadToHead: (friend) => unawaited(openFriendHeadToHead(friend)),
          onHome: () => go(WBScreen.lobby),
          onBoard: () => go(WBScreen.board),
          onProfile: () => go(WBScreen.profile),
          onOrganizeTournament: openOrganizeTournament,
          previousTab: previousNavTab,
        ),
      WBScreen.invite => InviteScreen(
          me: user,
          invite: outgoingInvite,
          clock: _clock,
          onSkipToMatch: startMatchmaking,
          onCancel: cancelOutgoingInvite,
        ),
      WBScreen.incoming => IncomingScreen(
          invite: incomingInvite,
          clock: _clock,
          onAccept: acceptIncoming,
          onDismiss: declineIncoming,
        ),
      WBScreen.teamInvite => TeamInviteScreen(
          me: user,
          invite: outgoingTeamInvite,
          clock: _clock,
          onCancel: cancelOutgoingTeamInvite,
        ),
      WBScreen.teamIncoming => TeamIncomingScreen(
          invite: incomingTeamInvite,
          clock: _clock,
          onAccept: acceptIncomingTeamInvite,
          onDismiss: declineIncomingTeamInvite,
        ),
      WBScreen.tournamentInvite => TournamentInviteScreen(
          invite: tournamentInvite,
          onAccept: acceptTournamentInvite,
          onDecline: declineTournamentInvite,
        ),
      WBScreen.tournamentBracket => TournamentBracketScreen(
          detail: tournamentDetail,
          hidden: _tournamentHidden,
          cancelled: _tournamentCancelled,
          onBack: () => go(WBScreen.lobby),
          meId: me?.id,
          onCancel: cancelViewedTournament,
        ),
      WBScreen.organizeTournamentSetup => OrganizeTournamentScreen(
          friends: friends,
          busy: busy,
          onBack: () => go(WBScreen.friends),
          onSubmit: createAndInviteTournament,
          onSubmitTeams: createAndInviteTeamTournament,
        ),
      WBScreen.organizeTournamentManage => OrganizeTournamentManageScreen(
          tournament: organizingTournament,
          participants: organizingParticipants,
          busy: busy,
          onBack: leaveOrganizingTournament,
          onRefresh: () => unawaited(_loadOrganizingParticipants()),
          onStart: startOrganizedTournament,
          onCancel: cancelOrganizedTournament,
          friends: friends,
          onRemove: removeParticipant,
          onInvite: inviteToOrganizedTournament,
        ),
      WBScreen.tournamentsBrowse => TournamentsBrowseScreen(
          tournaments: tournamentBrowseList,
          loading: _tournamentBrowseLoading,
          loadingMore: _tournamentBrowseLoadingMore,
          busy: busy,
          meRating: user?.rating,
          onBack: () => go(WBScreen.lobby),
          onRefresh: () => unawaited(_loadTournamentsBrowse(0)),
          onLoadMore: _tournamentBrowseLoadingMore || !_tournamentBrowseHasMore ? null : loadMoreTournamentsBrowse,
          onSpectate: openTournamentBracket,
          onJoin: joinTournament,
        ),
    };
  }
}

/// A dismissible strip for connection trouble and refused actions — on a real
/// network something has to say what went wrong — and for what has gone well, or
/// has happened without the player, in colours of their own.
class _Banner extends StatelessWidget {
  const _Banner({required this.notice, required this.overTabs, required this.onDismiss});

  final _Notice notice;

  /// Whether there is a tab bar, whose place the banner then takes: a little
  /// less, and the bar's rounded ends would show around it. Above the bar it
  /// would hide what there is to tap at the end of the lobby.
  final bool overTabs;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final tone = notice.kind.tone;
    // The bottom of the screen is where the word field is while the keyboard is
    // up: over it, the banner would hide what is being typed.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Align(
      alignment: typing ? Alignment.center : Alignment.bottomCenter,
      child: Padding(
        padding: overTabs
            ? const EdgeInsets.fromLTRB(BottomNav.sideMargin, 16, BottomNav.sideMargin, BottomNav.bottomMargin)
            : const EdgeInsets.all(16),
        child: GestureDetector(
          onTap: onDismiss,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: overTabs ? BottomNav.fullHeight : 0),
            child: WBCard(
              tone: tone,
              radius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(notice.kind.icon, size: 20, color: tone.text),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      notice.text,
                      style: WBText.grotesk(size: 13.5, weight: FontWeight.w600, color: tone.text),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(Icons.close_rounded, size: 18, color: tone.text),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
