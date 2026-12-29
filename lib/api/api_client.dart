import 'package:http/http.dart' as http;

import 'api_exception.dart';
import 'models.dart';
import 'rest_transport.dart';
import 'tournament_models.dart';

typedef RecoveryEmailStatus = ({
  bool passwordResetAvailable,
  bool verified,
  String? maskedEmail,
  String? pendingEmail,
  int resendAfterSeconds,
});

/// What the server answers a sign-in with. [deviceToken] is for the next one, and
/// outlives this session — see `DeviceTokens`. A server from before there were
/// any sends none.
typedef SignedIn = ({String token, UserDto user, bool needsNickname, String? deviceToken});

/// Thin REST client. Every call carries the JWT and turns a non-2xx response
/// into an [ApiException] with the server's own error code, so screens can
/// react to `nickname_taken` or a 401 without parsing strings.
///
/// The header, the timeout and the error rule live in [RestTransport], which the
/// admin panel's client shares — see `lib/admin/admin_api_client.dart`.
class ApiClient {
  ApiClient({http.Client? httpClient}) : _rest = RestTransport(httpClient: httpClient);

  final RestTransport _rest;

  /// The JWT sent with every call. Null before login and after logout.
  String? get token => _rest.token;

  set token(String? value) => _rest.token = value;

  Future<dynamic> _get(String path, [Map<String, dynamic>? query]) => _inSession(() => _rest.get(path, query));

  Future<dynamic> _post(String path, [Object? body]) => _inSession(() => _rest.post(path, body));

  Future<dynamic> _put(String path, Object body) => _inSession(() => _rest.put(path, body));

  Future<dynamic> _delete(String path) => _inSession(() => _rest.delete(path));

  /// Passes on what a [call] came to, unless the player who made it has signed
  /// out meanwhile.
  ///
  /// An answer still on its way at logout is about the account that left. Taken
  /// as it comes, it puts that account's profile back on the screen, or its
  /// favourites back on the phone, for whoever signs in next — and a 401, which
  /// is all the old token is good for by then, signs that player out too.
  Future<dynamic> _inSession(Future<dynamic> Function() call) async {
    final asker = token;
    try {
      final answer = await call();
      if (token == asker) return answer;
    } on ApiException {
      if (token == asker) rethrow;
    }
    throw ApiException.signedOut();
  }

  /// Asks for nothing, to find out whether the server is up — and, where it has
  /// been put to sleep, to have it woken. Any answer of its own will do, a
  /// refusal as well.
  Future<void> knock() async {
    try {
      await _get('/themes');
    } on ApiException catch (e) {
      if (e.statusCode == null || e.isNoAnswer) rethrow;
    }
  }

  // ---------------------------------------------------------------- auth

  /// Production login. The idToken comes from `GoogleAuth`; the server checks
  /// it against Google's public keys before issuing our own token.
  ///
  /// An account that is not there yet is opened only with [acceptedTerms], and
  /// refused as `terms_required` without. The same token can then be sent again.
  Future<SignedIn> loginWithGoogle(
    String idToken, {
    bool acceptedTerms = false,
  }) async {
    final json = await _post('/auth/google', {'idToken': idToken, 'acceptedTerms': acceptedTerms})
        as Map<String, dynamic>;
    return _loginResult(json);
  }

  /// Throwaway account for development, served only while the backend runs
  /// with `wordbattle.dev-login-enabled`. Every call creates a new player.
  Future<SignedIn> loginDev(String displayName) async {
    final json = await _post('/auth/dev', {'displayName': displayName}) as Map<String, dynamic>;
    return _loginResult(json);
  }

  /// Instagram-style sign-up: the player picks the nickname and password
  /// themselves. The nickname doubles as the login name, so a fresh account
  /// never needs the second onboarding screen a Google sign-in does.
  /// [acceptedTerms] is the box they ticked; the server refuses without it.
  Future<({SignedIn login, bool recoveryEmailSent})> registerWithPassword(
      String nickname, String email, String password, {required bool acceptedTerms}) async {
    final json = await _post('/auth/register', {
      'nickname': nickname,
      'email': email,
      'password': password,
      'acceptedTerms': acceptedTerms,
    }) as Map<String, dynamic>;
    return (login: _loginResult(json), recoveryEmailSent: json['recoveryEmailSent'] as bool? ?? false);
  }

