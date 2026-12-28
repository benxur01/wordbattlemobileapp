import 'package:http/http.dart' as http;

import '../api/api_exception.dart';
import '../api/models.dart';
import '../api/rest_transport.dart';
import 'admin_models.dart';

/// The panel's REST client. Same transport as the game's [ApiClient] — the same
/// bearer header, the same timeout, the same `{code, message}` parsing — over
/// the `/api/admin/**` routes, which are closed to every token but an admin's.
///
/// The two codes worth branching on are both here and neither is a normal
/// failure: a `401` means the token is gone and the panel returns to the login
/// screen, and a `403 forbidden` means the account is signed in but is not an
/// admin, which is a screen of its own rather than a banner. See
/// [ApiException.isUnauthorized] and [isForbidden].
///
/// A third never gets out of here while there is somebody to ask: a `403
/// second_factor_required` has [onPassNeeded] get a new pass, and the call is
/// made again — see [_PanelTransport].
class AdminApiClient {
  AdminApiClient({http.Client? httpClient}) : _rest = _PanelTransport(httpClient: httpClient);

  final _PanelTransport _rest;

  /// The JWT sent with every call. Null before login and after logout.
  String? get token => _rest.token;

  set token(String? value) => _rest.token = value;

  /// What the server gave for the last right code. Without it the panel's routes
  /// answer nothing, and with nothing but it neither do they.
  String? get pass => _rest.pass;

  set pass(String? value) => _rest.pass = value;

  /// Asks the administrator for a code, and answers whether there is a new [pass].
  set onPassNeeded(Future<bool> Function()? ask) => _rest.onPassNeeded = ask;

  // ----------------------------------------------------------------- auth

  /// The same public endpoint the game logs in through: the browser gets an
  /// idToken from Google, the server checks it against Google's public keys and
  /// hands back our own token. Nothing here asks for the admin role — that is
  /// [metrics] a moment later, and a `403` from it is what the panel shows the
  /// "no permission" screen for.
  ///
  /// A banned account is refused right here with `403 account_banned`, which is
  /// a message rather than a permission screen.
  Future<({String token, UserDto user, String? deviceToken})> loginWithGoogle(String idToken) async =>
      _signedIn(await _rest.post('/auth/google', {'idToken': idToken}) as Map<String, dynamic>);

  /// Signs an admin in using their nickname and password chosen at registration.
  /// [deviceToken] is what the game's client sends as well — see `DeviceTokens`.
  Future<({String token, UserDto user, String? deviceToken})> loginWithPassword(
      String nickname, String password, {String? deviceToken}) async {
    final json = await _rest.post('/auth/login', {
      'nickname': nickname,
      'password': password,
      'deviceToken': ?deviceToken,
    }) as Map<String, dynamic>;
    return _signedIn(json);
  }

  ({String token, UserDto user, String? deviceToken}) _signedIn(Map<String, dynamic> json) => (
        token: json['token'] as String,
        user: UserDto.fromJson(json['user'] as Map<String, dynamic>),
        deviceToken: json['deviceToken'] as String?,
      );

  /// Signs out on the server, revoking the token across all devices, and answers
  /// with the device token to keep in place of [deviceToken].
  Future<String?> logout({String? deviceToken}) async {
    final json = await _rest.post('/auth/logout', deviceToken == null ? null : {'deviceToken': deviceToken});
    return json is Map ? json['deviceToken'] as String? : null;
  }

  /// Who the token belongs to, for the name in the panel's header.
  Future<UserDto> me() async => UserDto.fromJson(await _rest.get('/users/me') as Map<String, dynamic>);

  /// The same player-facing search the friends screen uses — an admin's token
  /// is a perfectly ordinary one everywhere outside `/api/admin/**`, so this is
  /// the one endpoint the panel calls without that prefix.
  Future<List<UserDto>> searchUsers(String query) async {
    final list = await _rest.get('/users/search', {'q': query}) as List;
    return list.map((e) => UserDto.fromJson(e as Map<String, dynamic>)).toList();
  }

  // -------------------------------------------------------- second factor

  Future<AdminSecondFactorState> secondFactor() async =>
      AdminSecondFactorState.fromJson(await _rest.get('/admin/second-factor') as Map<String, dynamic>);

  /// A pass for [code], from the authenticator app or one of the recovery codes.
  Future<String> passFor(String code) async =>
      (await _rest.post('/admin/second-factor/pass', {'code': code}) as Map<String, dynamic>)['pass'] as String;

