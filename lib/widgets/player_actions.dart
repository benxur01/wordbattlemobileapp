import 'package:flutter/material.dart';

import '../api/models.dart';
import '../theme.dart';
import 'primary_button.dart';
import 'wb_header.dart';
import 'wb_sheet.dart';
import 'wb_tiles.dart';

/// Which of the two things the player asked to do about somebody.
enum PlayerAction { report, block }

/// What the report dialog collected.
typedef ReportDraft = ({ReportReason reason, String details});

/// The report-and-block sheet: one section per player in [players], each with
/// both buttons. One player when the tap was on a particular person — a
/// friend's row, a chat line — and several when it could have been about any
/// of them, the way a 2v2 duel's flag can.
///
/// Returns who, and which of the two, or null when the sheet was dismissed.
Future<(UserDto, PlayerAction)?> pickPlayerAction(BuildContext context, List<UserDto> players) {
  return showModalBottomSheet<(UserDto, PlayerAction)>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: WBColors.scrim,
    isScrollControlled: true,
    builder: (context) => WBSheet(
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final player in players) ...[
                _PlayerSection(player: player),
                const SizedBox(height: 20),
              ],
              Text(
                "Shikoyatni moderator ko'rib chiqadi. Bloklangan o'yinchi bilan o'rtangizda chat, "
                "chaqiruv va do'stlik yopiladi.",
                style: WBText.grotesk(size: 13, height: 1.45, color: WBColors.textA(.62)),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Asks why [player] is being reported, with room for the player's own words.
/// [details] starts the text off — the chat line being reported, when there is
/// one: the server keeps no duel chat, so the report is the only place it
/// survives for a moderator to read. Null when the player backed out.
Future<ReportDraft?> askReport(BuildContext context, UserDto player, {String details = ''}) {
  return showDialog<ReportDraft>(
    context: context,
    builder: (context) => _ReportDialog(player: player, initialDetails: details),
  );
}

/// Asks before blocking, and says what a block does — the last moment to
/// change one's mind, and the one place the player is told how to undo it.
/// False when the dialog is dismissed.
Future<bool> confirmBlock(BuildContext context, UserDto player) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => WBDialog(
      title: '${player.label} bloklansinmi?',
      actions: [
        WBButton(
          onTap: () => Navigator.of(context).pop(true),
          tone: WBTone.red,
          label: 'Bloklash',
          height: 52,
        ),
        WBButton.quiet(
          onTap: () => Navigator.of(context).pop(false),
          label: 'Bekor qilish',
          height: 52,
        ),
      ],
      child: WBDialog.message(
        "O'rtangizda chat va reaksiyalar yetkazilmaydi, bir-biringizni jangga chaqira, jamoaga taklif "
        "qila va do'stlik so'rovi yubora olmaysiz, navbat sizni raqib qilib juftlamaydi. Do'stligingiz "
        "bekor qilinadi. Blokni Profil → «Bloklangan o'yinchilar» bo'limida olib tashlash mumkin.",
      ),
    ),
  );
  return answer ?? false;
}

/// The duel screens' way to report or block the people on the board: a flag
/// beside the chat toggle, the same size as every other button in that bar.
class PlayerReportButton extends StatelessWidget {
  const PlayerReportButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => WBSquareButton(
        icon: Icons.flag_rounded,
        onTap: onTap,
        semanticLabel: 'Shikoyat qilish yoki bloklash',
        size: 38,
      );
}

class _PlayerSection extends StatelessWidget {
  const _PlayerSection({required this.player});

  final UserDto player;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            WBAvatar.of(player),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                player.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: WBText.grotesk(size: 18, weight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 13),
        Row(
          children: [
            Expanded(
              child: WBButton.quiet(
                onTap: () => Navigator.of(context).pop((player, PlayerAction.report)),
                icon: Icons.flag_rounded,
                label: 'Shikoyat qilish',
                height: 50,
                fontSize: 14.5,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: WBButton.quiet(
                onTap: () => Navigator.of(context).pop((player, PlayerAction.block)),
                tone: WBTone.red,
                icon: Icons.block_rounded,
                label: 'Bloklash',
                height: 50,
                fontSize: 14.5,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The body of [askReport]. A widget of its own so the details field's
/// controller belongs to the dialog and goes when it does.
class _ReportDialog extends StatefulWidget {
  const _ReportDialog({required this.player, required this.initialDetails});

  final UserDto player;
  final String initialDetails;

  @override
  State<_ReportDialog> createState() => _ReportDialogState();
}

class _ReportDialogState extends State<_ReportDialog> {
  late final TextEditingController _details = TextEditingController(text: widget.initialDetails);

  /// Nothing is picked to begin with: a report sent on a default reason would
  /// say something the player never said.
  ReportReason? _reason;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reason = _reason;
    final outline = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: WBColors.border, width: 2),
    );
    return WBDialog(
      title: 'Shikoyat: ${widget.player.label}',
      actions: [
        WBButton(
          onTap: reason == null
              ? null
              : () => Navigator.of(context).pop((reason: reason, details: _details.text.trim())),
          tone: WBTone.blue,
          label: 'Yuborish',
          height: 52,
        ),
        WBButton.quiet(
          onTap: () => Navigator.of(context).pop(),
          label: 'Bekor qilish',
          height: 52,
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final option in ReportReason.values)
            _ReasonOption(
              label: option.label,
              selected: option == reason,
              onTap: () => setState(() => _reason = option),
            ),
          const SizedBox(height: 10),
          TextField(
            controller: _details,
            maxLength: 500,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            style: WBText.grotesk(size: 14.5),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: WBColors.bgElevated,
              hintText: "Nima bo'ldi? (ixtiyoriy)",
              hintStyle: WBText.grotesk(size: 14.5, color: WBColors.textA(.55)),
              counterStyle: WBText.mono(size: 11, color: WBColors.textA(.55)),
              border: outline,
              enabledBorder: outline,
              focusedBorder: outline.copyWith(borderSide: BorderSide(color: WBTone.blue.fill, width: 2)),
            ),
          ),
        ],
      ),
    );
  }
}

/// One reason in the report dialog, drawn as a radio button of the app's own
/// rather than Material's, so it takes the palette like everything else here.
class _ReasonOption extends StatelessWidget {
  const _ReasonOption({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? WBTone.blue.fill : WBColors.borderStrong,
                    width: 2.5,
                  ),
                ),
                child: selected
                    ? Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: WBTone.blue.fill, shape: BoxShape.circle),
                      )
                    : null,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  label,
                  style: WBText.grotesk(size: 15, weight: selected ? FontWeight.w700 : FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