  /// Signs back in with the nickname and password chosen at registration.
  ///
  /// [deviceToken] is the one this phone has for that account, if any. It is no
  /// part of the password: it only keeps a stranger who goes on failing at the
  /// account from using up this player's tries as well.
  Future<SignedIn> loginWithPassword(String nickname, String password, {String? deviceToken}) async {
    final json = await _post('/auth/login', {
      'nickname': nickname,
      'password': password,
      'deviceToken': ?deviceToken,
    }) as Map<String, dynamic>;
    return _loginResult(json);
  }

  /// Signs out on the server, revoking the token across all devices. This one's
  /// [deviceToken] goes with them, and the answer is the one to keep instead.
  Future<String?> logout({String? deviceToken}) async {
    final json = await _post('/auth/logout', deviceToken == null ? null : {'deviceToken': deviceToken});
    return json is Map ? json['deviceToken'] as String? : null;
  }

  Future<bool> requestPasswordReset(String email) async {
    final json = await _post('/auth/password-reset/request', {'email': email}) as Map<String, dynamic>;
    return json['deliveryAvailable'] as bool? ?? false;
  }

  /// Says whose password it was, along with a device token to sign in to that
  /// account with. Null from a server that does not know of them.
  Future<({int userId, String nickname, String deviceToken})?> completePasswordReset(
      String email, String code, String newPassword) async {
    final json = await _post('/auth/password-reset/complete', {
      'email': email,
      'code': code,
      'newPassword': newPassword,
      'rememberDevice': true,
    });
    if (json is! Map || json['deviceToken'] == null) return null;
    return (
      userId: (json['userId'] as num).toInt(),
      nickname: json['nickname'] as String,
      deviceToken: json['deviceToken'] as String,
    );
  }

  Future<RecoveryEmailStatus> recoveryEmailStatus() async {
    final json = await _get('/auth/recovery-email/status') as Map<String, dynamic>;
    return (
      passwordResetAvailable: json['passwordResetAvailable'] as bool? ?? false,
      verified: json['verified'] as bool? ?? false,
      maskedEmail: json['maskedEmail'] as String?,
      pendingEmail: json['pendingEmail'] as String?,
      resendAfterSeconds: json['verificationResendAfterSeconds'] as int? ?? 0,
    );
  }

  /// The address a forgotten password can be reset through, so whoever could set
  /// it would have the account: the server wants the password there is for it.
  Future<bool> requestRecoveryEmail(String email, String currentPassword) async {
    final json = await _post('/auth/recovery-email/request', {
      'email': email,
      'currentPassword': currentPassword,
    }) as Map<String, dynamic>;
    return json['sent'] as bool? ?? false;
  }

  Future<void> verifyRecoveryEmail(String code) =>
      _post('/auth/recovery-email/verify', {'code': code});

  SignedIn _loginResult(Map<String, dynamic> json) => (
        token: json['token'] as String,
        user: UserDto.fromJson(json['user'] as Map<String, dynamic>),
        needsNickname: json['needsNickname'] as bool? ?? false,
        deviceToken: json['deviceToken'] as String?,
      );

  // --------------------------------------------------------------- users

  Future<UserDto> me() async => UserDto.fromJson(await _get('/users/me') as Map<String, dynamic>);

  Future<NicknameCheck> checkNickname(String value) async =>
      NicknameCheck.fromJson(await _get('/users/nickname/check', {'value': value}) as Map<String, dynamic>);

  Future<UserDto> claimNickname(String nickname) async =>
      UserDto.fromJson(await _put('/users/me/nickname', {'nickname': nickname}) as Map<String, dynamic>);

  Future<ProfileDto> profile() async => ProfileDto.fromJson(await _get('/users/me/profile') as Map<String, dynamic>);

  Future<UserDto> setCity(String city) async =>
      UserDto.fromJson(await _put('/users/me/city', {'city': city}) as Map<String, dynamic>);

  /// Replaces the password. Every token of the account is dead from then on, the
  /// one this was asked with too: the answer is a login, and the session goes on
  /// with what is in it.
  Future<SignedIn> changePassword(String currentPassword, String newPassword) async {
    final json = await _put('/users/me/password', {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
    }) as Map<String, dynamic>;
    return _loginResult(json);
  }

  /// Deletes the account for good. The token is dead the moment this returns.
  Future<void> deleteAccount() => _delete('/users/me');