  /// A new secret for an authenticator app, which counts for nothing until
  /// [confirmSecondFactor]. [code] is needed where there is one to replace.
  Future<({String secret, String link})> beginSecondFactor({String? code}) async {
    final json = await _rest.post('/admin/second-factor/set-up', {'code': ?code}) as Map<String, dynamic>;
    return (secret: json['secret'] as String, link: json['link'] as String);
  }

  /// The first code of the new app. The recovery codes are not shown again.
  Future<({String pass, List<String> recoveryCodes})> confirmSecondFactor(String code) async {
    final json = await _rest.post('/admin/second-factor/confirm', {'code': code}) as Map<String, dynamic>;
    return (pass: json['pass'] as String, recoveryCodes: _codes(json));
  }

  /// New recovery codes for a [code] from the app; those from before stop working.
  Future<List<String>> renewRecoveryCodes(String code) async =>
      _codes(await _rest.post('/admin/second-factor/recovery-codes', {'code': code}) as Map<String, dynamic>);

  static List<String> _codes(Map<String, dynamic> json) => (json['recoveryCodes'] as List).cast<String>();

  // ---------------------------------------------------------------- users

  Future<AdminPage<AdminUserRow>> users({String query = '', int page = 0, int size = 20}) async {
    final json = await _rest.get('/admin/users', {
      if (query.trim().isNotEmpty) 'q': query.trim(),
      'page': page,
      'size': size,
    }) as Map<String, dynamic>;
    return AdminPage.fromJson(json, AdminUserRow.fromJson);
  }

  Future<AdminUserDetail> user(int id) async =>
      AdminUserDetail.fromJson(await _rest.get('/admin/users/$id') as Map<String, dynamic>);

  /// Takes the account away: the player is dropped from any duel and socket
  /// they hold and every token they have stops working. Idempotent on the
  /// server, so a double-tap cannot move the timestamp recording when they
  /// actually lost it.
  Future<AdminUserRow> ban(int id, {String? reason}) async {
    final trimmed = reason?.trim();
    final json = await _rest.post(
      '/admin/users/$id/ban',
      {'reason': trimmed == null || trimmed.isEmpty ? null : trimmed},
    ) as Map<String, dynamic>;
    return AdminUserRow.fromJson(json);
  }

  Future<AdminUserRow> unban(int id) async =>
      AdminUserRow.fromJson(await _rest.post('/admin/users/$id/unban') as Map<String, dynamic>);

  /// Held to the same rules as the onboarding field, because the server runs it
  /// through the same code: `400 nickname_invalid` and `409 nickname_taken` are
  /// both possible and both worth showing as they are.
  Future<AdminUserRow> rename(int id, String nickname) async =>
      AdminUserRow.fromJson(await _rest.put('/admin/users/$id/nickname', {'nickname': nickname}) as Map<String, dynamic>);

  /// Deletes the account for good, as its player would from the app — for one
  /// who asked by email. [reason] stays in the audit log after the account is
  /// gone, and the server refuses one that says whose it was. A second call is
  /// refused as well, with `409 already_deleted`.
  Future<void> deleteUser(int id, String reason) => _rest.delete('/admin/users/$id', {'reason': reason.trim()});

  // -------------------------------------------------------------- matches

  Future<AdminPage<AdminMatchRow>> matches({int page = 0, int size = 20}) async {
    final json = await _rest.get('/admin/matches', {'page': page, 'size': size}) as Map<String, dynamic>;
    return AdminPage.fromJson(json, AdminMatchRow.fromJson);
  }

  // ----------------------------------------------------------- tournaments

  /// [format] is `solo` — one player per seat — or `team`, where [size] counts
  /// pairs rather than players.
  Future<AdminTournamentRow> createTournament(String name, int size, String format) async =>
      AdminTournamentRow.fromJson(
          await _rest.post('/admin/tournaments', {'name': name, 'size': size, 'format': format})
              as Map<String, dynamic>);

  Future<AdminPage<AdminTournamentRow>> tournaments({int page = 0, int size = 20}) async {
    final json = await _rest.get('/admin/tournaments', {'page': page, 'size': size}) as Map<String, dynamic>;
    return AdminPage.fromJson(json, AdminTournamentRow.fromJson);
  }

  Future<AdminTournamentDetail> tournament(int id) async =>
      AdminTournamentDetail.fromJson(await _rest.get('/admin/tournaments/$id') as Map<String, dynamic>);

  Future<void> inviteToTournament(int tournamentId, int userId) =>
      _rest.post('/admin/tournaments/$tournamentId/invite', {'userId': userId});

  /// One whole seat of a team tournament: [userId] is the pair's primary
  /// member — the id the bracket seeds and advances it by — and both of them
  /// answer the invite for themselves.
  Future<void> inviteTeamToTournament(int tournamentId, int userId, int partnerUserId) =>
      _rest.post('/admin/tournaments/$tournamentId/invite-team', {
        'userId': userId,
        'partnerUserId': partnerUserId,
      });

