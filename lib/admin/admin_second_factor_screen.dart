import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api_exception.dart';
import '../theme.dart';
import 'admin_api_client.dart';
import 'admin_models.dart';
import 'admin_widgets.dart';

/// What stands between a sign-in and the panel: a code from an authenticator
/// app. The server decides which of three things that is — a code to type, one
/// to set up first, or, where the panel is not open on the server's own machine,
/// how to go and set it up there.
class AdminSecondFactorGate extends StatefulWidget {
  const AdminSecondFactorGate({
    super.key,
    required this.api,
    required this.state,
    required this.who,
    required this.onPass,
    required this.onDone,
    required this.onSignOut,
    required this.onAuthFailure,
    this.ranOut = false,
  });

  final AdminApiClient api;
  final AdminSecondFactorState state;
  final String who;

  /// Told of a pass as soon as there is one, [onDone] once the panel may be
  /// shown: between the two there can be recovery codes to write down.
  final void Function(String pass) onPass;
  final VoidCallback onDone;
  final VoidCallback onSignOut;
  final void Function(ApiException error) onAuthFailure;

  /// The panel is open underneath, and its pass is no longer good.
  final bool ranOut;

  @override
  State<AdminSecondFactorGate> createState() => _AdminSecondFactorGateState();
}

class _AdminSecondFactorGateState extends State<AdminSecondFactorGate> with AdminLoading {
  late AdminSecondFactorState _state = widget.state;

  @override
  void Function(ApiException error) get onAuthFailure => widget.onAuthFailure;

