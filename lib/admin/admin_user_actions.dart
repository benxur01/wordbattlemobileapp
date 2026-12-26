/// The confirmation each action on an account needs, in one place so the list
/// screen and the detail screen ask the same question in the same words.
///
/// Only the asking lives here. The call itself stays with the screen, which is
/// what owns the row afterwards and the `guard` that turns a refusal —
/// `nickname_taken`, a network that is down — into a line the admin can read.
library;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'admin_models.dart';
import 'admin_widgets.dart';

/// Returns the reason to ban with, `''` for none, or null when the admin backed
/// out. Empty and cancelled are deliberately different answers: the reason is
/// optional, so "" is a real one.
Future<String?> askBanReason(BuildContext context, AdminUserRow user) => adminPrompt(
      context,
      title: 'Akkauntni bloklash',
      message: '${user.label} (#${user.id}) bloklanadi: joriy jangdan va soketdan chiqariladi, '
          'barcha tokenlari darhol o‘chadi va u qayta kira olmaydi.\n\n'
          'Sabab (ixtiyoriy, jurnalga yoziladi):',
      hint: 'Masalan: haqoratli taxallus',
      confirmLabel: 'Bloklash',
      destructive: true,
    );

Future<bool> askUnban(BuildContext context, AdminUserRow user) => adminConfirm(
      context,
      title: 'Blokni olish',
      message: '${user.label} (#${user.id}) akkauntiga qaytadan kirish ochiladi. Davom etilsinmi?',
      confirmLabel: 'Blokni olish',
      destructive: false,
    );

/// Returns the new nickname, or null when the admin backed out. The server
/// holds it to the same rules as the onboarding field, so an invalid or taken
/// name comes back as an error for the screen to show.
Future<String?> askNickname(BuildContext context, AdminUserRow user) => adminPrompt(
      context,
      title: "Taxallusni o'zgartirish",
      message: '${user.label} (#${user.id}) uchun yangi taxallus. '
          'Qoidalar o‘yindagi bilan bir xil, band nom qabul qilinmaydi.',
      hint: 'yangi_taxallus',
      initial: user.nickname ?? '',
      confirmLabel: "O'zgartirish",
      required: true,
    );

/// Returns why the account is to be deleted, or null when the admin backed out.
/// The one action here that nothing takes back, so it is not enough to press a
/// button: the nickname has to be typed as well.
Future<String?> askDeletion(BuildContext context, AdminUserRow user) => showDialog<String>(
      context: context,
      builder: (_) => _DeletionDialog(user: user),
    );

class _DeletionDialog extends StatefulWidget {
  const _DeletionDialog({required this.user});

  final AdminUserRow user;

  @override
  State<_DeletionDialog> createState() => _DeletionDialogState();
}

class _DeletionDialogState extends State<_DeletionDialog> {
  final TextEditingController _reason = TextEditingController();
  final TextEditingController _name = TextEditingController();

  /// What has to be typed. An account that never got as far as a nickname has
  /// nothing but its number.
  String get _expected => widget.user.nickname ?? '${widget.user.id}';

  bool get _ready => _reason.text.trim().isNotEmpty && _name.text.trim() == _expected;

  @override
  void dispose() {
    _reason.dispose();
    _name.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_ready) Navigator.of(context).pop(_reason.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final body = WBText.grotesk(size: 14, color: WBColors.textA(.8));
    return AlertDialog(
      backgroundColor: WBColors.bgPanel,
      scrollable: true,
      title: Text("Akkauntni butunlay o'chirish", style: WBText.grotesk(size: 16, weight: FontWeight.w700)),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "${user.label} (#${user.id}) akkaunti o'chiriladi. Buni qaytarib bo'lmaydi.\n\n"
              "O'chadi: taxallus, ism, email, Google va parol bilan kirish, do'stlar, bloklashlar, reyting tarixi "
              "va so'zlar. O'yinchi jangda bo'lsa yutqazadi va hamma qurilmadan chiqariladi.\n\n"
              "Qoladi: janglar tarixi nomsiz holda, shikoyatlar va shu jurnal.",
              style: body,
            ),
            const SizedBox(height: 16),
            Text("Sabab (jurnalda qoladi — taxallus, ism va emailsiz yozing):", style: body),
            const SizedBox(height: 6),
            TextField(
              controller: _reason,
              autofocus: true,
              maxLength: 255,
              style: WBText.grotesk(size: 14),
              decoration: adminInput("Masalan: email orqali so'rov"),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _confirm(),
            ),
            const SizedBox(height: 6),
            Text(
              user.nickname == null
                  ? 'Tasdiqlash uchun akkaunt raqamini yozing: $_expected'
                  : 'Tasdiqlash uchun taxallusni yozing: $_expected',
              style: body,
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _name,
              style: WBText.grotesk(size: 14),
              decoration: adminInput(_expected),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _confirm(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Bekor qilish')),
        FilledButton(
          onPressed: _ready ? _confirm : null,
          style: FilledButton.styleFrom(backgroundColor: WBTone.red.fill, foregroundColor: WBTone.red.ink),
          child: const Text("Butunlay o'chirish"),
        ),
      ],
    );
  }
}