  /// Takes back the seat [userId] holds, whole: a team's other half goes too.
  Future<void> removeFromTournament(int tournamentId, int userId) =>
      _rest.post('/admin/tournaments/$tournamentId/remove', {'userId': userId});

  Future<AdminTournamentRow> startTournament(int tournamentId) async =>
      AdminTournamentRow.fromJson(await _rest.post('/admin/tournaments/$tournamentId/start') as Map<String, dynamic>);

  Future<AdminTournamentRow> cancelTournament(int tournamentId) async =>
      AdminTournamentRow.fromJson(await _rest.post('/admin/tournaments/$tournamentId/cancel') as Map<String, dynamic>);

  // -------------------------------------------------------------- reports

  /// Players' reports about each other, newest first. [status] is `open` —
  /// the queue — or `resolved`.
  Future<AdminPage<AdminReportRow>> reports({String status = 'open', int page = 0, int size = 20}) async {
    final json =
        await _rest.get('/admin/reports', {'status': status, 'page': page, 'size': size}) as Map<String, dynamic>;
    return AdminPage.fromJson(json, AdminReportRow.fromJson);
  }

  /// Closes a report. Idempotent on the server, which writes the audit row
  /// only for the call that actually closed it.
  Future<AdminReportRow> resolveReport(int id) async =>
      AdminReportRow.fromJson(await _rest.post('/admin/reports/$id/resolve') as Map<String, dynamic>);

  // ----------------------------------------------------------------- pace

  /// Players whose answers look like a program's, whoever gave the last reason
  /// first. Not in pages: the server lists no more than a hundred.
  Future<AdminPaceList> pace() async =>
      AdminPaceList.fromJson(await _rest.get('/admin/pace') as Map<String, dynamic>);

  /// Marks a player as looked at, which takes them off the list until something
  /// new is noticed. Idempotent, like [resolveReport].
  Future<void> reviewPace(int userId) => _rest.post('/admin/pace/$userId/review');

  // ------------------------------------------------------- metrics, audit

  /// Doubles as the role check: any token can be sent, but only an admin's is
  /// answered. The panel calls it once after login for exactly that reason.
  Future<AdminMetrics> metrics() async =>
      AdminMetrics.fromJson(await _rest.get('/admin/metrics') as Map<String, dynamic>);

  Future<AdminPage<AdminAuditEntry>> auditLog({int page = 0, int size = 50}) async {
    final json = await _rest.get('/admin/audit-log', {'page': page, 'size': size}) as Map<String, dynamic>;
    return AdminPage.fromJson(json, AdminAuditEntry.fromJson);
  }

  void close() => _rest.close();
}

/// [RestTransport] with the pass, which runs out in the middle of whatever the
/// administrator is doing.
///
/// A call that was refused for the lack of it has done nothing on the server, so
/// it is held while they type a code and then made again: the screen that asked
/// gets its answer, a little late, and nothing on it is lost.
class _PanelTransport extends RestTransport {
  _PanelTransport({super.httpClient});

  static const _header = 'X-Admin-Pass';

  Future<bool> Function()? onPassNeeded;

  String? get pass => extraHeaders[_header];

  set pass(String? value) {
    if (value == null) {
      extraHeaders.remove(_header);
    } else {
      extraHeaders[_header] = value;
    }
  }

  @override
  Future<dynamic> send(Future<http.Response> Function() request, {bool repeatable = false}) async {
    final sent = pass;
    try {
      return await super.send(request, repeatable: repeatable);
    } on ApiException catch (e) {
      final ask = onPassNeeded;
      if (!e.needsSecondFactor || ask == null) rethrow;
      // Several calls are refused at once, and one of them has a new one by now.
      if (pass == sent && !await ask()) rethrow;
      return await super.send(request, repeatable: repeatable);
    }
  }
}

/// A signed-in account that may not use the panel. Distinct from
/// [ApiException.isUnauthorized]: the token is perfectly good, so signing in
/// again would only produce the same answer.
extension AdminApiException on ApiException {
  bool get isForbidden => statusCode == 403;

  /// The panel's "no permission" screen is only for the admin routes refusing
  /// the role. `/auth/google` answers `403 account_banned` too, and that one is
  /// a message about the account rather than a verdict on the role. So are those
  /// about the second factor, which nobody but an administrator is told of.
  bool get isRoleRefusal => isForbidden && code != 'account_banned' && !code.startsWith('second_factor');

  /// An administrator, without a pass or with one that has run out.
  bool get needsSecondFactor => code == 'second_factor_required';
}