  Future<void> _lookAgain() => guard(() async {
        final state = await widget.api.secondFactor();
        if (mounted) setState(() => _state = state);
      });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: _state.ready ? 380 : 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.phonelink_lock_outlined, size: 36, color: WBColors.amber),
              const SizedBox(height: 12),
              Text(
                'Ikki bosqichli kirish',
                textAlign: TextAlign.center,
                style: WBText.grotesk(size: 22, weight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                widget.who,
                textAlign: TextAlign.center,
                style: WBText.mono(size: 12, color: WBColors.textA(.5)),
              ),
              const SizedBox(height: 20),
              if (_state.ready)
                ..._code()
              else if (_state.here)
                AdminSecondFactorSetUp(
                  api: widget.api,
                  onAuthFailure: widget.onAuthFailure,
                  onPass: widget.onPass,
                  onDone: widget.onDone,
                )
              else
                ..._elsewhere(),
              const SizedBox(height: 20),
              Center(
                child: TextButton.icon(
                  onPressed: widget.onSignOut,
                  icon: const Icon(Icons.logout, size: 16),
                  label: const Text('Chiqish'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _code() => [
        if (widget.ranOut) ...[
          const AdminBanner(
            tone: AdminTone.good,
            message: 'Vaqt tugadi, kod yana kerak. Ochiq turgan sahifa va yozganlaringiz joyida turibdi.',
          ),
          const SizedBox(height: 16),
        ],
        AdminCodeEntry(
          confirmLabel: 'Davom etish',
          recovery: true,
          onAuthFailure: widget.onAuthFailure,
          onCode: (code) async {
            widget.onPass(await widget.api.passFor(code));
            if (mounted) widget.onDone();
          },
        ),
      ];

  List<Widget> _elsewhere() => [
        if (error != null) ...[AdminBanner(message: error!), const SizedBox(height: 16)],
        ..._howToSetUp,
        const SizedBox(height: 16),
        OutlinedButton(onPressed: loading ? null : _lookAgain, child: const Text('Qayta tekshirish')),
      ];
}

/// Said to an administrator who is not at the server.
List<Widget> get _howToSetUp => [
      _paragraph('Kod ilovasi faqat server turgan mashinaning o‘zida ulanadi. Aks holda parolingizni '
          'o‘g‘irlagan odam o‘z telefonini ulab olishi mumkin edi.'),
      const SizedBox(height: 12),
      _paragraph('Server shu kompyuterda bo‘lsa, panelni http://localhost:8080 manziliga ulab oching. '
          'Uzoqda bo‘lsa, avval kompyuteringizda buni ishga tushiring:'),
      const SizedBox(height: 8),
      const AdminCopyBox(text: 'ssh -L 8080:localhost:8080 SERVER'),
      const SizedBox(height: 8),
      _paragraph('Batafsil: backend/README.md, «Ikki bosqichli kirish».'),
    ];

Widget _paragraph(String text) =>
    Text(text, style: WBText.grotesk(size: 13, height: 1.5, color: WBColors.textA(.75)));

Widget _step(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: WBText.grotesk(size: 15, weight: FontWeight.w600)),
    );

ButtonStyle _primary() => FilledButton.styleFrom(
      backgroundColor: WBColors.amber,
      foregroundColor: WBColors.amberInk,
      padding: const EdgeInsets.symmetric(vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    );

// ------------------------------------------------------------------- code

/// The field a code is typed or pasted into. Six digits are sent as soon as all
/// of them are there. What the server refuses is said over the field, which is
/// then empty again for the next one.
class AdminCodeEntry extends StatefulWidget {
  const AdminCodeEntry({
    super.key,
    required this.confirmLabel,
    required this.onCode,
    required this.onAuthFailure,
    this.recovery = false,
  });

  final String confirmLabel;
  final Future<void> Function(String code) onCode;
  final void Function(ApiException error) onAuthFailure;

  /// Whether a recovery code will do as well.
  final bool recovery;

  @override
  State<AdminCodeEntry> createState() => _AdminCodeEntryState();
}

class _AdminCodeEntryState extends State<AdminCodeEntry> with AdminLoading {
  static const _digits = 6;

  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _recovery = false;

  @override
  void Function(ApiException error) get onAuthFailure => widget.onAuthFailure;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _complete => _recovery ? _controller.text.trim().isNotEmpty : _controller.text.length == _digits;

  Future<void> _submit() async {
    if (loading || !_complete) return;
    await guard(() => widget.onCode(_controller.text.trim()));
    if (!mounted || error == null) return;
    _controller.clear();
    _focus.requestFocus();
  }

  void _switch() => setState(() {
        _recovery = !_recovery;
        error = null;
        _controller.clear();
        _focus.requestFocus();
      });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null) ...[AdminBanner(message: error!), const SizedBox(height: 12)],
        Text(
          _recovery ? 'Saqlab qo‘ygan zaxira kodlaringizdan biri:' : 'Kod ilovasidagi 6 ta raqam:',
          style: WBText.grotesk(size: 13, color: WBColors.textA(.75)),
        ),
        const SizedBox(height: 8),
        TextField(
          // Another keyboard needs another field.
          key: ValueKey(_recovery),
          controller: _controller,
          focusNode: _focus,
          autofocus: true,
          readOnly: loading,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          textAlign: TextAlign.center,
          keyboardType: _recovery ? TextInputType.visiblePassword : TextInputType.number,
          autofillHints: _recovery ? null : const [AutofillHints.oneTimeCode],
          inputFormatters: _recovery
              ? null
              // In this order, so that "123 456" can be pasted.
              : [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(_digits)],
          style: _recovery
              ? WBText.mono(size: 16, weight: FontWeight.w600)
              : WBText.mono(size: 26, weight: FontWeight.w600, letterSpacing: 6),
          decoration: adminInput(_recovery ? 'XXXX-XXXX-XXXX-XXXX' : ''),
          onChanged: (_) {
            setState(() {});
            if (!_recovery && _complete) unawaited(_submit());
          },
          onSubmitted: (_) => unawaited(_submit()),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: loading || !_complete ? null : _submit,
          style: _primary(),
          child: loading
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(widget.confirmLabel),
        ),
        if (widget.recovery) ...[
          const SizedBox(height: 4),
          TextButton(
            onPressed: loading ? null : _switch,
            child: Text(_recovery ? 'Ilovadagi kod bilan' : 'Zaxira kod bilan'),
          ),
        ],
      ],
    );
  }
}

/// Something to be taken elsewhere letter by letter, or with the button.
class AdminCopyBox extends StatefulWidget {
  const AdminCopyBox({super.key, required this.text, this.copied, this.size = 12});

