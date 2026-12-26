import 'package:flutter/material.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/primary_button.dart';
import '../widgets/spinner_ring.dart';
import '../widgets/synced_text_field.dart';
import '../widgets/wb_card.dart';
import '../widgets/wb_controls.dart';
import '../widgets/wb_tiles.dart';
import '../widgets/whole_words.dart';

class Onboarding2Screen extends StatelessWidget {
  const Onboarding2Screen({
    super.key,
    required this.nickname,
    required this.nickState,
    required this.nickError,
    required this.suggestions,
    required this.onNickChanged,
    required this.onPickSuggestion,
    required this.onSubmit,
  });

  final String nickname;
  final NickState nickState;
  final String nickError;
  final List<String> suggestions;
  final ValueChanged<String> onNickChanged;
  final ValueChanged<String> onPickSuggestion;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    // With the keyboard open the canvas is barely 450dp tall, and this column
    // is a fixed ~460dp of content: it has to be able to scroll instead of
    // overflowing. IntrinsicHeight keeps the `Spacer` (which pins the CTA to
    // the bottom) working when there *is* enough room.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(child: _body(context)),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final free = nickState == NickState.free;
    final taken = nickState == NickState.taken;
    final bad = nickState == NickState.bad;
    final checking = nickState == NickState.checking;
    final hint = nickState == NickState.idle || checking;
    // The verdict on the name, in the frame around it and the line below.
    final verdict = free ? WBTone.green : (taken || bad ? WBTone.red : null);

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The second step of two: both behind the player.
          Row(children: [_step(), const SizedBox(width: 9), _step()]),
          const SizedBox(height: 26),
          WholeWords(child: Text('Arenada qanday\nchaqirilasan?', style: WBText.title(size: 32))),
          const SizedBox(height: 8),
          Text(
            "Bu nom raqiblaringga va liderlar taxtasida ko'rinadi.",
            style: WBText.grotesk(size: 15.5, height: 1.4, color: WBColors.textA(.76)),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              // The tile the others will know the player by, as it is typed.
              WBAvatar(
                initial: nickname.isEmpty ? '?' : nickname.substring(0, 1).toUpperCase(),
                tone: WBTone.blue,
                size: 60,
              ),
              const SizedBox(width: 12),
              Expanded(child: _nicknameField(verdict, free: free, taken: taken, checking: checking)),
            ],
          ),
          const SizedBox(height: 13),
          if (taken) ...[
            _line("Bu taxallus band. Bo'shlari:", WBTone.red.text),
            const SizedBox(height: 11),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in suggestions)
                  WBButton.quiet(
                    label: s,
                    tone: WBTone.blue,
                    onTap: () => onPickSuggestion(s),
                    width: null,
                    height: 44,
                    radius: 14,
                    fontSize: 15.5,
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                  ),
              ],
            ),
          ],
          if (hint)
            Text(
              '3–16 ta belgi: lotin harflari, raqam va pastki chiziq. Har bir taxallus faqat bitta o\'yinchiga tegishli.',
              style: WBText.grotesk(size: 14, height: 1.4, color: WBColors.textA(.72)),
            ),
          if (free) _line("Bo'sh — bu nom senga biriktiriladi", WBTone.green.text),
          if (bad) _line(nickError, WBTone.red.text),
          if (nickState == NickState.locked) _line(nickError, WBTone.orange.text),
          const SizedBox(height: 18),
          WBCard(
            padding: const EdgeInsets.fromLTRB(13, 13, 15, 13),
            child: Row(
              children: [
                WBIconTile(icon: Icons.rocket_launch_rounded, tone: WBTone.orange),
                const SizedBox(width: 13),
                Expanded(
                  child: Text(
                    'Boshqa hech narsa kerak emas — yosh ham, sinf ham. Keyingi qadam: jang.',
                    style: WBText.grotesk(size: 14.5, height: 1.35, color: WBColors.textA(.82)),
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          const SizedBox(height: 16),
          WBButton(
            label: 'Arenaga kirish',
            tone: WBTone.green,
            height: 58,
            fontSize: 18,
            onTap: free ? onSubmit : null,
          ),
        ],
      ),
    );
  }

  Widget _step() => Expanded(
        child: Container(
          height: 12,
          decoration: BoxDecoration(color: WBTone.green.fill, borderRadius: BorderRadius.circular(99)),
        ),
      );

  Widget _line(String text, Color color) => Text(
        text,
        style: WBText.grotesk(size: 14.5, weight: FontWeight.w700, height: 1.35, color: color),
      );

  Widget _nicknameField(WBTone? verdict, {required bool free, required bool taken, required bool checking}) {
    return WBFieldBox(
      label: 'TAXALLUS',
      tone: verdict,
      trailing: Text(
        '${nickname.length}/16',
        style: WBText.mono(size: 12, weight: FontWeight.w600, color: WBColors.textA(.68)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SyncedTextField(
              value: nickname,
              onChanged: onNickChanged,
              onSubmitted: (_) => onSubmit?.call(),
              // Android's keyboard capitalises and autocorrects by
              // default, which fights a lowercase-only nickname rule.
              textCapitalization: TextCapitalization.none,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              maxLength: 16,
              style: WBText.grotesk(size: 21, weight: FontWeight.w700),
              decoration: InputDecoration(
                counterText: '',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 1),
                border: InputBorder.none,
                hintText: 'masalan, jasur_07',
                hintStyle: WBText.grotesk(size: 19, weight: FontWeight.w500, color: WBColors.textA(.55)),
              ),
            ),
          ),
          if (checking)
            SpinnerRing(
              size: 22,
              trackColor: WBColors.border,
              activeColor: WBTone.blue.fill,
              strokeWidth: 3,
            ),
          if (free) Icon(Icons.check_circle_rounded, size: 26, color: WBTone.green.text),
          if (taken) Icon(Icons.cancel_rounded, size: 26, color: WBTone.red.text),
        ],
      ),
    );
  }
}