  Future<List<UserDto>> searchUsers(String query) async {
    final list = await _get('/users/search', {'q': query}) as List;
    return list.map((e) => UserDto.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ------------------------------------------------------------- friends

  Future<List<FriendDto>> friends() async {
    final list = await _get('/friends') as List;
    return list.map((e) => FriendDto.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<FriendRequestDto>> friendRequests() async {
    final list = await _get('/friends/requests') as List;
    return list.map((e) => FriendRequestDto.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<void> sendFriendRequest(int userId) => _post('/friends/requests', {'userId': userId});

  Future<void> acceptFriendRequest(int id) => _post('/friends/requests/$id/accept');

  Future<void> declineFriendRequest(int id) => _post('/friends/requests/$id/decline');

  Future<void> removeFriend(int userId) => _delete('/friends/$userId');

  Future<HeadToHeadDto> friendHeadToHead(int userId, {int limit = 10}) async =>
      HeadToHeadDto.fromJson(
        await _get('/friends/$userId/head-to-head', {'limit': limit}) as Map<String, dynamic>,
      );

  // -------------------------------------------------------------- safety

  /// Blocks the player: the friendship ends, and until [unblockUser] no chat,
  /// challenge or friend request passes between the two in either direction.
  /// Blocking somebody already blocked changes nothing.
  Future<void> blockUser(int userId) => _post('/users/$userId/block');

  Future<void> unblockUser(int userId) => _delete('/users/$userId/block');

  Future<List<BlockedUserDto>> blockedUsers() async {
    final list = await _get('/users/me/blocks') as List;
    return list.map((e) => BlockedUserDto.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Files a report. [details] is the player's own words, left out when blank;
  /// [matchRef] names the live duel it was filed during. The server allows ten
  /// a day and answers the eleventh with `429 report_limit`.
  Future<void> reportUser(
    int userId,
    ReportReason reason, {
    String? details,
    ReportContext? context,
    String? matchRef,
  }) {
    final trimmed = details?.trim() ?? '';
    return _post('/users/$userId/report', {
      'reason': reason.wire,
      if (trimmed.isNotEmpty) 'details': trimmed,
      if (context != null) 'context': context.name,
      'matchRef': ?matchRef,
    });
  }

  // ------------------------------------------------------------- history

  Future<List<MatchSummaryDto>> matchHistory({int limit = 20}) async {
    final list = await _get('/matches', {'limit': limit}) as List;
    return list.map((e) => MatchSummaryDto.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<MatchDetailDto> matchDetail(int id) async =>
      MatchDetailDto.fromJson(await _get('/matches/$id') as Map<String, dynamic>);

  // --------------------------------------------------- leaderboard, extras

  Future<LeaderboardDto> globalLeaderboard() async =>
      LeaderboardDto.fromJson(await _get('/leaderboard/global') as Map<String, dynamic>);

  Future<LeaderboardDto> friendsLeaderboard() async =>
      LeaderboardDto.fromJson(await _get('/leaderboard/friends') as Map<String, dynamic>);

  Future<PracticeWordDto> practiceWord() async =>
      PracticeWordDto.fromJson(await _get('/practice/word') as Map<String, dynamic>);

  Future<List<String>> practiceHints(
    String letter, {
    int? minLength,
    int? maxLength,
    int limit = 6,
  }) async {
    final query = <String, dynamic>{
      'letter': letter,
      'limit': limit,
      'minLength': ?minLength,
      'maxLength': ?maxLength,
    };
    final list = await _get('/practice/hints', query) as List;
    return list.map((e) => e as String).toList();
  }

  Future<PracticeCheckDto> checkPracticeWord(String word, {String? requiredLetter}) async {
    final query = <String, dynamic>{'word': word};
    if (requiredLetter != null && requiredLetter.isNotEmpty) {
      query['requiredLetter'] = requiredLetter;
    }
    return PracticeCheckDto.fromJson(
      await _get('/practice/check', query) as Map<String, dynamic>,
    );
  }

  /// Fetches the rare-letter specialization drills (`x` and `q`).
  Future<List<RareLetterDrillDto>> practiceDrills({int offset = 0}) async {
    final query = offset > 0 ? <String, dynamic>{'offset': offset} : null;
    final list = await _get('/practice/drills', query) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(RareLetterDrillDto.fromJson)
        .toList();
  }

  /// Fetches a single rare-letter drill (`x` or `q`) with optional prompt offset.
  Future<RareLetterDrillDto> practiceDrill(String letter, {int offset = 0}) async {
    final clean = letter.trim().toLowerCase();
    final query = offset > 0 ? <String, dynamic>{'offset': offset} : null;
    return RareLetterDrillDto.fromJson(
      await _get('/practice/drills/$clean', query) as Map<String, dynamic>,
    );
  }

  /// Lists personal favorite words bookmarked by the signed-in player.
  Future<List<FavoriteWordDto>> favorites() async {
    final list = await _get('/users/me/favorites') as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(FavoriteWordDto.fromJson)
        .toList();
  }

  /// Bookmarks a word into the signed-in player's personal dictionary.
  Future<FavoriteWordDto> bookmarkFavorite(
    String word, {
    String ipa = '',
    String meaning = '',
  }) async {
    return FavoriteWordDto.fromJson(
      await _post('/users/me/favorites', {
        'word': word,
        'ipa': ipa,
        'meaning': meaning,
      }) as Map<String, dynamic>,
    );
  }

  /// Removes a word from the signed-in player's favorite bookmarks.
  Future<void> removeFavorite(String word) async {
    final clean = Uri.encodeComponent(word.trim().toLowerCase());
    await _delete('/users/me/favorites/$clean');
  }

  /// The topics the bot picker offers. Fixed for the life of a server build,
  /// so it is fetched once when the picker is opened rather than watched.
  Future<List<WordThemeDto>> wordThemes() async {
    final list = await _get('/themes') as List;
    return list.map((e) => WordThemeDto.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ---------------------------------------------------------- tournaments

  /// The lobby's spectator discovery card: every tournament being played
  /// right now, open to look at whether or not this player is in one.
  Future<List<TournamentSummary>> activeTournaments() async {
    final list = await _get('/tournaments/active') as List;
    return list.map((e) => TournamentSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// The browse screen's paginated list of every tournament worth discovering
  /// — see `TournamentService#browse` on the server for what it skips.
  Future<List<TournamentSummary>> listTournaments({int page = 0, int size = 20}) async {
    final list = await _get('/tournaments', {'page': page, 'size': size}) as List;
    return list.map((e) => TournamentSummary.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// A stranger's own way into a public or global tournament that's still
  /// open — idempotent if already joined.
  Future<TournamentSummary> joinTournament(int tournamentId) async =>
      TournamentSummary.fromJson(await _post('/tournaments/$tournamentId/join') as Map<String, dynamic>);

  /// The whole bracket. A public or a Global one is readable by any signed-in
  /// player; for a private one, anybody who is not invited to it gets the
  /// `tournament_not_found` of an id that does not exist.
  Future<TournamentDetail> tournamentDetail(int id) async =>
      TournamentDetail.fromJson(await _get('/tournaments/$id') as Map<String, dynamic>);

  Future<void> acceptTournamentInvite(int tournamentId) => _post('/tournaments/$tournamentId/accept');

  Future<void> declineTournamentInvite(int tournamentId) => _post('/tournaments/$tournamentId/decline');

  /// The friends screen's "Turnir tashkil qilish": any signed-in player may
  /// organize a tournament of their own, no admin role needed. [isPublic]
  /// lets strangers self-join through [joinTournament] instead of waiting on
  /// an invite — see [TournamentSummary.visibility]. [format] is `'solo'` or
  /// `'team'`, where each of the [size] seats is a pair — see
  /// [TournamentSummary.format].
  Future<TournamentSummary> createTournament(String name, int size, bool isPublic, {String format = 'solo'}) async =>
      TournamentSummary.fromJson(await _post('/tournaments', {
        'name': name,
        'size': size,
        'visibility': isPublic ? 'public' : 'private',
        'format': format,
      }) as Map<String, dynamic>);

  /// Restricted server-side to the organizer's own friends.
  Future<void> inviteToTournament(int tournamentId, int userId) =>
      _post('/tournaments/$tournamentId/invite', {'userId': userId});

  /// The same for a `team` tournament, whose seat takes two — the organizer
  /// has to be a friend of both, and each of them answers for themselves.
  Future<void> inviteTeamToTournament(int tournamentId, int userId, int partnerUserId) =>
      _post('/tournaments/$tournamentId/invite-team', {'userId': userId, 'partnerUserId': partnerUserId});

  /// Takes back the seat [userId] holds, as either half of it: a team's goes
  /// whole. Only before the start, and only for the organizer.
  Future<void> removeFromTournament(int tournamentId, int userId) =>
      _post('/tournaments/$tournamentId/remove', {'userId': userId});

  Future<List<TournamentParticipantView>> tournamentParticipants(int tournamentId) async {
    final list = await _get('/tournaments/$tournamentId/participants') as List;
    return list.map((e) => TournamentParticipantView.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<TournamentSummary> startTournament(int tournamentId) async =>
      TournamentSummary.fromJson(await _post('/tournaments/$tournamentId/start') as Map<String, dynamic>);

  /// Restricted server-side to the tournament's own organizer.
  Future<void> cancelTournament(int tournamentId) => _post('/tournaments/$tournamentId/cancel');

  void close() => _rest.close();
}