  final String text;

  /// What the button copies, where that is not [text] as it is shown.
  final String? copied;
  final double size;

  @override
  State<AdminCopyBox> createState() => _AdminCopyBoxState();
}

class _AdminCopyBoxState extends State<AdminCopyBox> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.copied ?? widget.text));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: BoxDecoration(
          color: WBColors.bgElevated,
          border: Border.all(color: WBColors.cardBorder),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Expanded(
              child: SelectableText(
                widget.text,
                style: WBText.mono(size: widget.size, weight: FontWeight.w600, height: 1.6),
              ),
            ),
            IconButton(
              onPressed: _copy,
              icon: Icon(_copied ? Icons.check : Icons.copy, size: 16),
              color: _copied ? WBColors.green : WBColors.textA(.6),
              tooltip: _copied ? 'Nusxa olindi' : 'Nusxa olish',
            ),
          ],
        ),
      );
}

// ----------------------------------------------------------------- set-up

enum _SetUpStep { proof, app, recoveryCodes }

/// Connecting an authenticator app: its secret, a first code of it, and the
/// recovery codes that come with it. Where it takes the place of another one,
/// a code of that comes first.
class AdminSecondFactorSetUp extends StatefulWidget {
  const AdminSecondFactorSetUp({
    super.key,
    required this.api,
    required this.onAuthFailure,
    required this.onPass,
    required this.onDone,
    this.onCancel,
    this.replacing = false,
  });

  final AdminApiClient api;
  final void Function(ApiException error) onAuthFailure;
  final void Function(String pass) onPass;
  final VoidCallback onDone;

  /// Offered until the new app is the one in use. There is nothing to go back to after that.
  final VoidCallback? onCancel;
  final bool replacing;

  @override
  State<AdminSecondFactorSetUp> createState() => _AdminSecondFactorSetUpState();
}

class _AdminSecondFactorSetUpState extends State<AdminSecondFactorSetUp> with AdminLoading {
  late _SetUpStep _at = widget.replacing ? _SetUpStep.proof : _SetUpStep.app;
  ({String secret, String link})? _app;
  List<String> _recoveryCodes = const [];

  /// Said over a new secret that has taken the place of one shown too long ago.
  bool _late = false;

  @override
  void Function(ApiException error) get onAuthFailure => widget.onAuthFailure;

  @override
  void initState() {
    super.initState();
    if (!widget.replacing) unawaited(_begin());
  }

  Future<void> _begin() => guard(() async {
        final app = await widget.api.beginSecondFactor();
        if (mounted) setState(() => _app = app);
      });

  Future<void> _prove(String code) async {
    final app = await widget.api.beginSecondFactor(code: code);
    if (!mounted) return;
    setState(() {
      _app = app;
      _at = _SetUpStep.app;
    });
  }

  Future<void> _confirm(String code) async {
    try {
      final confirmed = await widget.api.confirmSecondFactor(code);
      widget.onPass(confirmed.pass);
      if (!mounted) return;
      setState(() {
        _recoveryCodes = confirmed.recoveryCodes;
        _at = _SetUpStep.recoveryCodes;
      });
    } on ApiException catch (e) {
      if (e.code != 'second_factor_no_set_up' || !mounted) rethrow;
      setState(() {
        _app = null;
        _late = true;
        if (widget.replacing) _at = _SetUpStep.proof;
      });
      if (!widget.replacing) unawaited(_begin());
    }
  }

