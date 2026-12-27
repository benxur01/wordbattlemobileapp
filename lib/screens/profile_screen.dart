import 'dart:async';

import 'package:flutter/material.dart';
import '../theme.dart';
import '../api/models.dart';
import '../audio/sound_effects.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/change_password_card.dart';
import '../widgets/password_field.dart';
import '../widgets/primary_button.dart';
import '../widgets/profile_skeleton.dart';
import '../widgets/provisional_badge.dart';
import '../widgets/sound_settings_card.dart';
import '../widgets/streak_milestone_tracker.dart';
import '../widgets/tab_scaffold.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_controls.dart';
import '../widgets/wb_tiles.dart';

/// The player's own profile, entirely server-driven: stats, the 30-day rating
/// chart and which badges are unlocked.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.profile,
    required this.onHome,
    required this.onFriends,
    required this.onBoard,
    required this.friendRequestCount,
    required this.onHistory,
    required this.onBlockedUsers,
    required this.onPrivacyPolicy,
    required this.onTerms,
    this.favoritesCount = 0,
    this.onFavorites,
    this.passwordResetAvailable = false,
    this.recoveryEmailVerified = false,
    this.recoveryEmailMasked,
    this.recoveryEmailPending,
    this.recoveryEmailResendAfterSeconds = 0,
    this.onChangePassword,
    this.onRequestRecoveryEmail,
    this.onVerifyRecoveryEmail,
    required this.onLogout,
    required this.onDeleteAccount,
    this.busy = false,
    this.previousTab,
  });

  /// Null while the request is in flight.
  final ProfileDto? profile;
  final VoidCallback onHome;
  final VoidCallback onFriends;
  final VoidCallback onBoard;
  final int friendRequestCount;

  /// Opens the finished-battles list. The numbers above it are totals; this is
  /// where they come from.
  final VoidCallback onHistory;

  /// Opens the list of players this account has blocked — the one place a
  /// block is taken back.
  final VoidCallback onBlockedUsers;

  /// Open the server's `/privacy` and `/terms` pages in the phone's browser.
  final VoidCallback onPrivacyPolicy;
  final VoidCallback onTerms;

  /// Personal bookmarked dictionary word count and sheet opener.
  final int favoritesCount;
  final VoidCallback? onFavorites;

  /// Whether the account has a password at all, which is what the server means
  /// by it: one opened with Google has none to reset, or to change.
  final bool passwordResetAvailable;
  final bool recoveryEmailVerified;
  final String? recoveryEmailMasked;
  final String? recoveryEmailPending;
  final int recoveryEmailResendAfterSeconds;
  final Future<PasswordChange> Function(String current, String fresh)? onChangePassword;

  /// Whether the code was sent, and what was wrong with the password if that is
  /// why it was not.
  final Future<({bool sent, String? passwordProblem})> Function(String email, String currentPassword)?
      onRequestRecoveryEmail;
  final Future<bool> Function(String code)? onVerifyRecoveryEmail;

  /// Signs out on this device; the account itself stays.
  final VoidCallback onLogout;

  /// Deletes the account for good. Confirmed here before it is called.
  final VoidCallback onDeleteAccount;

  /// True while a sign-out or deletion is in flight.
  final bool busy;

  /// Which tab the previous screen highlighted, so the bar can animate.
  final WBTab? previousTab;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  /// Deleting an account cannot be undone, so the button asks once more in
  /// place rather than acting on the first tap. Inline instead of a dialog:
  /// the whole UI is a scaled fixed-width canvas, and a system dialog would
  /// land outside it at a different size.
  bool _confirmingDelete = false;
  bool _editingRecoveryEmail = false;
  String _recoveryEmail = '';
  String _recoveryCode = '';
  late final TextEditingController _recoveryEmailController = TextEditingController(
    text: widget.recoveryEmailPending ?? '',
  );
  late final TextEditingController _recoveryCodeController = TextEditingController();
  final TextEditingController _recoveryPasswordController = TextEditingController();
  String? _recoveryPasswordProblem;
  Timer? _recoveryResendTimer;
  DateTime? _recoveryResendDeadline;
  int _recoveryResendSeconds = 0;

  @override
  void initState() {
    super.initState();
    _startRecoveryResendCountdown(widget.recoveryEmailResendAfterSeconds);
  }

  @override
  void dispose() {
    _recoveryResendTimer?.cancel();
    _recoveryEmailController.dispose();
    _recoveryCodeController.dispose();
    _recoveryPasswordController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ProfileScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.recoveryEmailResendAfterSeconds != oldWidget.recoveryEmailResendAfterSeconds) {
      _startRecoveryResendCountdown(widget.recoveryEmailResendAfterSeconds);
    }
    if (widget.recoveryEmailPending != oldWidget.recoveryEmailPending && widget.recoveryEmailPending != null) {
      _recoveryEmail = widget.recoveryEmailPending!;
      _recoveryEmailController.value = TextEditingValue(
        text: _recoveryEmail,
        selection: TextSelection.collapsed(offset: _recoveryEmail.length),
      );
      _recoveryCode = '';
      _recoveryCodeController.clear();
      _editingRecoveryEmail = true;
    }
    // Only when it has come about: folded at every rebuild, the form would be
    // gone from under a player who is changing an address already confirmed, and
    // with it what the server had against their password.
    if (widget.recoveryEmailVerified &&
        widget.recoveryEmailPending == null &&
        !(oldWidget.recoveryEmailVerified && oldWidget.recoveryEmailPending == null)) {
      _startRecoveryResendCountdown(0);
      _editingRecoveryEmail = false;
      _recoveryCode = '';
      _recoveryCodeController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    // The same scaffold with and without the data: the bar does not notice it
    // arrive.
    return TabScaffold(
      body: profile == null ? ProfileSkeletonLoader() : _content(profile),
      // Out of the way of the keyboard: it would stand on top of it, over the
      // recovery email being typed.
      showBar: MediaQuery.viewInsetsOf(context).bottom == 0,
      bar: BottomNav(
        active: WBTab.profile,
        previous: widget.previousTab,
        friendRequestCount: widget.friendRequestCount,
        onHome: widget.onHome,
        onFriends: widget.onFriends,
        onBoard: widget.onBoard,
        onProfile: () {},
      ),
    );
  }

  Widget _content(ProfileDto data) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, BottomNav.height + 18),
      children: [
        _hero(data),
        const SizedBox(height: 12),
        _ratingChart(data.ratingHistory),
        const SizedBox(height: 12),
        // Rows rather than a GridView: that would need a fixed aspect
        // ratio, and any guess at one clips the numbers by a few pixels.
        Row(
          children: [
            Expanded(
              child: _StatCard(
                icon: Icons.bolt_rounded,
                tone: WBTone.blue,
                value: '${data.battles}',
                label: 'jang',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _StatCard(
                icon: Icons.emoji_events_rounded,
                tone: WBTone.green,
                value: '${data.winPercent}%',
                label: 'yutuq',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _StatCard(
                icon: Icons.link_rounded,
                tone: WBTone.purple,
                value: '${data.longestChain}',
                label: 'eng uzun zanjir',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _StatCard(
                icon: Icons.local_fire_department_rounded,
                tone: WBTone.orange,
                value: '${data.streakDays}',
                label: 'kunlik streak',
                onTap: () => StreakMilestoneTracker.show(
                  context,
                  streakDays: data.streakDays,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _historyRow(),
        if (widget.onFavorites != null) ...[
          const SizedBox(height: 10),
          _favoritesRow(),
        ],
        const SizedBox(height: 26),
        Row(
          children: [
            Expanded(child: _SectionTitle('Nishonlar')),
            WBPill(
              label: '${data.badges.where((b) => b.unlocked).length} / ${data.badges.length}',
              tone: WBTone.yellow,
              size: 13,
            ),
          ],
        ),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: badgeAspectRatio,
          // The server says which badges are unlocked; the mark for each
          // one stays a client-side detail keyed by its code.
          children: [for (final badge in data.badges) _Badge(badge)],
        ),
        const SizedBox(height: 26),
        _appearanceSection(),
        const SizedBox(height: 26),
        _privacySection(),
        if (widget.passwordResetAvailable) ...[
          const SizedBox(height: 26),
          _recoveryEmailSection(),
        ],
        const SizedBox(height: 26),
        _accountSection(),
      ],
    );
  }

  /// Who the player is and what they are worth, on the one solid card.
  Widget _hero(ProfileDto data) {
    final user = data.user;
    final tone = WBTone.blue;
    final delta = data.weeklyDelta;
    // On the plate's own white, whichever palette is behind it.
    final trend = delta >= 0 ? WBTone.green : WBTone.red;

    return WBCard(
      tone: tone,
      solid: true,
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              WBTile(
                tone: WBTone.yellow,
                size: 68,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    user.initial,
                    style: WBText.grotesk(
                      size: 32,
                      weight: FontWeight.w700,
                      color: WBTone.yellow.ink,
                      height: 1,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WBText.title(size: 26, color: tone.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        '${data.battles} jang',
                        if (user.city != null) user.city!,
                        '№${data.globalRank}',
                      ].where((part) => part.isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WBText.grotesk(size: 15, weight: FontWeight.w600, color: tone.ink),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 8, 14, 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
            child: Row(
              children: [
                Text(
                  '${user.rating}',
                  style: WBText.mono(size: 33, weight: FontWeight.w700, color: tone.onWhite, height: 1.2),
                ),
                if (user.provisional) ...[
                  const SizedBox(width: 8),
                  ProvisionalBadge(size: 14),
                ],
                const SizedBox(width: 10),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        children: [
                          Icon(
                            delta >= 0 ? Icons.trending_up_rounded : Icons.trending_down_rounded,
                            size: 22,
                            color: trend.onWhite,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${delta >= 0 ? '+' : ''}$delta hafta',
                            style: WBText.grotesk(size: 16, weight: FontWeight.w700, color: trend.onWhite),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ratingChart(List<RatingPoint> history) {
    final day = WBText.grotesk(size: 13, weight: FontWeight.w500, color: WBColors.textA(.68));
    return WBCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 13),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  "Reyting o'sishi",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 17, weight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 10),
              WBPill(label: '30 KUN', tone: WBTone.blue),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 108,
            width: double.infinity,
            child: history.length < 2
                ? Center(
                    child: Text(
                      "Bir nechta jangdan keyin grafik paydo bo'ladi",
                      textAlign: TextAlign.center,
                      style: WBText.grotesk(size: 14.5, color: WBColors.textA(.68)),
                    ),
                  )
                : CustomPaint(painter: _RatingChartPainter(history, line: WBTone.blue.fill, grid: WBColors.border)),
          ),
          if (history.length >= 2) ...[
            const SizedBox(height: 7),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_dayLabel(history.first.at), style: day),
                Text(_dayLabel(history.last.at), style: day),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// The way into the finished-battles list. It sits under the stat cards
  /// because those are the totals it details, and above the badges, which are
  /// about what is still ahead.
  Widget _historyRow() => _LinkCard(
        icon: Icons.history_rounded,
        tone: WBTone.indigo,
        title: 'Janglar tarixi',
        subtitle: "oxirgi janglar va reyting o'zgarishi",
        onTap: widget.onHistory,
      );

  /// Opens the words the player has put a heart on.
  Widget _favoritesRow() {
    final count = widget.favoritesCount;
    return _LinkCard(
      icon: Icons.favorite_rounded,
      tone: WBTone.rose,
      title: "Sevimli so'zlar",
      subtitle: count == 0 ? "shaxsiy lug'at hali bo'sh" : '$count ta saqlangan so\'z',
      onTap: widget.onFavorites,
    );
  }

  /// Dark, light, or whatever the phone itself is set to. The choice is the
  /// player's own and is kept on the device, so it is read from and written to
  /// [WBTheme] here rather than travelling through AppRoot the way everything
  /// the server owns does.
  Widget _appearanceSection() {
    WBSegment option(String label, WBThemeMode mode) => WBSegment(
          label: label,
          active: WBTheme.mode == mode,
          onTap: () {
            SoundEffects.instance.playTap();
            WBTheme.select(mode);
          },
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle("Ko'rinish va Ovoz"),
        const SizedBox(height: 12),
        WBSegmentedBar(
          children: [
            option('Tizim', WBThemeMode.system),
            option("Yorug'", WBThemeMode.light),
            option('Tungi', WBThemeMode.dark),
          ],
        ),
        const SizedBox(height: 10),
        // ignore: prefer_const_constructors
        SoundSettingsCard(),
      ],
    );
  }

  /// The blocked-players list, and the two documents both stores insist a
  /// player can reach from inside the app. The documents are the server's own
  /// pages, which is why their rows point out of the app rather than onward.
  Widget _privacySection() {
    final divider = Container(height: 2, color: WBColors.border);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle('Maxfiylik'),
        const SizedBox(height: 12),
        WBCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _LinkRow(
                icon: Icons.block_rounded,
                tone: WBTone.red,
                label: "Bloklangan o'yinchilar",
                onTap: widget.onBlockedUsers,
              ),
              divider,
              _LinkRow(
                icon: Icons.shield_rounded,
                tone: WBTone.teal,
                label: 'Maxfiylik siyosati',
                onTap: widget.onPrivacyPolicy,
                external: true,
              ),
              divider,
              _LinkRow(
                icon: Icons.description_rounded,
                tone: WBTone.blue,
                label: 'Foydalanish shartlari',
                onTap: widget.onTerms,
                external: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _recoveryEmailSection() {
    final pendingEmail = widget.recoveryEmailPending;
    final hasPending = pendingEmail != null && pendingEmail.isNotEmpty;
    final showForm = !widget.recoveryEmailVerified || hasPending || _editingRecoveryEmail;
    final verified = WBTone.green.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle('Parolni tiklash'),
        const SizedBox(height: 12),
        WBCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.recoveryEmailVerified)
                Row(
                  children: [
                    Icon(Icons.verified_rounded, size: 22, color: verified),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Tasdiqlangan: ${widget.recoveryEmailMasked ?? 'email'}',
                        style: WBText.grotesk(size: 15, weight: FontWeight.w700, color: verified),
                      ),
                    ),
                  ],
                )
              else
                Text(
                  'Parolni tiklash uchun emailni tasdiqlang.',
                  style: WBText.grotesk(size: 15, color: WBColors.textA(.76)),
                ),
              if (hasPending) ...[
                const SizedBox(height: 8),
                Text(
                  'Tasdiqlash kutilmoqda: $pendingEmail',
                  style: WBText.grotesk(size: 14, color: WBColors.textA(.72)),
                ),
              ],
              if (showForm) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: _recoveryEmailController,
                  enabled: !widget.busy,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  maxLength: 320,
                  onChanged: (value) => setState(() => _recoveryEmail = value),
                  decoration: formFieldLook('Tiklash emaili'),
                  style: WBText.grotesk(size: 16, weight: FontWeight.w600),
                ),
                if (hasPending) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _recoveryCodeController,
                    enabled: !widget.busy,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    maxLength: 8,
                    onChanged: (value) => _recoveryCode = value,
                    decoration: formFieldLook('Emaildagi 8 xonali kod'),
                    style: WBText.mono(size: 18, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  WBButton(
                    label: widget.busy ? 'Tekshirilmoqda…' : 'Emailni tasdiqlash',
                    onTap: widget.busy || _recoveryCode.trim().length != 8 ? null : _verifyRecoveryEmail,
                    tone: WBTone.green,
                    height: 50,
                    fontSize: 15.5,
                  ),
                  const SizedBox(height: 18),
                  _recoveryPasswordField(),
                  const SizedBox(height: 12),
                  WBButton.quiet(
                    label: widget.busy
                        ? 'Yuborilmoqda…'
                        : _recoveryResendSeconds > 0
                            ? 'Yangi kod ${_recoveryResendSeconds}s dan keyin'
                            : 'Kodni qayta yuborish',
                    onTap: _canSendRecoveryEmail ? _sendRecoveryEmail : null,
                    height: 50,
                    fontSize: 15.5,
                  ),
                ] else ...[
                  const SizedBox(height: 12),
                  _recoveryPasswordField(),
                  const SizedBox(height: 12),
                  WBButton(
                    label: widget.busy ? 'Yuborilmoqda…' : 'Tasdiqlash kodini yuborish',
                    onTap: _canSendRecoveryEmail ? _sendRecoveryEmail : null,
                    tone: WBTone.green,
                    height: 50,
                    fontSize: 15.5,
                  ),
                ],
              ] else ...[
                const SizedBox(height: 14),
                WBButton.quiet(
                  label: 'Emailni almashtirish',
                  onTap: widget.busy ? null : () => setState(() => _editingRecoveryEmail = true),
                  height: 50,
                  fontSize: 15.5,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Asked for each time a code is sent, and not kept: the phone may have been
  /// put down unlocked since, and whoever sets this address has the account.
  Widget _recoveryPasswordField() => PasswordField(
        controller: _recoveryPasswordController,
        label: 'Joriy parol',
        enabled: !widget.busy,
        problem: _recoveryPasswordProblem,
        onChanged: (_) => setState(() => _recoveryPasswordProblem = null),
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _sendRecoveryEmail(),
      );

  bool get _canSendRecoveryEmail =>
      !widget.busy &&
      _validRecoveryEmail &&
      _recoveryPasswordController.text.isNotEmpty &&
      // The pause is between two codes, and the button says how long it is.
      (_recoveryResendSeconds == 0 || (widget.recoveryEmailPending ?? '').isEmpty);

  bool get _validRecoveryEmail =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_recoveryEmailController.text.trim());

  void _startRecoveryResendCountdown(int seconds) {
    _recoveryResendTimer?.cancel();
    _recoveryResendSeconds = seconds.clamp(0, 60).toInt();
    if (_recoveryResendSeconds == 0) {
      _recoveryResendDeadline = null;
      return;
    }
    _recoveryResendDeadline = DateTime.now().add(Duration(seconds: _recoveryResendSeconds));
    _recoveryResendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final left = _recoveryResendDeadline!.difference(DateTime.now()).inSeconds;
      setState(() => _recoveryResendSeconds = left.clamp(0, 60).toInt());
      if (_recoveryResendSeconds == 0) timer.cancel();
    });
  }

  Future<void> _sendRecoveryEmail() async {
    final request = widget.onRequestRecoveryEmail;
    if (request == null || !_canSendRecoveryEmail) return;
    final (:sent, :passwordProblem) =
        await request(_recoveryEmailController.text.trim(), _recoveryPasswordController.text);
    if (!mounted) return;
    setState(() => _recoveryPasswordProblem = passwordProblem);
    if (sent) {
      setState(() {
        _recoveryPasswordController.clear();
        _recoveryEmail = _recoveryEmailController.text.trim();
        _recoveryCode = '';
        _recoveryCodeController.clear();
        _editingRecoveryEmail = true;
      });
    }
  }

  Future<void> _verifyRecoveryEmail() async {
    final verify = widget.onVerifyRecoveryEmail;
    if (verify == null || widget.busy || _recoveryCode.trim().length != 8) return;
    final verified = await verify(_recoveryCode.trim());
    if (mounted && verified) {
      setState(() {
        _recoveryCode = '';
        _recoveryCodeController.clear();
        _editingRecoveryEmail = false;
      });
    }
  }

  /// The password, signing out and deleting the account. The store this ships through
  /// requires the deletion path to be reachable from inside the app, and a
  /// player who wants off a shared phone needs the sign-out either way.
  Widget _accountSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle('Akkaunt'),
        const SizedBox(height: 12),
        if (widget.onChangePassword case final change? when widget.passwordResetAvailable) ...[
          ChangePasswordCard(onChange: change, busy: widget.busy),
          const SizedBox(height: 10),
        ],
        WBButton.quiet(
          label: 'Chiqish',
          onTap: widget.busy ? null : widget.onLogout,
          height: 52,
          fontSize: 16,
        ),
        const SizedBox(height: 10),
        if (!_confirmingDelete)
          WBButton.quiet(
            label: "Akkauntni o'chirish",
            onTap: widget.busy ? null : () => setState(() => _confirmingDelete = true),
            tone: WBTone.red,
            height: 52,
            fontSize: 16,
          )
        else
          WBCard(
            tone: WBTone.red,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  "Akkaunt butunlay o'chiriladi: taxallus, do'stlar, reyting tarixi va "
                  "o'rganilgan so'zlar qaytarilmaydi. Tugagan janglar raqiblaringiz "
                  "tarixida nomsiz bo'lib qoladi.",
                  style: WBText.grotesk(size: 14.5, height: 1.45, color: WBColors.textA(.84)),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: WBButton.quiet(
                        label: 'Bekor qilish',
                        onTap: widget.busy ? null : () => setState(() => _confirmingDelete = false),
                        height: 50,
                        fontSize: 15.5,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: WBButton(
                        label: widget.busy ? "O'chirilmoqda…" : "Ha, o'chirish",
                        onTap: widget.busy ? null : widget.onDeleteAccount,
                        tone: WBTone.red,
                        height: 50,
                        fontSize: 15.5,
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

  static String _dayLabel(DateTime at) {
    const months = [
      'yanvar',
      'fevral',
      'mart',
      'aprel',
      'may',
      'iyun',
      'iyul',
      'avgust',
      'sentabr',
      'oktabr',
      'noyabr',
      'dekabr',
    ];
    return '${at.day} ${months[at.month - 1]}';
  }
}

/// The heading over a group of cards.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: WBText.grotesk(size: 19, weight: FontWeight.w700),
      );
}

/// A card that leads somewhere else: what it opens, and a line about what is
/// in there.
class _LinkCard extends StatelessWidget {
  const _LinkCard({
    required this.icon,
    required this.tone,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final WBTone tone;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return WBCard(
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(13, 12, 10, 12),
      child: Row(
        children: [
          WBIconTile(icon: icon, tone: tone, size: 44),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 16.5, weight: FontWeight.w700),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WBText.grotesk(size: 13.5, color: WBColors.textA(.68)),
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
}

/// One line of the privacy section: a label, and where the tap goes — a
/// chevron for a screen inside the app, an arrow out for a page the phone's
/// browser opens.
class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.tone,
    required this.label,
    required this.onTap,
    this.external = false,
  });

  final IconData icon;
  final WBTone tone;
  final String label;
  final VoidCallback onTap;
  final bool external;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      hoverColor: WBColors.whiteA(.06),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(13, 10, 12, 10),
        child: Row(
          children: [
            WBIconTile(icon: icon, tone: tone, size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WBText.grotesk(size: 15.5, weight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 10),
            Icon(
              external ? Icons.open_in_new_rounded : Icons.chevron_right_rounded,
              size: external ? 19 : 24,
              color: WBColors.textA(.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.tone,
    required this.value,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final WBTone tone;
  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return WBCard(
      tone: tone,
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
      child: Row(
        children: [
          WBIconTile(icon: icon, tone: tone, size: 40),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: WBText.mono(size: 25, weight: FontWeight.w700, color: tone.text, height: 1.15),
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: WBText.grotesk(size: 13.5, weight: FontWeight.w600, color: WBColors.textA(.74)),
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

/// A medal in the colour of what it is given for. One still ahead is grey, with
/// how far along it is underneath.
class _Badge extends StatelessWidget {
  const _Badge(this.badge);

  final BadgeDto badge;

  @override
  Widget build(BuildContext context) {
    final (icon, tone) = switch (badge.code) {
      'first_battle' => (Icons.bolt_rounded, WBTone.blue),
      'rating_1500' => (Icons.star_rounded, WBTone.yellow),
      'streak_7' || 'streak_30' => (Icons.local_fire_department_rounded, WBTone.orange),
      'wins_50' => (Icons.emoji_events_rounded, WBTone.green),
      'friend_top' => (Icons.groups_rounded, WBTone.rose),
      'chain_20' => (Icons.link_rounded, WBTone.purple),
      'words_1000' => (Icons.menu_book_rounded, WBTone.teal),
      _ => (Icons.workspace_premium_rounded, WBTone.indigo),
    };
    final unlocked = badge.unlocked;

    return WBCard(
      tone: unlocked ? tone : null,
      radius: 16,
      padding: const EdgeInsets.fromLTRB(6, 9, 6, 7),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (unlocked)
            WBIconTile(icon: icon, tone: tone, size: 44)
          else
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: WBColors.bgPressed,
                borderRadius: BorderRadius.circular(13),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 24, color: WBColors.textA(.45)),
            ),
          const SizedBox(height: 6),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                badge.label,
                style: WBText.grotesk(
                  size: 13,
                  weight: FontWeight.w700,
                  color: unlocked ? tone.text : WBColors.textA(.62),
                ),
              ),
            ),
          ),
          if (!unlocked && badge.target > 0) ...[
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: WBProgressBar(value: badge.progress / badge.target, tone: tone, height: 7),
            ),
          ],
        ],
      ),
    );
  }
}

/// The 30-day rating line. Points are spread evenly across the width and
/// scaled to the min/max of the range, so a flat stretch stays readable instead
/// of collapsing onto the baseline.
class _RatingChartPainter extends CustomPainter {
  _RatingChartPainter(this.points, {required this.line, required this.grid});

  final List<RatingPoint> points;
  final Color line;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;

    final ratings = points.map((p) => p.rating).toList();
    final lowest = ratings.reduce((a, b) => a < b ? a : b);
    final highest = ratings.reduce((a, b) => a > b ? a : b);
    // A completely flat line would divide by zero; give it a nominal range.
    final span = (highest - lowest) == 0 ? 40.0 : (highest - lowest).toDouble();
    // Room for the last point's dot, which is wider than the line.
    const dot = 8.0;
    const top = dot;
    final bottom = size.height - dot * 2;
    final right = size.width - dot;

    final scaled = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final x = right * (i / (points.length - 1));
      final normalised = (points[i].rating - lowest) / span;
      scaled.add(Offset(x, bottom - normalised * (bottom - top)));
    }

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 2;
    for (var i = 0; i < 3; i++) {
      final y = top + (bottom - top) * i / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final linePath = Path()..moveTo(scaled.first.dx, scaled.first.dy);
    for (final p in scaled.skip(1)) {
      linePath.lineTo(p.dx, p.dy);
    }
    final fillPath = Path.from(linePath)
      ..lineTo(right, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas
      ..drawPath(fillPath, Paint()..color = line.withValues(alpha: .2))
      ..drawPath(
        linePath,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      )
      ..drawCircle(scaled.last, dot, Paint()..color = line)
      ..drawCircle(scaled.last, dot * .45, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _RatingChartPainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.line != line || oldDelegate.grid != grid;
}