  @override
  Widget build(BuildContext context) => switch (_at) {
        _SetUpStep.proof => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_late) ..._lateNotice,
              AdminCodeEntry(
                key: const ValueKey(_SetUpStep.proof),
                confirmLabel: 'Davom etish',
                recovery: true,
                onAuthFailure: widget.onAuthFailure,
                onCode: _prove,
              ),
              ..._cancel,
            ],
          ),
        _SetUpStep.app => _appStep(),
        _SetUpStep.recoveryCodes => AdminRecoveryCodes(codes: _recoveryCodes, onDone: widget.onDone),
      };

  List<Widget> get _cancel => [
        if (widget.onCancel != null) TextButton(onPressed: widget.onCancel, child: const Text('Bekor qilish')),
      ];

  List<Widget> get _lateNotice => [
        const AdminBanner(message: 'Sozlash vaqti o‘tdi. Ilovaga qo‘shgan kalitingizni o‘chirib, boshidan boshlang.'),
        const SizedBox(height: 16),
      ];

  Widget _appStep() {
    final app = _app;
    if (app == null) {
      return error == null
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          : AdminErrorBox(message: error!, onRetry: _begin);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_late) ..._lateNotice,
        _step('1. Kalitni kod ilovasiga kiriting'),
        _paragraph('Telefonda Google Authenticator yoki shunga o‘xshash ilovani oching: «+», so‘ng «Enter a setup '
            'key». Hisob nomiga Word Battle deb yozing, kalitga esa buni:'),
        const SizedBox(height: 8),
        AdminCopyBox(text: app.secret, copied: app.secret.replaceAll(' ', ''), size: 16),
        const SizedBox(height: 12),
        _paragraph('Ilova shu qurilmaning o‘zida bo‘lsa, havola ham yetadi:'),
        const SizedBox(height: 8),
        AdminCopyBox(text: app.link, size: 11),
        const SizedBox(height: 8),
        _paragraph('Kalit boshqa ko‘rsatilmaydi. Uni hech kimga yubormang.'),
        const SizedBox(height: 20),
        _step('2. Ilova ko‘rsatgan kodni kiriting'),
        AdminCodeEntry(
          key: ValueKey(app.secret),
          confirmLabel: 'Tasdiqlash',
          onAuthFailure: widget.onAuthFailure,
          onCode: _confirm,
        ),
        ..._cancel,
      ],
    );
  }
}

/// The recovery codes, the only time they are there to be seen. The way on is
/// shut until somebody has said that they have them.
class AdminRecoveryCodes extends StatefulWidget {
  const AdminRecoveryCodes({super.key, required this.codes, required this.onDone});

  final List<String> codes;
  final VoidCallback onDone;

  @override
  State<AdminRecoveryCodes> createState() => _AdminRecoveryCodesState();
}

class _AdminRecoveryCodesState extends State<AdminRecoveryCodes> {
  bool _written = false;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _step('Zaxira kodlarni yozib oling'),
          _paragraph('Telefon yo‘qolsa, ularning har biri bilan bir marta kirasiz. Kodlar boshqa ko‘rsatilmaydi: '
              'qog‘ozga yozing yoki parol menejeriga saqlang, telefonning o‘zida qoldirmang.'),
          const SizedBox(height: 8),
          AdminCopyBox(text: widget.codes.join('\n'), size: 15),
          const SizedBox(height: 8),
          // Of its own, to be drawn on inside a card.
          Material(
            type: MaterialType.transparency,
            child: CheckboxListTile(
              value: _written,
              onChanged: (value) => setState(() => _written = value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              activeColor: WBColors.amber,
              checkColor: WBColors.amberInk,
              title: Text('Yozib oldim', style: WBText.grotesk(size: 14)),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _written ? widget.onDone : null,
            style: _primary(),
            child: const Text('Davom etish'),
          ),
        ],
      );
}

// ------------------------------------------------------------- in the panel

enum _Changing { nothing, recoveryCodes, app }

/// The panel's own page about it: how many recovery codes are left, new ones,
/// and another app in the place of the one there is.
class AdminSecondFactorScreen extends StatefulWidget {
  const AdminSecondFactorScreen({
    super.key,
    required this.api,
    required this.onAuthFailure,
    required this.onPass,
  });

  final AdminApiClient api;
  final void Function(ApiException error) onAuthFailure;
  final void Function(String pass) onPass;

  @override
  State<AdminSecondFactorScreen> createState() => _AdminSecondFactorScreenState();
}

class _AdminSecondFactorScreenState extends State<AdminSecondFactorScreen> with AdminLoading {
  AdminSecondFactorState? _state;
  _Changing _changing = _Changing.nothing;

  /// Just made, and not yet said to be written down.
  List<String>? _fresh;
  String? _notice;

  @override
  void Function(ApiException error) get onAuthFailure => widget.onAuthFailure;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() => guard(() async {
        final state = await widget.api.secondFactor();
        if (mounted) setState(() => _state = state);
      });

  void _change(_Changing what) => setState(() {
        _changing = what;
        _notice = null;
      });

  Future<void> _renew(String code) async {
    final codes = await widget.api.renewRecoveryCodes(code);
    if (mounted) setState(() => _fresh = codes);
  }

  void _done(String notice) {
    setState(() {
      _changing = _Changing.nothing;
      _fresh = null;
      _notice = notice;
    });
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Column(
      children: [
        AdminToolbar(title: 'Ikki bosqichli kirish', busy: loading, onRefresh: _load),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: AdminBanner(
              message: _notice!,
              tone: AdminTone.good,
              onDismiss: () => setState(() => _notice = null),
            ),
          ),
        if (error != null && state != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: AdminBanner(message: error!, onDismiss: () => setState(() => error = null)),
          ),
        Expanded(child: _body(state)),
      ],
    );
  }

  Widget _body(AdminSecondFactorState? state) {
    if (state == null) {
      if (loading) return const Center(child: CircularProgressIndicator());
      if (error != null) return AdminErrorBox(message: error!, onRetry: _load);
      return const AdminEmpty(message: "Ma'lumot yo'q");
    }
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.ready) ...[_recoveryCard(state), const SizedBox(height: 12)],
              _appCard(state),
            ],
          ),
        ),
      ),
    );
  }

  Widget _recoveryCard(AdminSecondFactorState state) {
    final left = state.recoveryCodesLeft;
    final fresh = _fresh;
    return _card('Zaxira kodlar', [
      if (fresh != null)
        AdminRecoveryCodes(codes: fresh, onDone: () => _done('Zaxira kodlar yangilandi, eskilari endi ishlamaydi'))
      else ...[
        Text(
          left == 0 ? 'Birortasi ham qolmagan — hozir yangilang.' : '$left ta ishlatilmagan kod qoldi.',
          style: WBText.grotesk(size: 13, height: 1.5, color: left <= 2 ? WBColors.red : WBColors.textA(.75)),
        ),
        const SizedBox(height: 12),
        if (_changing == _Changing.recoveryCodes) ...[
          AdminCodeEntry(confirmLabel: 'Yangilash', onAuthFailure: widget.onAuthFailure, onCode: _renew),
          TextButton(onPressed: () => _change(_Changing.nothing), child: const Text('Bekor qilish')),
        ] else
          _open('Yangilarini olish', _Changing.recoveryCodes),
      ],
    ]);
  }

  Widget _appCard(AdminSecondFactorState state) => _card('Kod ilovasi', [
        _paragraph(state.ready
            ? 'Ulangan. Telefonni almashtirsangiz, yangisidagi ilovani shu yerda ulang: eskisi va zaxira kodlar '
                'ishlamay qoladi.'
            : 'Hali ulanmagan.'),
        const SizedBox(height: 12),
        if (!state.here)
          ..._howToSetUp
        else if (_changing == _Changing.app) ...[
          AdminSecondFactorSetUp(
            api: widget.api,
            onAuthFailure: widget.onAuthFailure,
            onPass: widget.onPass,
            onDone: () => _done('Kod ilovasi ulandi'),
            onCancel: () => _change(_Changing.nothing),
            replacing: state.ready,
          ),
        ] else
          _open(state.ready ? 'Ilovani almashtirish' : 'Ilovani ulash', _Changing.app),
      ]);

  Widget _open(String label, _Changing what) => Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: _fresh != null ? null : () => _change(what),
          child: Text(label),
        ),
      );

  Widget _card(String title, List<Widget> children) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: WBColors.cardFill,
          border: Border.all(color: WBColors.cardBorder),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: WBText.grotesk(size: 15, weight: FontWeight.w600)),
            const SizedBox(height: 6),
            ...children,
          ],
        ),
      );
}
